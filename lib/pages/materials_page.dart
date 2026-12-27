import 'package:flutter/material.dart' hide MaterialType;
import '../theme/app_theme.dart';
import '../data/import_bridge.dart';
import '../data/material_index.dart';
import '../models/material_item.dart';
import '../widgets/sidebar.dart';
import '../widgets/material_top_bar.dart';
import '../widgets/material_card.dart';
import '../data/file_system_service.dart' show TrashEntry;
import '../widgets/batch_bar.dart';
import '../widgets/recent_link.dart';

enum MaterialViewMode { list, grid, grouped, type }

class MaterialsPage extends StatefulWidget {
  final VoidCallback? onNavigateToWriting;
  final VoidCallback? onNavigateToFiles;
  final VoidCallback? onNavigateToStats;
  final VoidCallback? onNavigateToSettings;

  const MaterialsPage({
    super.key,
    this.onNavigateToWriting, this.onNavigateToFiles,
    this.onNavigateToStats, this.onNavigateToSettings,
  });

  @override
  State<MaterialsPage> createState() => _MaterialsPageState();
}

class _MaterialsPageState extends State<MaterialsPage> {
  List<MaterialItem> _items = [];
  List<MaterialItem> _trash = [];
  MaterialViewMode _viewMode = MaterialViewMode.grid;
  String _sortMode = 'date';
  bool _batchMode = false;
  final Set<String> _selectedIds = {};
  String _searchQuery = '';
  final GlobalKey _recentKey = GlobalKey();
  String? _recentTargetId;
  int _topBarEpoch = 0;

  /// 分组视图下钻后的分组名（null = 看全部）。
  String? _groupFilter;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// 素材数据来自磁盘：作品内 `素材/` + 数据根的全局 `素材/`。
  Future<void> _load() async {
    try {
      final entries = await MaterialIndex.scan();
      final trash = await MaterialIndex.trash();
      if (!mounted) return;
      setState(() {
        _entries = {for (final e in entries) e.path: e};
        _items = [for (final e in entries) e.toItem()];
        _trashEntries = {for (final t in trash) t.relativePath: t};
        _trash = [
          for (final t in trash)
            MaterialItem(
              id: t.relativePath,
              name: t.name,
              type: MaterialIndex.typeOf(t.name),
              group: t.relativePath.contains('/') ? t.relativePath.split('/')[1] : '未归属',
              uploadedAt: t.deletedAt,
              lastOpenedAt: t.deletedAt,
              deletedAt: t.deletedAt,
            ),
        ];
      });
    } catch (e) {
      if (!mounted) return;
      _toast('读取素材失败：$e');
    }
  }

  /// 路径 → 素材条目 / 回收站记录
  Map<String, MaterialEntry> _entries = {};
  Map<String, TrashEntry> _trashEntries = {};

  void _toast(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  List<MaterialItem> get _filtered {
    var list = List<MaterialItem>.from(_items);
    if (_groupFilter != null) {
      list = list.where((i) => i.group == _groupFilter).toList();
    }
    if (_searchQuery.isNotEmpty) { list = list.where((i) => i.name.contains(_searchQuery) || i.description.contains(_searchQuery)).toList(); }
    switch (_sortMode) {
      case 'name': list.sort((a, b) => a.name.compareTo(b.name));
      case 'date': list.sort((a, b) => b.uploadedAt.compareTo(a.uploadedAt));
      case 'size': list.sort((a, b) => b.size.compareTo(a.size));
      case 'type': list.sort((a, b) => a.type.label.compareTo(b.type.label));
    }
    return list;
  }


  int _countByType(MaterialType t) => _items.where((i) => i.type == t).length;
  int get _docCount => _countByType(MaterialType.document);
  int get _pdfCount => _countByType(MaterialType.pdf);
  int get _imgCount => _countByType(MaterialType.image);
  int get _otherCount => _countByType(MaterialType.video) + _countByType(MaterialType.audio) + _countByType(MaterialType.other);

  MaterialItem? get _lastUsed {
    if (_items.isEmpty) return null;
    var latest = _items.first;
    for (final i in _items) { if (i.lastOpenedAt.isAfter(latest.lastOpenedAt)) latest = i; }
    return latest;
  }

  /// 上传素材：选文件 → 选择归属（某作品 / 全局）→ 复制进对应素材目录。
  Future<void> _uploadMaterial() async {
    final paths = await ImportBridge.pickFiles();
    if (paths.isEmpty || !mounted) return;

    final works = await MaterialIndex.workNames();
    if (!mounted) return;
    final target = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('放到哪里？'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, ''),
            child: const Text('未归属（全局素材）'),
          ),
          ...works.map((w) => SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, w),
                child: Text('作品：$w'),
              )),
        ],
      ),
    );
    if (target == null) return;

    final count =
        await MaterialIndex.upload(paths, workTitle: target.isEmpty ? null : target);
    if (!mounted) return;
    _toast(count == 0 ? '上传失败：文件可能被占用' : '已上传 $count 个素材');
    await _load();
  }

  Future<void> _delete(MaterialItem item) async {
    final entry = _entries[item.id];
    if (entry == null) return;
    final ok = await MaterialIndex.delete(entry);
    if (!mounted) return;
    if (!ok) {
      _toast('删除失败：文件可能被占用');
      return;
    }
    await _load();
  }

  Future<void> _restore(MaterialItem item) async {
    final entry = _trashEntries[item.id];
    if (entry == null) return;
    final ok = await MaterialIndex.restore(entry);
    if (!mounted) return;
    if (!ok) _toast('恢复失败：原位置已有同名文件');
    await _load();
  }

  Future<void> _deleteForever(MaterialItem item) async {
    // 彻底删除不可恢复，必须二次确认
    final sure = await _confirm('彻底删除素材', '「${item.name}」将被永久删除，无法恢复。确定吗？');
    if (!sure) return;
    final entry = _trashEntries[item.id];
    if (entry != null) await MaterialIndex.deleteForever(entry);
    if (!mounted) return;
    await _load();
  }

  Future<void> _clearTrash() async {
    final sure = await _confirm('清空回收站', '回收站里的所有素材都会被永久删除，无法恢复。');
    if (!sure) return;
    for (final entry in _trashEntries.values) {
      await MaterialIndex.deleteForever(entry);
    }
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
  void _toggleBatch() => setState(() { _batchMode = !_batchMode; if (!_batchMode) _selectedIds.clear(); });
  void _toggleSel(String id) => setState(() { if (_selectedIds.contains(id)) { _selectedIds.remove(id); } else { _selectedIds.add(id); } });
  Future<void> _batchDelete() async {
    final targets = _items.where((i) => _selectedIds.contains(i.id)).toList();
    var failed = 0;
    for (final item in targets) {
      final entry = _entries[item.id];
      if (entry == null) continue;
      if (!await MaterialIndex.delete(entry)) failed++;
    }
    if (!mounted) return;
    if (failed > 0) _toast('$failed 个素材删除失败');
    setState(() {
      _selectedIds.clear();
      _batchMode = false;
    });
    await _load();
  }
  Future<void> _openItem(MaterialItem item) async {
    final entry = _entries[item.id];
    if (entry == null) return;
    final ok = await MaterialIndex.open(entry);
    if (!mounted) return;
    if (!ok) {
      _toast('无法打开：${item.name}');
      return;
    }
    // 打开后刷新：使用时间变了，「最近」和排序会更新
    await _load();
  }

  /// 点「最近」：选中并高亮那个素材（必要时清掉筛选、切到能看见的视图）。
  void _jumpToRecent() {
    final last = _lastUsed;
    if (last == null) return;
    setState(() {
      if (_searchQuery.isNotEmpty) {
        _searchQuery = '';
        _topBarEpoch++;
      }
      _groupFilter = null;
      if (_viewMode == MaterialViewMode.grouped || _viewMode == MaterialViewMode.type) {
        _viewMode = MaterialViewMode.list;
      }
      _selectedIds
        ..clear()
        ..add(last.id);
      _recentTargetId = last.id;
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
  // 上传不再弹元数据表单，直接选文件 + 选归属
  Future<void> _showUpload() => _uploadMaterial();

  void _showContextMenu(MaterialItem item) {
    showDialog(
      context: context,
      builder: (ctx) => SimpleDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
        contentPadding: EdgeInsets.zero,
        children: [
          _ctxOpt(Icons.open_in_new, '打开', () { Navigator.pop(ctx); _openItem(item); }),
          _ctxOpt(Icons.edit, '重命名', () => Navigator.pop(ctx)),
          _ctxOpt(Icons.delete_outline, '删除', () { Navigator.pop(ctx); _delete(item); }),
          _ctxOpt(Icons.download, '导出', () => Navigator.pop(ctx)),
          _ctxOpt(Icons.content_copy, '复制路径', () => Navigator.pop(ctx)),
          _ctxOpt(Icons.info_outline, '属性', () => Navigator.pop(ctx)),
        ]),
    );
  }

  Widget _ctxOpt(IconData icon, String label, VoidCallback onTap) => SimpleDialogOption(
    onPressed: onTap,
    child: Row(children: [Icon(icon, size: 20, color: AppColors.onSurfaceVariant), const SizedBox(width: 12),
      Text(label, style: const TextStyle(fontSize: 14, color: AppColors.onSurface))]));

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= 768;
    final last = _lastUsed;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Row(children: [
        if (isDesktop) AppSidebar(
          currentRoute: 'materials',
          onNavigateToWriting: widget.onNavigateToWriting,
          onNavigateToFiles: widget.onNavigateToFiles,
          onNavigateToStats: widget.onNavigateToStats,
          onNavigateToSettings: widget.onNavigateToSettings,
        ),
        Expanded(child: Column(children: [
          MaterialTopBar(key: ValueKey(_topBarEpoch),
            allItems: _items, trashedItems: _trash,
            onSearch: (q) => setState(() => _searchQuery = q),
            onRestore: _restore, onDeleteForever: _deleteForever, onClearTrash: _clearTrash,
            onToggleBatchMode: _toggleBatch, currentSort: _sortMode,
            onSortChanged: (s) => setState(() => _sortMode = s),
            onImportTap: _showUpload, onOpenItem: _openItem,
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(32),
              child: Center(child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: AppSpacing.containerMaxWidth),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _buildHeader(last),
                  const SizedBox(height: AppSpacing.sectionMargin),
                  _buildContent(),
                ]),
              )),
            ),
          ),
          if (_batchMode) BatchActionBar(
            selectedCount: _selectedIds.length, onCancel: _toggleBatch,
            onGroupAction: () => ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('批量移动即将推出'))),
            onExport: () => ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('批量导出即将推出'))),
            onDelete: _batchDelete,
          ),
          if (!isDesktop) _buildMobileNav(),
        ])),
      ]),
    );
  }

  Widget _buildHeader(MaterialItem? last) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        const Expanded(child: Text('管理你的素材',
          style: TextStyle(fontSize: 40, fontWeight: FontWeight.w700,
              height: 48 / 40, letterSpacing: -0.8, color: AppColors.onBackground))),
        if (last != null) ...[
          RecentLink(
            title: last.name,
            time: last.lastOpenedAt,
            tooltip: '定位并选中这个素材',
            onTap: _jumpToRecent,
          ),
          const SizedBox(width: 16),
        ],
        SizedBox(height: 40, child: FilledButton.icon(
          onPressed: _showUpload, icon: const Icon(Icons.add, size: 20), label: const Text('上传素材'),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primary, foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
            textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            padding: const EdgeInsets.symmetric(horizontal: 32)),
        )),
        const SizedBox(width: 8),
        IconButton(
          onPressed: () => setState(() { _viewMode = MaterialViewMode.values[(_viewMode.index + 1) % 4]; }),
          icon: Icon(_viewMode == MaterialViewMode.list ? Icons.view_list
              : _viewMode == MaterialViewMode.grid ? Icons.grid_view
              : _viewMode == MaterialViewMode.grouped ? Icons.folder
              : Icons.category, size: 22),
          splashRadius: 20, color: AppColors.onSurfaceVariant,
          tooltip: ['列表', '网格', '分组', '分类'][_viewMode.index],
        ),
      ]),
      const SizedBox(height: 12),
      if (_groupFilter != null) ...[
        InkWell(
          onTap: () => setState(() => _groupFilter = null),
          borderRadius: BorderRadius.circular(AppRadius.pill),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.secondaryContainer.withAlpha(70),
              borderRadius: BorderRadius.circular(AppRadius.pill),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text('分组：$_groupFilter',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.primary)),
              const SizedBox(width: 6),
              const Icon(Icons.close, size: 14, color: AppColors.primary),
            ]),
          ),
        ),
        const SizedBox(height: 12),
      ],
      Wrap(spacing: 24, crossAxisAlignment: WrapCrossAlignment.center, children: [
        _stat('素材', '${_items.length}'),
        _divider(),
        _stat('文档', '$_docCount'),
        _divider(),
        _stat('PDF', '$_pdfCount'),
        _divider(),
        _stat('图片', '$_imgCount'),
        _divider(),
        _stat('其他', '$_otherCount'),
      ]),
    ]);
  }

  Widget _stat(String label, String val) => Row(mainAxisSize: MainAxisSize.min, children: [
    Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.72, color: AppColors.outline)),
    const SizedBox(width: 8),
    Text(val, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.primary)),
  ]);
  Widget _divider() => const SizedBox(height: 12, child: VerticalDivider(width: 1, color: AppColors.outlineVariant));

  Widget _buildContent() {
    final items = _filtered;
    switch (_viewMode) {
      case MaterialViewMode.list:    return _buildList(items);
      case MaterialViewMode.grid:    return _buildGrid(items);
      case MaterialViewMode.grouped: return _buildGrouped(items);
      case MaterialViewMode.type:    return _buildType(items);
    }
  }

  Widget _buildGrid(List<MaterialItem> items) {
    return GridView.builder(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4, mainAxisSpacing: AppSpacing.gridGutter,
        crossAxisSpacing: AppSpacing.gridGutter, childAspectRatio: 0.65),
      itemCount: items.length + 1,
      itemBuilder: (_, i) {
        if (i == items.length) return UploadNewMaterialGridCard(onTap: _showUpload);
        final item = items[i];
        return MaterialGridCard(key: item.id == _recentTargetId ? _recentKey : null, item: item,
          batchMode: _batchMode, selected: _selectedIds.contains(item.id),
          onSelectToggle: () => _toggleSel(item.id),
          onTap: () => _openItem(item), onDoubleTap: () => _openItem(item),
          onLongPress: () => _showContextMenu(item));
      });
  }

  Widget _buildList(List<MaterialItem> items) {
    return Column(children: [
      ...items.map((item) => Padding(padding: const EdgeInsets.only(bottom: 12),
        child: MaterialListRow(key: item.id == _recentTargetId ? _recentKey : null, item: item,
          batchMode: _batchMode, selected: _selectedIds.contains(item.id),
          onSelectToggle: () => _toggleSel(item.id),
          onTap: () => _openItem(item), onDoubleTap: () => _openItem(item),
          onLongPress: () => _showContextMenu(item)))),
      UploadNewMaterialListRow(onTap: _showUpload),
    ]);
  }

  Widget _buildGrouped(List<MaterialItem> items) {
    final groups = <String, List<MaterialItem>>{};
    for (final i in items) { groups.putIfAbsent(i.group, () => []).add(i); }
    return Column(children: groups.entries.map((e) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: MaterialGroupCard(groupName: e.key, count: e.value.length,
        onTap: () => setState(() {
          // 点分组 = 下钻到该分组，切回列表更直观
          _groupFilter = e.key;
          _viewMode = MaterialViewMode.list;
        }),
        onLongPress: () {}),
    )).toList());
  }

  Widget _buildType(List<MaterialItem> items) {
    return Column(children: MaterialTypeX.systemCategories.where((t) => items.any((i) => i.type == t)).map((t) {
      final catItems = items.where((i) => i.type == t).toList();
      return MaterialTypeSection(
        materialType: t, items: catItems,
        onItemTap: _openItem, onItemLongPress: _showContextMenu);
    }).toList());
  }

  Widget _buildMobileNav() {
    return Container(height: 64,
      decoration: BoxDecoration(color: AppColors.background,
        border: const Border(top: BorderSide(color: AppColors.outlineVariant)),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
        boxShadow: [BoxShadow(color: Colors.black.withAlpha(8), blurRadius: 16, offset: const Offset(0, -2))]),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
        _mobItem(Icons.edit, '写作', false, widget.onNavigateToWriting),
        _mobItem(Icons.add_circle, '新建', false, _showUpload),
        _mobItem(Icons.folder, '文件', false, widget.onNavigateToFiles),
        _mobItem(Icons.inventory_2, '素材', true, null),
        _mobItem(Icons.settings, '设置', false, widget.onNavigateToSettings),
      ]));
  }

  Widget _mobItem(IconData icon, String label, bool active, VoidCallback? onTap) => InkWell(onTap: onTap,
    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      Icon(icon, size: 22, color: active ? AppColors.primary : AppColors.onSurfaceVariant),
      const SizedBox(height: 4),
      Text(label, style: TextStyle(fontSize: 10, fontWeight: active ? FontWeight.w600 : FontWeight.w400,
          color: active ? AppColors.primary : AppColors.onSurfaceVariant)),
    ]));
}
