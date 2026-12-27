import 'dart:async';
import 'dart:io' show Platform, File;

import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../models/file_item.dart';
import '../data/book_index.dart' show BookIndex;
import '../data/document_store.dart';
import '../data/project_storage.dart';
import '../data/file_system_service.dart';
import '../data/import_bridge.dart';
import '../data/io_adapter.dart' show joinPath;
import '../widgets/sidebar.dart';
import '../widgets/file_top_bar.dart';
import '../widgets/file_card.dart';
import '../widgets/create_file_dialog.dart';
import '../widgets/batch_bar.dart';
import '../widgets/recent_link.dart';
import '../widgets/import_work_dialog.dart';
import 'editor/editor_controller.dart';
import 'editor/editor_shell.dart';

enum FileViewMode { list, grid, tree }

/// 文件界面 = 作品目录的浏览器。
///
/// 数据全部来自磁盘：根目录是 `<文档>/UniversalWriter/作品/`，
/// 每个作品是一个目录，目录里的四个 json 是系统文件（只读、改名/删除要二次确认）。
class FilesPage extends StatefulWidget {
  final VoidCallback? onNavigateToWriting;
  final VoidCallback? onNavigateToMaterials;
  final VoidCallback? onNavigateToStats;
  final VoidCallback? onNavigateToSettings;
  const FilesPage({
    super.key,
    this.onNavigateToWriting,
    this.onNavigateToMaterials,
    this.onNavigateToStats,
    this.onNavigateToSettings,
  });

  @override
  State<FilesPage> createState() => _FilesPageState();
}

class _FilesPageState extends State<FilesPage> {
  String _rootDir = '';
  String? _currentDir;
  List<FileNode> _nodes = [];
  List<FileItem> _treeItems = [];
  List<TrashEntry> _trash = [];

  FileViewMode _viewMode = FileViewMode.grid;
  String _sortMode = 'name';
  bool _batchMode = false;
  final Set<String> _selectedIds = {};
  String _searchQuery = '';
  FileNode? _recentFile;
  final GlobalKey _recentKey = GlobalKey();
  String? _recentTargetId;
  int _topBarEpoch = 0;

  bool get _atRoot => _currentDir == _rootDir;

  /// 面包屑：只列根目录以下的层级（根由大标题「全部文件」代替）
  List<({String label, String path})> get _crumbs {
    final crumbs = <({String label, String path})>[];
    final current = _currentDir;
    if (current == null || current == _rootDir) return crumbs;

    final sep = Platform.pathSeparator;
    final root = _rootDir.endsWith(sep) ? _rootDir : '$_rootDir$sep';
    if (!current.startsWith(root)) return crumbs;
    final tail = current.substring(root.length);
    var acc = _rootDir;
    for (final part in tail.split(sep)) {
      if (part.isEmpty) continue;
      acc = joinPath(acc, part);
      crumbs.add((label: part, path: acc));
    }
    return crumbs;
  }

  /// 跳转到某个层级。
  Future<void> _goto(String dir) async {
    if (dir == _currentDir) return;
    setState(() {
      _currentDir = dir;
      _selectedIds.clear();
      if (_searchQuery.isNotEmpty) _topBarEpoch++;
      _searchQuery = '';
    });
    await _load();
  }

  /// 点「最近」：跳到那个文件所在文件夹，并选中/高亮它。
  Future<void> _jumpToRecent() async {
    final node = _recentFile;
    if (node == null) return;
    final parent = File(node.path).parent.path;
    final hadSearch = _searchQuery.isNotEmpty;
    setState(() {
      if (hadSearch) {
        _searchQuery = '';
        _topBarEpoch++;
      }
      if (_viewMode == FileViewMode.tree) _viewMode = FileViewMode.list;
    });
    if (parent != _currentDir) {
      await _goto(parent);
      if (!mounted) return;
    }
    FileNode? target;
    for (final n in _nodes) {
      if (n.relativePath == node.relativePath) {
        target = n;
        break;
      }
    }
    if (target == null) return;
    setState(() {
      _selectedIds
        ..clear()
        ..add(target!.relativePath);
      _recentTargetId = target.relativePath;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _recentKey.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(ctx,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
            alignment: 0.3);
      }
    });
  }

  Widget _buildBreadcrumb() {
    final crumbs = _crumbs;
    if (crumbs.isEmpty) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        // 大标题「全部文件」就是根目录，这里直接从 / 开始接子层级
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 8),
          child: Text('/', style: TextStyle(fontSize: 16, color: AppColors.outline)),
        ),
        for (var i = 0; i < crumbs.length; i++) ...[
          if (i > 0)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: Text('/', style: TextStyle(fontSize: 16, color: AppColors.outline)),
            ),
          InkWell(
            onTap: i == crumbs.length - 1 ? null : () => _goto(crumbs[i].path),
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
              child: Text(
                crumbs[i].label,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: i == crumbs.length - 1 ? FontWeight.w600 : FontWeight.w500,
                  color: i == crumbs.length - 1 ? AppColors.onBackground : AppColors.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
      ]),
    );
  }

  StreamSubscription<List<String>>? _dropSub;

  @override
  void initState() {
    super.initState();
    _load();
    // 从资源管理器把文件拖进窗口也能导入
    _dropSub = ImportBridge.droppedFiles.listen((paths) {
      if (mounted) _importPaths(paths);
    });
  }

  @override
  void dispose() {
    _dropSub?.cancel();
    super.dispose();
  }

  // ── 导入 ──

  /// 点「导入」：弹系统文件选择框。
  Future<void> _pickAndImport() async {
    final paths = await ImportBridge.pickFiles();
    if (paths.isEmpty) return;
    await _importPaths(paths);
  }

  /// 把外部文件复制进当前文件夹（选择框与拖拽共用）。
  Future<void> _importPaths(List<String> paths) async {
    if (paths.isEmpty) return;
    final target = _currentDir ?? _rootDir;

    // 导到作品根目录、且是 txt：走导入向导（先预览识别出的卷章，再建作品）
    final hasTxt = paths.any((p) => p.toLowerCase().endsWith('.txt'));
    if (hasTxt && target == _rootDir) {
      showDialog(
        context: context,
        builder: (_) => ImportWorkDialog(
          paths: paths,
          targetDir: target,
          targetIsBooksRoot: true,
          onConfirm: (mode) => _importAsWork(paths, mode),
        ),
      );
      return;
    }

    final targetName = _atRoot
        ? '全部作品'
        : target.split(Platform.pathSeparator).last;
    final names = paths.map((p) => p.split(RegExp(r'[\\/]')).last).toList();
    final preview = names.take(8).join('\n') +
        (names.length > 8 ? '\n…等共 ${names.length} 个文件' : '');

    final ok = await _confirm('导入 ${paths.length} 个文件', '将复制到「$targetName」：\n\n$preview');
    if (!ok) return;

    var failed = 0;
    for (final path in paths) {
      final result = await FileSystemService.importFile(path, target);
      if (result == null) failed++;
    }
    if (!mounted) return;
    _toast(failed == 0
        ? '已导入 ${paths.length} 个文件'
        : '${paths.length - failed} 个导入成功，$failed 个失败');
    await _load();
  }

  /// 导入成作品：复制 txt 进根目录 → 按选择的切分方式解析 → 立刻建成作品文件夹。
  Future<void> _importAsWork(List<String> paths, ImportSplitMode mode) async {
    final target = _currentDir ?? _rootDir;
    for (final path in paths) {
      final copied = await FileSystemService.importFile(path, target);
      if (copied == null) continue;
      if (!copied.toLowerCase().endsWith('.txt')) continue;

      final name = copied.split(Platform.pathSeparator).last;
      final title = name.toLowerCase().endsWith('.txt')
          ? name.substring(0, name.length - 4)
          : name;
      await DocumentStore.i.openTxtWork(
        copied,
        title,
        forceSingleChapter: mode == ImportSplitMode.singleChapter,
      );
      // 导入向导里确认过切分方式，这里直接落成作品文件夹
      await DocumentStore.i.saveNow();
      await DocumentStore.i.closeBook();
    }
    BookIndex.invalidate();
    if (!mounted) return;
    _toast('已导入 ${paths.length} 个作品');
    await _load();
  }

  Future<void> _load() async {
    try {
      _rootDir = await FileSystemService.rootDir();
      _currentDir ??= _rootDir;
      final nodes = await FileSystemService.list(_currentDir!);
      final recent = await FileSystemService.latestModifiedFile();
      final trash = await FileSystemService.listTrash();
      final tree = _viewMode == FileViewMode.tree
          ? await FileSystemService.tree()
          : const <FileItem>[];
      if (!mounted) return;
      setState(() {
        _nodes = nodes;
        _recentFile = recent;
        _trash = trash;
        _treeItems = tree;
      });
    } catch (e) {
      if (!mounted) return;
      _toast('读取文件失败：$e');
    }
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  // ── 过滤 / 排序 / 统计 ──

  List<FileNode> get _filteredNodes {
    var list = List<FileNode>.from(_nodes);
    if (_searchQuery.isNotEmpty) {
      list = list.where((f) => f.name.contains(_searchQuery)).toList();
    }
    switch (_sortMode) {
      case 'name':
        list.sort((a, b) {
          if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
      case 'date':
        list.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
      case 'size':
        list.sort((a, b) => b.size.compareTo(a.size));
    }
    return list;
  }

  int get _folderCount => _nodes.where((f) => f.isDirectory).length;
  int get _fileCount => _nodes.where((f) => !f.isDirectory).length;
  int get _totalSize => _nodes.fold<int>(0, (s, f) => s + f.size);

  List<FileItem> get _trashItems => _trash
      .map((e) => FileItem(
            id: e.relativePath,
            name: e.name,
            type: e.isDirectory ? FileType.folder : FileType.text,
            size: 0,
            createdAt: e.deletedAt,
            lastModifiedAt: e.deletedAt,
            deletedAt: e.deletedAt,
          ))
      .toList();

  FileNode? _nodeById(String id) {
    for (final n in _nodes) {
      if (n.relativePath == id) return n;
    }
    return null;
  }

  TrashEntry? _trashById(String id) {
    for (final t in _trash) {
      if (t.relativePath == id) return t;
    }
    return null;
  }

  // ── 导航 ──

  Future<void> _enter(FileNode node) async {
    // 文件夹（包括作品文件夹）：双击就是「进去」
    if (node.isDirectory) {
      setState(() {
        _currentDir = node.path;
        _selectedIds.clear();
        _searchQuery = '';
      });
      await _load();
      return;
    }
    // 根目录下的 txt 是「还没升级的作品」，双击进写作界面
    if (_isTxtWork(node)) {
      await _openAsWork(node);
      return;
    }
    // 正文 / 剧作 / 卡片：双击打开写作界面里的对应模式
    final mode = _editorModeFor(node);
    if (mode != null) {
      await _openBookAt(node, mode);
      return;
    }
    await _openFile(node);
  }

  /// 三个数据文件分别在写作界面的哪个模式打开。
  EditorPaneMode? _editorModeFor(FileNode node) {
    if (node.isDirectory) return null;
    switch (node.name) {
      case ProjectStorage.fileBody:
        return EditorPaneMode.bodyOutline;
      case ProjectStorage.fileDrama:
        return EditorPaneMode.dramaOutline;
      case ProjectStorage.fileCards:
        return EditorPaneMode.dramaCard;
      default:
        return null;
    }
  }

  /// 打开这个文件所属的作品，并停在指定模式。
  Future<void> _openBookAt(FileNode node, EditorPaneMode mode) async {
    final sep = Platform.pathSeparator;
    final dir = node.path.substring(0, node.path.lastIndexOf(sep));
    await DocumentStore.i.openBook(dir, dir: dir);
    if (!mounted) return;
    final err = DocumentStore.i.lastError;
    if (err != null) {
      _toast(err);
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => EditorShell(bookId: dir, initialMode: mode),
      ),
    );
    if (mounted) await _load();
  }

  /// `作品/` 根目录下的 txt 才算未升级的作品。
  bool _isTxtWork(FileNode node) {
    if (node.isDirectory) return false;
    if (!node.name.toLowerCase().endsWith('.txt')) return false;
    final parent = node.path.substring(
        0, node.path.lastIndexOf(Platform.pathSeparator));
    return parent == _rootDir;
  }

  /// 在写作界面打开：作品文件夹或未升级的 txt。
  Future<void> _openAsWork(FileNode node) async {
    if (node.isDirectory) {
      final name = node.path.split(Platform.pathSeparator).last;
      await DocumentStore.i.openBook(name, dir: node.path);
    } else {
      final title = node.name.substring(0, node.name.length - 4);
      await DocumentStore.i.openTxtWork(node.path, title);
    }
    if (!mounted) return;

    final err = DocumentStore.i.lastError;
    if (err != null) {
      _toast(err);
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => EditorShell(bookId: node.relativePath)),
    );
    if (mounted) await _load();
  }

  Future<void> _openFile(FileNode node) async {
    if (node.isSystem) {
      _toast('「${node.name}」是系统数据文件，请在对应的编辑模块里修改');
      return;
    }
    if (node.isDirectory) return _enter(node);
    // 普通文件交给系统默认程序打开（不在这里做富文本编辑）
    final ok = await FileSystemService.openInExplorer(node);
    if (!ok && mounted) _toast('无法打开：${node.name}');
  }

  // ── 新建 ──

  void _showCreateDialog() {
    showDialog(
      context: context,
      builder: (_) => CreateFileDialog(
        folders: _nodes.where((n) => n.isDirectory).map((n) => n.name).toList(),
        onCreate: (item) => _create(item),
      ),
    );
  }

  Future<void> _create(FileItem draft) async {
    final dir = _currentDir ?? _rootDir;
    final ok = draft.type == FileType.folder
        ? await FileSystemService.createFolder(dir, draft.name)
        : await FileSystemService.createText(dir, draft.name);
    if (!mounted) return;
    if (!ok) {
      _toast('创建失败：「${draft.name}」已存在或名字不可用');
      return;
    }
    await _load();
  }

  // ── 改名 / 删除 ──

  Future<void> _rename(FileNode node) async {
    final ctrl = TextEditingController(text: node.name);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重命名'),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (newName == null || newName.isEmpty || newName == node.name) return;

    // 系统文件改名要二次确认：它们和数据目录、模块读写是对应的
    if (node.isSystem) {
      final ok = await _confirm(
        '「${node.name}」是系统数据文件',
        '改名后软件将无法识别这个文件，相关内容会显示为空。确定要改名吗？',
      );
      if (!ok) return;
    }

    final done = await FileSystemService.rename(node, newName);
    if (!mounted) return;
    if (!done) {
      _toast('改名失败：目标已存在或名字不可用');
      return;
    }
    await _load();
  }

  Future<bool> _confirm(String title, String content) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _delete(FileNode node) async {
    if (node.isSystem) {
      final ok = await _confirm(
        '「${node.name}」是系统数据文件',
        '删除后相关内容会显示为空，文件会进回收站。确定要删除吗？',
      );
      if (!ok) return;
    }
    final dest = await FileSystemService.moveToTrash(node);
    if (!mounted) return;
    if (dest == null) {
      _toast('删除失败：文件可能已被占用');
      return;
    }
    _toast('已移入回收站');
    await _load();
  }

  Future<void> _restoreFile(FileItem item) async {
    final entry = _trashById(item.id);
    if (entry == null) return;
    final ok = await FileSystemService.restore(entry);
    if (!mounted) return;
    if (!ok) _toast('恢复失败：原位置已有同名文件');
    await _load();
  }

  Future<void> _deleteForever(FileItem item) async {
    final entry = _trashById(item.id);
    if (entry == null) return;
    final ok = await _confirm('永久删除', '「${entry.name}」将被彻底删除，无法恢复。');
    if (!ok) return;
    await FileSystemService.deleteForever(entry);
    if (!mounted) return;
    await _load();
  }

  Future<void> _clearTrash() async {
    final ok = await _confirm('清空回收站', '回收站里的所有文件将被彻底删除。');
    if (!ok) return;
    await FileSystemService.clearTrash();
    if (!mounted) return;
    await _load();
  }

  // ── 批量 ──

  void _toggleBatchMode() => setState(() {
        _batchMode = !_batchMode;
        if (!_batchMode) _selectedIds.clear();
      });

  /// 单击只选中（高亮），不打开；双击才进入。
  void _selectOnly(FileNode node) {
    if (_batchMode) {
      _toggleSelection(node.relativePath);
      return;
    }
    setState(() {
      _selectedIds
        ..clear()
        ..add(node.relativePath);
    });
  }

  void _toggleSelection(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  Future<void> _batchDelete() async {
    final targets = _nodes.where((n) => _selectedIds.contains(n.relativePath)).toList();
    var failed = 0;
    for (final node in targets) {
      final ok = await FileSystemService.moveToTrash(node);
      if (ok == null) failed++;
    }
    if (!mounted) return;
    if (failed > 0) _toast('$failed 项删除失败');
    setState(() {
      _selectedIds.clear();
      _batchMode = false;
    });
    await _load();
  }

  // ── 右键菜单 ──

  void _showContextMenu(FileNode node) {
    showDialog(
      context: context,
      builder: (ctx) => SimpleDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
        contentPadding: EdgeInsets.zero,
        children: [
          _dialogOpt(Icons.folder_open, node.isDirectory ? '打开' : '打开',
              () { Navigator.pop(ctx); _enter(node); }),
          _dialogOpt(Icons.edit, '重命名', () { Navigator.pop(ctx); _rename(node); }),
          _dialogOpt(Icons.delete_outline, '删除', () { Navigator.pop(ctx); _delete(node); }),
          _dialogOpt(Icons.folder_special, '在资源管理器中打开',
              () { Navigator.pop(ctx); FileSystemService.openInExplorer(node); }),
          _dialogOpt(Icons.info_outline, '属性', () { Navigator.pop(ctx); _showProps(node); }),
        ],
      ),
    );
  }

  void _showProps(FileNode node) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(node.name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _propRow('类型', node.isBook ? '作品' : (node.isDirectory ? '文件夹' : '文本')),
            _propRow('大小', formatFileSize(node.size)),
            _propRow('修改时间', _fmtDate(node.modifiedAt)),
            _propRow('位置', node.path),
            if (node.isSystem) _propRow('说明', '系统数据文件，只读'),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('关闭')),
        ],
      ),
    );
  }

  Widget _propRow(String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 64, child: Text(label, style: const TextStyle(fontSize: 12, color: AppColors.outline))),
          Expanded(child: Text(value, style: const TextStyle(fontSize: 13, color: AppColors.onSurface))),
        ]),
      );

  Widget _dialogOpt(IconData icon, String label, VoidCallback onTap) {
    return SimpleDialogOption(
      onPressed: onTap,
      child: Row(children: [
        Icon(icon, size: 20, color: AppColors.onSurfaceVariant),
        const SizedBox(width: 12),
        Text(label, style: const TextStyle(fontSize: 14, color: AppColors.onSurface)),
      ]),
    );
  }

  // ── 构建 ──

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= 768;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Row(children: [
        if (isDesktop) AppSidebar(
          currentRoute: 'files',
          onNavigateToWriting: widget.onNavigateToWriting,
          onNavigateToFiles: null,
          onNavigateToMaterials: widget.onNavigateToMaterials,
          onNavigateToStats: widget.onNavigateToStats,
          onNavigateToSettings: widget.onNavigateToSettings,
        ),
        Expanded(
          child: Column(children: [
            FileTopBar(key: ValueKey(_topBarEpoch),
              allFiles: _nodes.map((n) => n.toItem()).toList(),
              trashedFiles: _trashItems,
              onSearch: (q) => setState(() => _searchQuery = q),
              onRestore: _restoreFile,
              onDeleteForever: _deleteForever,
              onClearTrash: _clearTrash,
              onToggleBatchMode: _toggleBatchMode,
              currentSort: _sortMode,
              onSortChanged: (s) => setState(() => _sortMode = s),
              onImportTap: _pickAndImport,
              onOpenFile: (item) {
                final node = _nodeById(item.id);
                if (node != null) _enter(node);
              },
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(32),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: AppSpacing.containerMaxWidth),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      _buildHeader(_recentFile),
                      const SizedBox(height: AppSpacing.sectionMargin),
                      _buildContent(),
                    ]),
                  ),
                ),
              ),
            ),
            if (_batchMode) BatchActionBar(
              selectedCount: _selectedIds.length,
              onCancel: _toggleBatchMode,
              onGroupAction: () => _toast('批量移动还没接'),
              onExport: () => _toast('批量导出还没接'),
              onDelete: _batchDelete,
            ),
            if (!isDesktop) _buildMobileNav(),
          ]),
        ),
      ]),
    );
  }

  Widget _buildHeader(FileNode? last) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        // 「全部文件」就是根目录：点它回到根目录（按作者要求不加任何交互动效）
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _atRoot ? null : () => _goto(_rootDir),
          child: const Text('全部文件',
              style: TextStyle(fontSize: 40, fontWeight: FontWeight.w700,
                  height: 48 / 40, letterSpacing: -0.8,
                  color: AppColors.onBackground)),
        ),
        const SizedBox(width: 16),
        Expanded(child: _buildBreadcrumb()),
        if (last != null) ...[
          RecentLink(
            title: last.name,
            time: last.modifiedAt,
            tooltip: '定位并选中这个文件',
            onTap: _jumpToRecent,
          ),
          const SizedBox(width: 16),
        ],
        SizedBox(
          height: 40,
          child: FilledButton.icon(
            onPressed: _showCreateDialog,
            icon: const Icon(Icons.add, size: 20),
            label: const Text('新建文件'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
              textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              padding: const EdgeInsets.symmetric(horizontal: 32),
            ),
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          onPressed: () async {
            setState(() {
              _viewMode = FileViewMode.values[(_viewMode.index + 1) % FileViewMode.values.length];
            });
            if (_viewMode == FileViewMode.tree) await _load();
          },
          icon: Icon(_viewMode == FileViewMode.list
              ? Icons.view_list
              : _viewMode == FileViewMode.grid
                  ? Icons.grid_view
                  : Icons.account_tree,
              size: 22),
          splashRadius: 20,
          color: AppColors.onSurfaceVariant,
          tooltip: _viewMode == FileViewMode.list ? '列表' : _viewMode == FileViewMode.grid ? '网格' : '树状',
        ),
      ]),
      const SizedBox(height: 12),
      Wrap(spacing: 24, crossAxisAlignment: WrapCrossAlignment.center, children: [
        _buildStat('存储空间', formatFileSize(_totalSize)),
        _buildDivider(),
        _buildStat('文件夹', '$_folderCount'),
        _buildDivider(),
        _buildStat('文本', '$_fileCount'),
      ]),
    ]);
  }

  Widget _buildStat(String label, String value) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text(label,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.72, color: AppColors.outline)),
      const SizedBox(width: 8),
      Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.primary)),
    ]);
  }

  Widget _buildDivider() => const SizedBox(height: 12, child: VerticalDivider(width: 1, color: AppColors.outlineVariant));

  Widget _buildContent() {
    if (_viewMode == FileViewMode.tree) return _buildTreeView();
    final nodes = _filteredNodes;
    if (nodes.isEmpty && _searchQuery.isEmpty) return _buildEmpty();
    if (_viewMode == FileViewMode.list) return _buildListView(nodes);
    return _buildGridView(nodes);
  }

  Widget _buildEmpty() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 64),
      alignment: Alignment.center,
      child: Column(children: [
        Icon(Icons.folder_open, size: 48, color: AppColors.outline.withAlpha(60)),
        const SizedBox(height: 8),
        Text(_atRoot ? '还没有作品，去书架新建一部试试' : '这个文件夹是空的',
            style: const TextStyle(fontSize: 13, color: AppColors.outline)),
      ]),
    );
  }

  Widget _buildGridView(List<FileNode> nodes) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        mainAxisSpacing: AppSpacing.gridGutter,
        crossAxisSpacing: AppSpacing.gridGutter,
        childAspectRatio: 0.65,
      ),
      itemCount: nodes.length + 1,
      itemBuilder: (ctx, i) {
        if (i == nodes.length) return CreateNewFileGridCard(onTap: _showCreateDialog);
        final n = nodes[i];
        final item = n.toItem();
        return FileGridCard(
          key: n.relativePath == _recentTargetId ? _recentKey : null,
          item: item,
          batchMode: _batchMode,
          selected: _selectedIds.contains(n.relativePath),
          onSelectToggle: () => _toggleSelection(n.relativePath),
          onTap: () => _selectOnly(n),
          onDoubleTap: () => _enter(n),
          onLongPress: () => _showContextMenu(n),
        );
      },
    );
  }

  Widget _buildListView(List<FileNode> nodes) {
    return Column(children: [
      ...nodes.map((n) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: FileListRow(
              key: n.relativePath == _recentTargetId ? _recentKey : null,
              item: n.toItem(),
              batchMode: _batchMode,
              selected: _selectedIds.contains(n.relativePath),
              onSelectToggle: () => _toggleSelection(n.relativePath),
              onTap: () => _selectOnly(n),
              onDoubleTap: () => _enter(n),
              onLongPress: () => _showContextMenu(n),
            ),
          )),
      CreateNewFileListRow(onTap: _showCreateDialog),
    ]);
  }

  Widget _buildTreeView() {
    if (_treeItems.isEmpty) return _buildEmpty();
    return Column(children: [
      ..._treeItems.map((item) => FileTreeNode(
            item: item,
            depth: 0,
            batchMode: _batchMode,
            selected: _selectedIds.contains(item.id),
            onSelectToggle: () => _toggleSelection(item.id),
            onTap: () {
              final node = _nodeById(item.id);
              if (node != null && node.isDirectory) _enter(node);
            },
            onLongPress: () {
              final node = _nodeById(item.id);
              if (node != null) _showContextMenu(node);
            },
          )),
    ]);
  }

  Widget _buildMobileNav() {
    return Container(
      height: 64,
      decoration: BoxDecoration(
        color: AppColors.background,
        border: const Border(top: BorderSide(color: AppColors.outlineVariant)),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
        boxShadow: [BoxShadow(color: Colors.black.withAlpha(8), blurRadius: 16, offset: const Offset(0, -2))],
      ),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
        _mobileItem(Icons.edit, '写作', false, widget.onNavigateToWriting),
        _mobileItem(Icons.add_circle, '新建', false, _showCreateDialog),
        _mobileItem(Icons.folder, '文件', true, null),
        _mobileItem(Icons.inventory_2, '素材', false, widget.onNavigateToMaterials),
        _mobileItem(Icons.settings, '设置', false, widget.onNavigateToSettings),
      ]),
    );
  }

  Widget _mobileItem(IconData icon, String label, bool active, VoidCallback? onTap) {
    return InkWell(
      onTap: onTap,
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(icon, size: 22, color: active ? AppColors.primary : AppColors.onSurfaceVariant),
        const SizedBox(height: 4),
        Text(label,
            style: TextStyle(
                fontSize: 10,
                fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                color: active ? AppColors.primary : AppColors.onSurfaceVariant)),
      ]),
    );
  }

  String _fmtDate(DateTime t) =>
      '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')} '
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}
