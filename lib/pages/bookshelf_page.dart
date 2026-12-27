import 'dart:io';
import 'dart:typed_data';

import 'dart:async';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../models/book.dart';
import '../data/book_index.dart';
import '../data/io_adapter.dart';
import '../data/cover_service.dart';
import '../data/edited_time.dart';
import '../widgets/recent_link.dart';
import '../widgets/cover_crop_dialog.dart';
import '../widgets/group_picker.dart';
import '../data/import_bridge.dart';
import '../data/document_store.dart';
import '../data/demo_seed.dart';
import '../data/stats_store.dart';
import '../data/writing_search_index.dart';
import '../data/file_system_service.dart' show FileSystemService;
import '../data/size_format.dart';
import '../widgets/sidebar.dart';
import '../widgets/top_bar.dart';
import '../widgets/hover_lift.dart';
import '../widgets/book_card.dart';
import '../widgets/create_dialog.dart';
import '../widgets/batch_bar.dart';
import 'editor/editor_controller.dart';
import 'editor/editor_shell.dart';

/// Main bookshelf page — the home screen of Universal Writer.
class BookshelfPage extends StatefulWidget {
  final VoidCallback? onNavigateToFiles;
  final VoidCallback? onNavigateToMaterials;
  final VoidCallback? onNavigateToStats;
  final VoidCallback? onNavigateToSettings;

  const BookshelfPage({
    super.key,
    this.onNavigateToFiles,
    this.onNavigateToMaterials,
    this.onNavigateToStats,
    this.onNavigateToSettings,
  });

  @override
  State<BookshelfPage> createState() => _BookshelfPageState();
}

class _BookshelfPageState extends State<BookshelfPage> {
  List<Book> _books = [];
  List<Book> _trashedBooks = [];

  /// 作品 ID → 封面绝对路径（只收真正存在的）
  Map<String, String> _covers = {};
  SortMode _sortMode = SortMode.nameAsc;
  ViewMode _viewMode = ViewMode.multi;
  bool _batchMode = false;
  final Set<String> _selectedIds = {};
  String _searchQuery = '';

  int get _totalWords => _books.fold(0, (sum, b) => sum + b.wordCount);
  // 真实统计：今日新增字数、连续有产出的天数（来自 统计.json）
  int get _todayWords => StatsStore.wordsOn(DateTime.now());
  int get _streakDays => StatsStore.streakDays;

  List<Book> get _filteredBooks {
    var list = List<Book>.from(_books);
    if (_searchQuery.isNotEmpty) {
      list = list.where((b) => b.title.contains(_searchQuery) || b.description.contains(_searchQuery)).toList();
    }
    switch (_sortMode) {
      case SortMode.nameAsc:    list.sort((a, b) => a.title.compareTo(b.title));
      case SortMode.nameDesc:   list.sort((a, b) => b.title.compareTo(a.title));
      case SortMode.lastEdited: list.sort((a, b) => b.lastEditedAt.compareTo(a.lastEditedAt));
      case SortMode.wordCount:  list.sort((a, b) => b.wordCount.compareTo(a.wordCount));
    }
    return list;
  }

  /// 作品 id → 磁盘目录（打开、改名、删除都要用它）
  Map<String, BookEntry> _entries = {};

  /// 回收站里 作品 id → 记录
  Map<String, TrashEntry> _trashEntries = {};

  /// 顶栏搜索弹窗用的全局索引（作品/正文/大纲/卡片）。
  WritingSearchIndex _searchIndex = WritingSearchIndex.empty;
  bool _searchIndexLoading = true;
  int _searchIndexEpoch = 0;

  /// 结构迁移只跑一次
  static bool _migrated = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// 书架数据全部来自磁盘：每次进入书架都重新扫描，不在内存里留第二份真源。
  Future<void> _load({bool force = false}) async {
    try {
      await DemoSeed.seedIfFirstRun();
      if (!_migrated) {
        _migrated = true;
        final moved = await BookIndex.migrate();
        if (moved.isNotEmpty) debugPrint('[迁移] ${moved.join('；')}');
      }
      final entries = await BookIndex.scan(force: force);
      // 统计里的总字数先和磁盘对齐，避免第一次保存把整本字数都算成「今日新增」
      await StatsStore.syncTotals({for (final e in entries) e.book.id: e.book.wordCount});
      final trash = await BookIndex.scanTrash();
      // 封面：作品文件夹下有没有 封面.png
      final covers = <String, String>{};
      for (final e in entries) {
        if (e.dir.isEmpty) continue;
        final path = CoverService.coverPath(e.dir);
        if (await pathExists(path)) covers[e.book.id] = path;
      }
      if (!mounted) return;
      setState(() {
        _entries = {for (final e in entries) e.book.id: e};
        _covers = covers;
        _books = [for (final e in entries) e.book];
        _trashEntries = {
          for (final t in trash)
            if (t.book != null) t.book!.id: t,
        };
        _trashedBooks = [for (final t in trash) if (t.book != null) t.book!];
      });
      // 仅 debug 构建输出，方便确认书架确实读的是磁盘
      assert(() {
        debugPrint('[书架] 扫描到 ${entries.length} 部作品、${trash.length} 条回收站记录');
        return true;
      }());
      _startSearchIndex(entries);
    } catch (e) {
      if (!mounted) return;
      debugPrint('[书架] 读取失败：$e');
      _toast('读取书架失败：$e');
      setState(() => _searchIndexLoading = false);
    }
  }

  /// 搜索弹窗的索引在后台重建，避免扫描正文/卡片拖慢书架首屏。
  void _startSearchIndex(List<BookEntry> entries) {
    final epoch = ++_searchIndexEpoch;
    setState(() => _searchIndexLoading = true);
    unawaited(() async {
      try {
        final index = await WritingSearchIndex.build(entries);
        if (!mounted || epoch != _searchIndexEpoch) return;
        setState(() {
          _searchIndex = index;
          _searchIndexLoading = false;
        });
      } catch (e) {
        if (!mounted || epoch != _searchIndexEpoch) return;
        debugPrint('[书架搜索] 构建索引失败：$e');
        setState(() {
          _searchIndex = WritingSearchIndex.empty;
          _searchIndexLoading = false;
        });
      }
    }());
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _createWork(Book draft, Uint8List? coverBytes) async {
    try {
      final created = await BookIndex.create(
        title: draft.title,
        description: draft.description,
        group: draft.group,
        type: draft.type,
      );
      // 新建时选了封面：存到新作品的文件夹里
      if (coverBytes != null) {
        await CoverService.save(created.dir, coverBytes);
      }
      if (!mounted) return;
      BookIndex.invalidate();
      await _load(force: true);
      if (!mounted) return;
      setState(() => _sortMode = SortMode.nameAsc);
      debugPrint('[书架] 新建作品：${created.book.title}');
    } catch (e) {
      if (!mounted) return;
      _toast('新建作品失败：$e');
    }
  }

  Future<void> _deleteBook(Book book) async {
    final entry = _entries[book.id];
    if (entry == null) {
      _toast('删除失败：磁盘上找不到这部作品');
      return;
    }
    final moved = await BookIndex.moveToTrash(entry);
    if (!mounted) return;
    if (moved == null) {
      _toast('删除失败：文件可能被占用');
      return;
    }
    BookIndex.invalidate();
    await _load(force: true);
  }

  Future<void> _restoreBook(Book book) async {
    final entry = _trashEntries[book.id];
    if (entry == null) {
      _toast('恢复失败：回收站里找不到这部作品');
      return;
    }
    final ok = await BookIndex.restore(entry);
    if (!mounted) return;
    if (!ok) {
      _toast('恢复失败：原位置已有同名作品');
      return;
    }
    await _load();
  }

  Future<void> _deleteForever(Book book) async {
    final entry = _trashEntries[book.id];
    if (entry == null) return;
    // 彻底删除不可恢复，必须二次确认
    final sure = await _confirm('彻底删除作品', '「${book.title}」将被永久删除，无法恢复。确定吗？');
    if (!sure) return;
    final ok = await BookIndex.deleteForever(entry);
    if (!mounted) return;
    if (!ok) {
      _toast('彻底删除失败');
      return;
    }
    await _load();
  }

  Future<void> _clearTrash() async {
    final sure = await _confirm('清空回收站', '回收站里的所有作品都会被永久删除，无法恢复。');
    if (!sure) return;
    await BookIndex.clearTrash();
    if (!mounted) return;
    await _load();
  }

  /// 通用二次确认弹窗。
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

  /// 改书名：只改 作品.json 里的 title，目录名是作品 ID 不用动。
  void _toggleBatchMode() => setState(() { _batchMode = !_batchMode; if (!_batchMode) _selectedIds.clear(); });
  void _toggleSelection(String id) => setState(() { if (_selectedIds.contains(id)) { _selectedIds.remove(id); } else { _selectedIds.add(id); } });
  Future<void> _batchDelete() async {
    final targets = _books.where((b) => _selectedIds.contains(b.id)).toList();
    for (final book in targets) {
      final entry = _entries[book.id];
      if (entry != null) await BookIndex.moveToTrash(entry);
    }
    if (!mounted) return;
    setState(() { _selectedIds.clear(); _batchMode = false; });
    await _load();
  }
  void _showCreateDialog() => showDialog(
      context: context,
      builder: (_) => CreateWorkDialog(
        onCreate: _createWork,
        existingGroups: _books.map((b) => b.group).toSet().toList(),
      ));
  Future<int> _entrySize(BookEntry entry) async {
    try {
      if (entry.isTxt) return await File(entry.txtPath!).length();
      return await FileSystemService.directorySize(entry.dir);
    } catch (_) {
      return 0;
    }
  }

  void _showBookDetail(Book book) {
    final entry = _entries[book.id];
    final storagePath = entry == null
        ? ''
        : (entry.isTxt ? (entry.txtPath ?? '') : entry.dir);
    final sizeFuture = entry == null
        ? Future<int>.value(0)
        : _entrySize(entry);
    showDialog(
      context: context,
      builder: (_) => _BookDetailDialog(
        book: book,
        storagePath: storagePath,
        sizeFuture: sizeFuture,
        onDelete: () => _deleteBook(book),
        onEdit: () {
          Navigator.of(context).pop();
          _editBook(book);
        },
      ),
    );
  }
  /// 修改作品：分组 / 简介（右键菜单「修改」）。
  Future<void> _editBook(Book book) async {
    final entry = _entries[book.id];
    if (entry == null) {
      _toast('找不到这部作品的文件');
      return;
    }
    final result = await showDialog<_BookEditResult>(
      context: context,
      builder: (_) => _EditBookDialog(
        initialTitle: book.title,
        initialGroup: book.group,
        initialDescription: book.description,
        initialCoverPath: _covers[book.id],
        existingGroups: _books.map((b) => b.group).toSet().toList(),
      ),
    );
    if (result == null) return;

    // 书名改了 → 先把文件夹改名（目录名就是作品名），后面都用改名后的目录
    var target = entry;
    final newTitle = result.title.trim();
    if (newTitle.isNotEmpty && newTitle != book.title) {
      final renamed = await BookIndex.renameTitle(entry, newTitle);
      if (renamed == null) {
        if (mounted) _toast('改名失败：目标名字不可用');
        return;
      }
      target = renamed;
    }

    final ok = await BookIndex.updateMeta(target,
        group: result.group, description: result.description);
    if (result.coverBytes != null) {
      await CoverService.save(target.dir, result.coverBytes!);
    } else if (result.removeCover) {
      await CoverService.remove(target.dir);
    }
    if (!mounted) return;
    if (!ok) {
      _toast('保存失败：文件可能被占用');
      return;
    }
    await _load(force: true);
  }

  /// 点顶栏搜索结果：打开对应作品，并按命中类型定位。
  Future<void> _openSearchItem(WritingSearchItem item, String query) async {
    Book? book;
    for (final b in _books) {
      if (b.id == item.bookId) {
        book = b;
        break;
      }
    }
    if (book == null) return;
    await _openBook(book, searchItem: item, searchQuery: query);
  }

  Future<void> _openBook(Book book,
      {WritingSearchItem? searchItem, String? searchQuery}) async {
    final query = searchQuery ?? '';
    var mode = EditorPaneMode.bodyOutline;
    String? initialChapterId;
    String? initialChapterTitle;
    String? initialVolumeId;
    var initialNoSelection = false;
    int? initialBodyStart;
    int? initialMatchLength;
    String? initialCardId;

    if (searchItem != null) {
      switch (searchItem.type) {
        case SearchType.work:
          break;
        case SearchType.chapter:
          initialChapterId = searchItem.chapterId;
          initialChapterTitle = searchItem.chapterTitle;
          if (query.isNotEmpty) {
            final start = searchItem.content.indexOf(query);
            if (start >= 0) {
              initialBodyStart = start;
              initialMatchLength = query.length;
            }
          }
          break;
        case SearchType.outline:
          mode = EditorPaneMode.dramaOutline;
          switch (searchItem.outlineScope) {
            case OutlineScope.book:
              initialNoSelection = true;
              break;
            case OutlineScope.volume:
              initialVolumeId = searchItem.volumeId;
              break;
            case OutlineScope.chapter:
              initialChapterId = searchItem.chapterId;
              initialChapterTitle = searchItem.chapterTitle;
              break;
            case null:
              break;
          }
          break;
        case SearchType.card:
          mode = EditorPaneMode.dramaCard;
          initialCardId = searchItem.cardId;
          break;
        case SearchType.graph:
        case SearchType.all:
          break;
      }
    }

    final entry = _entries[book.id];
    if (entry != null && entry.isTxt) {
      // 还没升级的 txt：先解析成卷章在内存里读，改了才升级成文件夹
      await DocumentStore.i.openTxtWork(entry.txtPath!, book.title);
    } else {
      await DocumentStore.i.openBook(book.id,
          dir: entry?.dir, fallbackTitle: book.title);
    }
    if (!mounted) return;

    final err = DocumentStore.i.lastError;
    if (err != null) _toast(err);

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => EditorShell(
          bookId: book.id,
          initialMode: mode,
          initialChapterId: initialChapterId,
          initialChapterTitle: initialChapterTitle,
          initialVolumeId: initialVolumeId,
          initialNoSelection: initialNoSelection,
          initialBodyStart: initialBodyStart,
          initialMatchLength: initialMatchLength,
          initialCardId: initialCardId,
        ),
      ),
    );
    // 从编辑器返回后重新扫描书架（字数、上次编辑时间都会变）；有缓存所以很快
    if (mounted) {
      BookIndex.invalidate();
      await _load(force: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= 768;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Row(
        children: [
          if (isDesktop) AppSidebar(
            currentRoute: 'writing',
            onNavigateToFiles: widget.onNavigateToFiles,
            onNavigateToMaterials: widget.onNavigateToMaterials,
            onNavigateToStats: widget.onNavigateToStats,
            onNavigateToSettings: widget.onNavigateToSettings,
          ),
          Expanded(
            child: Column(
              children: [
                AppTopBar(
                  books: _books,
                  trashedBooks: _trashedBooks,
                  onSearch: (q) => setState(() => _searchQuery = q),
                  onRestore: _restoreBook,
                  onDeleteForever: _deleteForever,
                  onClearTrash: _clearTrash,
                  onToggleBatchMode: _toggleBatchMode,
                  currentSort: _sortMode,
                  onSortChanged: (m) => setState(() => _sortMode = m),
                  onImportTap: () => ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('导入功能即将推出')),
                  ),
                  viewMode: _viewMode,
                  onOpenBook: _openBook,
                  searchIndex: _searchIndex,
                  searchIndexLoading: _searchIndexLoading,
                  onOpenSearchItem: _openSearchItem,
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(32),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: AppSpacing.containerMaxWidth),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildHeader(),
                            const SizedBox(height: AppSpacing.sectionMargin),
                            _buildBookshelf(),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (_batchMode) BatchActionBar(
                  selectedCount: _selectedIds.length,
                  onCancel: _toggleBatchMode,
                  onGroupAction: () => ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('批量分组功能即将推出')),
                  ),
                  onExport: () => ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('批量导出功能即将推出')),
                  ),
                  onDelete: _batchDelete,
                ),
                if (!isDesktop) _buildMobileBottomNav(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Header: welcome + actions on top line, stats below ──
  Widget _buildHeader() {
    // 「上次编辑」取真正最近修改的那一部（不是列表第一项）
    final lastBook = pickLastEdited(_books);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Row 1: Welcome text | 上次编辑 | 新创作 | 视图
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const Expanded(
              child: Text('欢迎回来，创作者',
                style: TextStyle(fontSize: 40, fontWeight: FontWeight.w700,
                    height: 48 / 40, letterSpacing: -0.8, color: AppColors.onBackground),
              ),
            ),
            // 最近：点击直接打开这部作品
            if (lastBook != null) ...[
              RecentLink(
                title: lastBook.title,
                time: lastBook.lastEditedAt,
                tooltip: '打开这部作品',
                onTap: () => _openBook(lastBook),
              ),
              const SizedBox(width: 16),
            ],
            // 新创作 button
            SizedBox(
              height: 40,
              child: FilledButton.icon(
                onPressed: _showCreateDialog,
                icon: const Icon(Icons.add, size: 20),
                label: const Text('新创作'),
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
            // 视图 toggle
            IconButton(
              onPressed: () => setState(() {
                _viewMode = ViewMode.values[(_viewMode.index + 1) % ViewMode.values.length];
              }),
              icon: Icon(
                _viewMode == ViewMode.single ? Icons.view_list
                    : _viewMode == ViewMode.multi ? Icons.grid_view : Icons.folder,
                size: 22,
              ),
              splashRadius: 20,
              color: AppColors.onSurfaceVariant,
              tooltip: _viewMode == ViewMode.single ? '单列' : _viewMode == ViewMode.multi ? '多列' : '分组',
            ),
          ],
        ),
        const SizedBox(height: 12),
        // Row 2: Stats
        Wrap(
          spacing: 24,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _buildStat('作品', '${_filteredBooks.length}'),
            _buildDivider(),
            _buildStat('总字数', _formatCount(_totalWords)),
            _buildDivider(),
            _buildStat('今日', _formatCount(_todayWords)),
            _buildDivider(),
            _buildStat('连续', '$_streakDays 天'),
          ],
        ),
      ],
    );
  }

  Widget _buildStat(String label, String value) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.72, color: AppColors.outline)),
        const SizedBox(width: 8),
        Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.primary)),
      ],
    );
  }

  Widget _buildDivider() => const SizedBox(height: 12, child: VerticalDivider(width: 1, color: AppColors.outlineVariant));

  // ── Bookshelf ──

  Widget _buildBookshelf() {
    final books = _filteredBooks;

    if (_viewMode == ViewMode.single) {
      return Column(
        children: [
          ...books.map((book) => Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: HoverLift(
              borderRadius: BorderRadius.circular(AppRadius.lg),
              child: BookCardHorizontal(
                book: book, coverPath: _covers[book.id], batchMode: _batchMode,
                selected: _selectedIds.contains(book.id),
                onSelectToggle: () => _toggleSelection(book.id),
                onTap: () => _openBook(book),
                onLongPress: () => _showBookDetail(book),
              ),
            ),
          )),
          HoverLift(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            child: CreateNewBookRow(onTap: _showCreateDialog),
          ),
        ],
      );
    }

    if (_viewMode == ViewMode.grouped) return _buildGroupedView(books);

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4, mainAxisSpacing: AppSpacing.gridGutter,
        crossAxisSpacing: AppSpacing.gridGutter, childAspectRatio: 0.52,
      ),
      itemCount: books.length + 1,
      itemBuilder: (context, index) {
        if (index == books.length) {
          return HoverLift(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            child: CreateNewBookCard(onTap: _showCreateDialog),
          );
        }
        final book = books[index];
        return HoverLift(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          child: BookCard(
            book: book, coverPath: _covers[book.id], batchMode: _batchMode,
            selected: _selectedIds.contains(book.id),
            onSelectToggle: () => _toggleSelection(book.id),
            onTap: () => _openBook(book),
            onLongPress: () => _showBookDetail(book),
          ),
        );
      },
    );
  }

  Widget _buildGroupedView(List<Book> books) {
    final grouped = <String, List<Book>>{};
    for (final book in books) { grouped.putIfAbsent(book.group, () => []).add(book); }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: grouped.entries.map((entry) => Padding(
        padding: const EdgeInsets.only(bottom: 32),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(entry.key,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: AppColors.onBackground),
          ),
          const SizedBox(height: 16),
          GridView.builder(
            shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4, mainAxisSpacing: AppSpacing.gridGutter,
              crossAxisSpacing: AppSpacing.gridGutter, childAspectRatio: 0.52,
            ),
            itemCount: entry.value.length,
            itemBuilder: (context, index) {
              final book = entry.value[index];
              return HoverLift(
                borderRadius: BorderRadius.circular(AppRadius.lg),
                child: BookCard(
                  book: book, coverPath: _covers[book.id], batchMode: _batchMode,
                  selected: _selectedIds.contains(book.id),
                  onSelectToggle: () => _toggleSelection(book.id),
                  onTap: () => _openBook(book),
                  onLongPress: () => _showBookDetail(book),
                ),
              );
            },
          ),
        ]),
      )).toList(),
    );
  }

  // ── Mobile bottom nav ──

  Widget _buildMobileBottomNav() {
    return Container(
      height: 64,
      decoration: BoxDecoration(
        color: AppColors.background,
        border: const Border(top: BorderSide(color: AppColors.outlineVariant)),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
        boxShadow: [BoxShadow(color: Colors.black.withAlpha(8), blurRadius: 16, offset: const Offset(0, -2))],
      ),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
        _buildMobileNavItem(Icons.edit, '写作', true),
        _buildMobileNavItem(Icons.add_circle, '创作', false),
        _buildMobileNavItem(Icons.description, '文件', false),
        _buildMobileNavItem(Icons.inventory_2, '素材', false),
        _buildMobileNavItem(Icons.settings, '设置', false),
      ]),
    );
  }

  Widget _buildMobileNavItem(IconData icon, String label, bool active) {
    return InkWell(
      onTap: () {},
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(icon, size: 22, color: active ? AppColors.primary : AppColors.onSurfaceVariant),
        const SizedBox(height: 4),
        Text(label, style: TextStyle(fontSize: 10,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            color: active ? AppColors.primary : AppColors.onSurfaceVariant)),
      ]),
    );
  }

  String _formatCount(int count) {
    if (count >= 10000) return '${(count / 10000).toStringAsFixed(1)}万';
    return count.toString();
  }
}

// ── Book Detail Dialog ──
class _BookDetailDialog extends StatelessWidget {
  final Book book;
  final String storagePath;
  final Future<int> sizeFuture;
  final VoidCallback onDelete;
  final VoidCallback? onEdit;
  const _BookDetailDialog(
      {required this.book,
      required this.storagePath,
      required this.sizeFuture,
      required this.onDelete,
      this.onEdit});

  static const _valueStyle = TextStyle(
      fontSize: 14, fontWeight: FontWeight.w400, color: AppColors.onSurface);

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      // 居中显示（作者要求与其它弹窗统一，不再靠右）
      child: Container(
        width: MediaQuery.of(context).size.width * 0.5,
        constraints: const BoxConstraints(maxWidth: 420),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppRadius.xl),
          border: Border.all(color: AppColors.outlineVariant),
          boxShadow: [BoxShadow(color: Colors.black.withAlpha(12), blurRadius: 40, offset: const Offset(0, 10))],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                const Text('作品详情', style: TextStyle(fontSize: 18,
                    fontWeight: FontWeight.w600, color: AppColors.onBackground)),
                IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close, size: 20),
                    splashRadius: 16, color: AppColors.outline),
              ]),
              const SizedBox(height: 24),
              _detailRow('名称', book.title),
              _detailRow(
                '简介',
                book.description.trim().isEmpty
                    ? '（还没有简介）'
                    : (book.description.trim().length > 100
                        ? '${book.description.trim().substring(0, 100)}…'
                        : book.description.trim()),
              ),
              _detailRow('类型', book.type == BookType.book ? '书籍' : '文章'),
              _detailRow('字数', '${book.wordCount}'),
              _detailRow('分组', book.group.isEmpty ? '未分类' : book.group),
              _detailRowChild(
                '占用空间',
                FutureBuilder<int>(
                  future: sizeFuture,
                  builder: (context, snap) {
                    final text = snap.hasError
                        ? '读取失败'
                        : (snap.hasData
                            ? formatStorageSize(snap.data!)
                            : '计算中…');
                    return Text(text, style: _valueStyle);
                  },
                ),
              ),
              _detailRow('存储位置', storagePath.isEmpty ? '未找到作品文件夹' : storagePath),
            ]),
          ),
          const Divider(color: AppColors.outlineVariant),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('导出')),
              const SizedBox(width: 8),
              TextButton(onPressed: () { if (onEdit != null) { onEdit!(); } else { Navigator.of(context).pop(); } }, child: const Text('修改')),
              const SizedBox(width: 8),
              TextButton(
                onPressed: () { onDelete(); Navigator.of(context).pop(); },
                style: TextButton.styleFrom(foregroundColor: AppColors.error),
                child: const Text('删除'),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _detailRow(String label, String value) =>
      _detailRowChild(label, Text(value, style: _valueStyle));

  Widget _detailRowChild(String label, Widget value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 72, child: Text(label, style: const TextStyle(fontSize: 13, color: AppColors.outline))),
        Expanded(child: value),
      ]),
    );
  }
}

// ── 修改作品：分组 / 简介 ──

class _BookEditResult {
  /// 新的作品名称（改名也在这一个弹窗里完成）
  final String title;
  final String group;
  final String description;

  /// 新选的封面（PNG 字节）；为 null 表示没换封面
  final Uint8List? coverBytes;

  /// 是否要移除封面（恢复默认样式）
  final bool removeCover;

  const _BookEditResult({
    required this.title,
    required this.group,
    required this.description,
    this.coverBytes,
    this.removeCover = false,
  });
}

class _EditBookDialog extends StatefulWidget {
  final String initialTitle;
  final String initialGroup;
  final String initialDescription;
  final String? initialCoverPath;
  final List<String> existingGroups;
  const _EditBookDialog({
    required this.initialTitle,
    required this.initialGroup,
    required this.initialDescription,
    this.initialCoverPath,
    this.existingGroups = const [],
  });

  @override
  State<_EditBookDialog> createState() => _EditBookDialogState();
}

class _EditBookDialogState extends State<_EditBookDialog> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _groupCtrl;
  late final TextEditingController _descCtrl;

  /// 新选的封面（还没保存到磁盘）
  Uint8List? _coverBytes;
  bool _removeCover = false;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.initialTitle);
    _groupCtrl = TextEditingController(text: widget.initialGroup);
    _descCtrl = TextEditingController(text: widget.initialDescription);
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _groupCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  bool get _hasCover => _coverBytes != null ||
      (!_removeCover &&
          widget.initialCoverPath != null &&
          widget.initialCoverPath!.isNotEmpty &&
          File(widget.initialCoverPath!).existsSync());

  Widget _coverPreview() {
    if (!_hasCover) {
      return Container(
        width: 80,
        height: 120,
        decoration: BoxDecoration(
          color: AppColors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: AppColors.outlineVariant),
        ),
        child: const Center(
          child: Text('默认', style: TextStyle(fontSize: 12, color: AppColors.outline)),
        ),
      );
    }
    final image = _coverBytes != null
        ? MemoryImage(_coverBytes!) as ImageProvider
        : FileImage(File(widget.initialCoverPath!)) as ImageProvider;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: Image(image: image, width: 80, height: 120, fit: BoxFit.cover),
    );
  }

  Future<void> _pickCover() async {
    final paths = await ImportBridge.pickFiles();
    if (paths.isEmpty || !mounted) return;
    final bytes = await readBinaryFile(paths.first);
    if (bytes == null) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('读不出这张图片')));
      }
      return;
    }
    if (!mounted) return;
    final cropped = await showDialog<Uint8List>(
      context: context,
      builder: (_) => CoverCropDialog(bytes: bytes),
    );
    if (cropped == null || !mounted) return;
    setState(() {
      _coverBytes = cropped;
      _removeCover = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('修改作品'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('作品名称', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.onSurfaceVariant)),
          const SizedBox(height: 6),
          TextField(
            controller: _titleCtrl,
            style: const TextStyle(fontSize: 14),
            decoration: const InputDecoration(hintText: '作品名称'),
          ),
          const SizedBox(height: 18),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _coverPreview(),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('封面',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.onSurfaceVariant)),
                const SizedBox(height: 4),
                const Text('可以上传图片并框选裁剪；不上传就用默认样式，卡片尺寸不变。',
                    style: TextStyle(fontSize: 12, height: 1.4, color: AppColors.outline)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 4, children: [
                  OutlinedButton.icon(
                    onPressed: _pickCover,
                    icon: const Icon(Icons.image_outlined, size: 16),
                    label: Text(_hasCover ? '更换封面' : '选择图片'),
                  ),
                  if (_hasCover)
                    TextButton(
                      onPressed: () => setState(() {
                        _coverBytes = null;
                        _removeCover = true;
                      }),
                      child: const Text('恢复默认'),
                    ),
                ]),
              ]),
            ),
          ]),
          const SizedBox(height: 18),
          const Text('作品分组', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.onSurfaceVariant)),
          const SizedBox(height: 6),
          GroupPicker(
            initialValue: widget.initialGroup,
            existingGroups: widget.existingGroups,
            onChanged: (v) => _groupCtrl.text = v,
          ),
          const SizedBox(height: 18),
          const Text('作品简介', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.onSurfaceVariant)),
          const SizedBox(height: 6),
          TextField(
            controller: _descCtrl,
            maxLines: 4,
            style: const TextStyle(fontSize: 14),
            decoration: const InputDecoration(hintText: '一句话或一段话，介绍这部作品'),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: () {
            Navigator.pop(
              context,
              _BookEditResult(
                title: _titleCtrl.text.trim(),
                group: _groupCtrl.text.trim().isEmpty ? '未分类' : _groupCtrl.text.trim(),
                description: _descCtrl.text.trim(),
                coverBytes: _coverBytes,
                removeCover: _removeCover,
              ),
            );
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}