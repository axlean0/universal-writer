import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';
import 'search_overlay.dart';
import '../models/book.dart';
import '../data/writing_search_index.dart';
import 'search_filter_chips.dart';

/// Top bar with search, recycle bin, history, and more menu.
class AppTopBar extends StatefulWidget {
  final List<Book> books;
  final List<Book> trashedBooks;
  final Function(String) onSearch;
  final Function(Book) onRestore;
  final Function(Book) onDeleteForever;
  final VoidCallback onClearTrash;
  final VoidCallback onToggleBatchMode;
  final SortMode currentSort;
  final Function(SortMode) onSortChanged;
  final VoidCallback onImportTap;
  final ViewMode viewMode;
  final Function(Book) onOpenBook;

  /// 书架内容的全局搜索索引（作品 / 正文 / 大纲 / 卡片），由书架页异步构建。
  final WritingSearchIndex searchIndex;
  final bool searchIndexLoading;

  /// 点搜索结果：由书架页负责打开作品并定位到章节 / 大纲 / 卡片。
  final void Function(WritingSearchItem item, String query) onOpenSearchItem;

  const AppTopBar({
    super.key,
    required this.books,
    required this.trashedBooks,
    required this.onSearch,
    required this.onRestore,
    required this.onDeleteForever,
    required this.onClearTrash,
    required this.onToggleBatchMode,
    required this.currentSort,
    required this.onSortChanged,
    required this.onImportTap,
    required this.viewMode,
    required this.onOpenBook,
    required this.searchIndex,
    this.searchIndexLoading = false,
    required this.onOpenSearchItem,
  });

  @override
  State<AppTopBar> createState() => _AppTopBarState();
}

class _AppTopBarState extends State<AppTopBar> {
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();/// 搜索框和面板共用的点击组
 final Object _searchGroup = Object();
  bool _searchPanelOpen = false;
  SearchFilterState _filterState = const SearchFilterState();

  /// 弹窗里的类型筛选顺序，和素材页的「全部 + 类型」一致。
  static const _searchTypes = [
    SearchType.work,
    SearchType.chapter,
    SearchType.outline,
    SearchType.card,
    SearchType.graph,
  ];

  String get _query => _searchController.text.trim();

  Map<String, int> get _typeCounts => {
    for (final type in _searchTypes) type.label: widget.searchIndex.counts[type] ?? 0,
  };

  /// 按关键词 + 选中的类型筛出结果（和素材页一样最多显示 6 条）。
  List<WritingSearchItem> get _results {
    final q = _query;
    if (q.isEmpty) return const [];
    return widget.searchIndex.items
        .where((item) {
          if (!_filterState.isAll &&
              !_filterState.selectedLabels.contains(item.type.label)) {
            return false;
          }
          return item.matches(q);
        })
        .take(6)
        .toList();
  }

  @override
  void initState() {
    super.initState();
  }

  void _closeSearch() {
    setState(() => _searchPanelOpen = false);
    _searchFocus.unfocus();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.background.withAlpha(204),
        border: const Border(bottom: BorderSide(color: AppColors.outlineVariant, width: 0.5)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Expanded(child: _buildSearchArea()),
              const SizedBox(width: AppSpacing.stackMd),
              _buildTrashButton(),
              const SizedBox(width: 4),
              _buildHistoryButton(),
              const SizedBox(width: 4),
              _buildMoreButton(),
            ],
          ),
        ),
      ),
    );
  }

  // ──────────── Search ────────────

  Widget _buildSearchArea() {
    return TapRegion(
      groupId: _searchGroup,
      onTapOutside: (_) => _closeSearch(),
      child: Shortcuts(
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.escape): DismissIntent(),
        },
        child: Actions(
          actions: <Type, Action<Intent>>{
            DismissIntent: CallbackAction<DismissIntent>(
              onInvoke: (_) => _closeSearch(),
            ),
          },
          child: SearchOverlay(
            tapGroupId: _searchGroup,
            visible: _searchPanelOpen,
            panel: _buildSearchPanel(),
            anchor: SizedBox(
          height: 38,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 672),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(AppRadius.pill),
              border: Border.all(
                color: _searchFocus.hasFocus ? AppColors.primary : AppColors.outline,
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(color: Colors.black.withAlpha(8), blurRadius: 4, offset: const Offset(0, 1)),
              ],
            ),
            child: Row(
              children: [
                const Padding(
                  padding: EdgeInsets.only(left: 16, right: 8),
                  child: Icon(Icons.search, size: 20, color: AppColors.outline),
                ),
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    focusNode: _searchFocus,
                    onChanged: (q) {
                      // 弹窗里的结果/提示是本地按关键词筛的，输入框自己也要重建
                      setState(() {});
                      widget.onSearch(q);
                    },
                    onTap: () => setState(() => _searchPanelOpen = true),
                    style: const TextStyle(fontSize: 15, color: AppColors.onSurface),
                    decoration: const InputDecoration(
                      hintText: '开始查找',
                      hintStyle: TextStyle(fontSize: 15, color: AppColors.outline),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(vertical: 8),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
          ),
        ),
      ),
    );
  }

  Widget _buildSearchPanel() {
    final query = _query;
    final results = _results;
    final loading = widget.searchIndexLoading;
    final showNoResults = query.isNotEmpty && !loading && results.isEmpty;
    final showResults = query.isNotEmpty && results.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 672, maxHeight: 500),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppRadius.xl),
          border: Border.all(color: AppColors.outlineVariant),
          boxShadow: [
            BoxShadow(color: Colors.black.withAlpha(12), blurRadius: 40, offset: const Offset(0, 10)),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: SearchFilterChips(
                labels: [for (final type in _searchTypes) type.label],
                counts: _typeCounts,
                showZeroCounts: true,
                onChanged: (state) => setState(() => _filterState = state),
              ),
            ),
            if (loading)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('正在整理搜索内容…',
                      style: TextStyle(fontSize: 12, color: AppColors.outline)),
                ),
              ),
            if (showResults)
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Divider(height: 1, color: AppColors.outlineVariant),
                      for (final item in results) _buildSearchResult(item),
                    ],
                  ),
                ),
              ),
            if (showNoResults)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('没有找到匹配内容',
                      style: TextStyle(fontSize: 13, color: AppColors.outline)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchResult(WritingSearchItem item) {
    final snippet = _snippetFor(item);
    return InkWell(
      onTap: () {
        final q = _query;
        _closeSearch();
        // 打开命中后清掉搜索词，回到书架时不会只剩一个被筛选过的空列表
        if (_searchController.text.isNotEmpty) {
          _searchController.clear();
          widget.onSearch('');
        }
        widget.onOpenSearchItem(item, q);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(_iconForType(item.type), size: 18, color: AppColors.primary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _typeBadge(item.type.label),
                    ],
                  ),
                  if (item.subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      item.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, color: AppColors.outline),
                    ),
                  ],
                  if (snippet != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      snippet,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Padding(
              padding: EdgeInsets.only(top: 2),
              child: Icon(Icons.near_me, size: 18, color: AppColors.secondary),
            ),
          ],
        ),
      ),
    );
  }

  /// 结果摘要：优先截取关键词附近，没有命中内容时显示开头。
  String? _snippetFor(WritingSearchItem item) {
    final content = item.content.trim();
    if (content.isEmpty) return null;
    final q = _query;
    final idx = q.isEmpty ? -1 : content.indexOf(q);
    if (idx < 0) {
      final text = content.replaceAll(RegExp(r'\s+'), ' ').trim();
      return text.length <= 80 ? text : '${text.substring(0, 80)}…';
    }
    final start = (idx - 28).clamp(0, content.length).toInt();
    final end = (idx + q.length + 48).clamp(0, content.length).toInt();
    final text = content.substring(start, end).replaceAll(RegExp(r'\s+'), ' ').trim();
    final prefix = start > 0 ? '…' : '';
    final suffix = end < content.length ? '…' : '';
    return '$prefix$text$suffix';
  }

  Widget _typeBadge(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(label, style: const TextStyle(fontSize: 10, color: AppColors.outline)),
    );
  }

  IconData _iconForType(SearchType type) {
    switch (type) {
      case SearchType.work:
        return Icons.menu_book_outlined;
      case SearchType.chapter:
        return Icons.article_outlined;
      case SearchType.outline:
        return Icons.account_tree_outlined;
      case SearchType.card:
        return Icons.style_outlined;
      case SearchType.graph:
        return Icons.hub_outlined;
      case SearchType.all:
        return Icons.search;
    }
  }

  // ──────────── Trash ────────────

  Widget _buildTrashButton() {
    return Builder(
      builder: (ctx) => IconButton(
        onPressed: () => _showTrashPanel(ctx),
        icon: const Icon(Icons.delete_outline, size: 22),
        splashRadius: 20, color: AppColors.onSurfaceVariant, tooltip: '回收站',
      ),
    );
  }

  void _showTrashPanel(BuildContext buttonContext) {
    final rb = buttonContext.findRenderObject() as RenderBox;
    final offset = rb.localToGlobal(Offset.zero);
    final screenW = MediaQuery.of(context).size.width;

    showGeneralDialog(
      context: context,
      barrierColor: Colors.transparent,
      barrierDismissible: true,
      barrierLabel: 'trash',
      pageBuilder: (dialogCtx, _, _) => Stack(children: [
        Positioned(
          top: offset.dy + rb.size.height + 8,
          right: screenW - offset.dx - rb.size.width,
          child: Material(
            elevation: 8,
            borderRadius: BorderRadius.circular(AppRadius.xl),
            color: Colors.white,
            child: _buildTrashPanelContent(dialogCtx),
          ),
        ),
      ]),
    );
  }

  Widget _buildTrashPanelContent(BuildContext dialogCtx) {
    return Container(
      width: 320,
      constraints: const BoxConstraints(maxHeight: 400),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(color: AppColors.outlineVariant),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surfaceContainerLow.withAlpha(80),
            border: const Border(bottom: BorderSide(color: AppColors.outlineVariant)),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            const Text('回收站', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.primary)),
            Row(children: [
              Text('自动清理: 30天', style: TextStyle(fontSize: 10, color: AppColors.outline.withAlpha(180))),
              const SizedBox(width: 4),
              Column(children: [
                InkWell(onTap: () {}, child: const Icon(Icons.expand_less, size: 12, color: AppColors.outline)),
                InkWell(onTap: () {}, child: const Icon(Icons.expand_more, size: 12, color: AppColors.outline)),
              ]),
            ]),
          ]),
        ),
        Flexible(
          child: widget.trashedBooks.isEmpty
              ? const Padding(padding: EdgeInsets.all(32), child: Text('回收站为空',
                  style: TextStyle(fontSize: 14, color: AppColors.outline), textAlign: TextAlign.center))
              : ListView.separated(
                  shrinkWrap: true,
                  itemCount: widget.trashedBooks.length,
                  separatorBuilder: (_, i) => const Divider(height: 1, color: AppColors.outlineVariant),
                  itemBuilder: (_, index) {
                    final book = widget.trashedBooks[index];
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(book.title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.onSurface)),
                            const SizedBox(height: 2),
                            Text('删除于 ${book.deletedAt != null ? "${DateTime.now().difference(book.deletedAt!).inDays}天前" : "刚刚"}',
                              style: const TextStyle(fontSize: 10, color: AppColors.outline)),
                          ]),
                        ),
                        IconButton(
                          onPressed: () { Navigator.of(dialogCtx).pop(); widget.onRestore(book); },
                          icon: const Icon(Icons.restore_from_trash, size: 18),
                          splashRadius: 16, color: AppColors.secondary, tooltip: '还原',
                        ),
                        IconButton(
                          onPressed: () { Navigator.of(dialogCtx).pop(); widget.onDeleteForever(book); },
                          icon: const Icon(Icons.delete_forever, size: 18),
                          splashRadius: 16, color: AppColors.onSurfaceVariant, tooltip: '彻底删除',
                        ),
                      ]),
                    );
                  },
                ),
        ),
        if (widget.trashedBooks.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: const BoxDecoration(
              color: AppColors.surfaceContainerLowest,
              border: Border(top: BorderSide(color: AppColors.outlineVariant)),
            ),
            child: Center(
              child: TextButton(
                onPressed: () { Navigator.of(dialogCtx).pop(); widget.onClearTrash(); },
                child: const Text('清空回收站', style: TextStyle(fontSize: 12, color: AppColors.outline)),
              ),
            ),
          ),
      ]),
    );
  }

  // ──────────── History ────────────

  Widget _buildHistoryButton() {
    return Builder(
      builder: (ctx) => IconButton(
        onPressed: () => _showHistoryPanel(ctx),
        icon: const Icon(Icons.history, size: 22),
        splashRadius: 20, color: AppColors.onSurfaceVariant, tooltip: '历史',
      ),
    );
  }

  void _showHistoryPanel(BuildContext buttonContext) {
    final rb = buttonContext.findRenderObject() as RenderBox;
    final offset = rb.localToGlobal(Offset.zero);
    final screenW = MediaQuery.of(context).size.width;
    final recent = List<Book>.from(widget.books)
      ..sort((a, b) => b.lastEditedAt.compareTo(a.lastEditedAt));

    showGeneralDialog(
      context: context,
      barrierColor: Colors.transparent,
      barrierDismissible: true,
      barrierLabel: 'history',
      pageBuilder: (dialogCtx, _, _) => Stack(children: [
        Positioned(
          top: offset.dy + rb.size.height + 8,
          right: screenW - offset.dx - rb.size.width,
          child: Material(
            elevation: 8,
            borderRadius: BorderRadius.circular(AppRadius.xl),
            color: Colors.white,
            child: Container(
              width: 300,
              constraints: const BoxConstraints(maxHeight: 400),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(AppRadius.xl),
                border: Border.all(color: AppColors.outlineVariant),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceContainerLow.withAlpha(80),
                    border: const Border(bottom: BorderSide(color: AppColors.outlineVariant)),
                  ),
                  child: const Row(children: [
                    Icon(Icons.history, size: 18, color: AppColors.primary),
                    SizedBox(width: 8),
                    Text('最近打开', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.primary)),
                  ]),
                ),
                Flexible(
                  child: recent.isEmpty
                      ? const Padding(padding: EdgeInsets.all(32), child: Text('暂无历史记录',
                          style: TextStyle(fontSize: 14, color: AppColors.outline), textAlign: TextAlign.center))
                      : ListView.separated(
                          shrinkWrap: true,
                          itemCount: recent.length,
                          separatorBuilder: (_, i) => const Divider(height: 1, color: AppColors.outlineVariant),
                          itemBuilder: (_, index) {
                            final book = recent[index];
                            final days = DateTime.now().difference(book.lastEditedAt).inDays;
                            final timeStr = days == 0
                                ? '今天 ${book.lastEditedAt.hour}:${book.lastEditedAt.minute.toString().padLeft(2, '0')}'
                                : days == 1 ? '昨天' : '$days天前';
                            return InkWell(
                              onTap: () {
                                Navigator.of(dialogCtx).pop();
                                widget.onOpenBook(book);
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                child: Row(children: [
                                  Expanded(
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Text(book.title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.onSurface)),
                                      const SizedBox(height: 2),
                                      Text(timeStr, style: const TextStyle(fontSize: 10, color: AppColors.outline)),
                                    ]),
                                  ),
                                  const Icon(Icons.open_in_new, size: 16, color: AppColors.secondary),
                                ]),
                              ),
                            );
                          },
                        ),
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }

  // ──────────── More Menu ────────────

  Widget _buildMoreButton() {
    return Builder(
      builder: (ctx) => IconButton(
        onPressed: () => _showMoreMenu(ctx),
        icon: const Icon(Icons.more_vert, size: 22),
        splashRadius: 20, color: AppColors.onSurfaceVariant, tooltip: '更多',
      ),
    );
  }

  void _showMoreMenu(BuildContext buttonContext) {
    final rb = buttonContext.findRenderObject() as RenderBox;
    final offset = rb.localToGlobal(Offset.zero);
    final screenW = MediaQuery.of(context).size.width;

    showGeneralDialog(
      context: context,
      barrierColor: Colors.transparent,
      barrierDismissible: true,
      barrierLabel: 'more',
      pageBuilder: (ctx, _, _) => Stack(children: [
        Positioned(
          top: offset.dy + rb.size.height + 8,
          right: screenW - offset.dx - rb.size.width,
          child: Material(
            elevation: 8,
            borderRadius: BorderRadius.circular(AppRadius.xl),
            color: Colors.white,
            child: _buildMoreMenuContent(),
          ),
        ),
      ]),
    );
  }

  Widget _buildMoreMenuContent() {
    final isGroupedView = widget.viewMode == ViewMode.grouped;

    return Container(
      width: 256,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(color: AppColors.outlineVariant),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text('排序', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.6, color: AppColors.outline)),
        ),
        _buildSortOption('名称 A-Z', SortMode.nameAsc, Icons.sort_by_alpha),
        _buildSortOption('最近编辑', SortMode.lastEdited, Icons.access_time),
        _buildSortOption('字数最多', SortMode.wordCount, Icons.data_usage),
        const Divider(color: AppColors.outlineVariant),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text('管理', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.6, color: AppColors.outline)),
        ),
        _buildMenuAction(Icons.checklist, '批量管理', onTap: () {
          widget.onToggleBatchMode();
          Navigator.of(context).pop();
        }),
        const SizedBox(height: 4),
        if (isGroupedView)
          const _DisabledMenuAction(
            icon: Icons.account_tree, label: '管理分组', tooltip: '分组视图下不可使用',
          )
        else
          _buildMenuAction(Icons.account_tree, '管理分组', onTap: () {
            Navigator.of(context).pop();
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('管理分组功能即将推出')),
            );
          }),
        const Divider(color: AppColors.outlineVariant),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text('导入', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.6, color: AppColors.outline)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: InkWell(
            onTap: () { Navigator.of(context).pop(); widget.onImportTap(); },
            borderRadius: BorderRadius.circular(AppRadius.lg),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppRadius.lg),
                border: Border.all(color: AppColors.outlineVariant, width: 2, strokeAlign: BorderSide.strokeAlignInside),
              ),
              child: const Column(children: [
                Icon(Icons.upload_file, color: AppColors.outline, size: 24),
                SizedBox(height: 8),
                Text('支持 txt, epub, pdf, docx',
                  style: TextStyle(fontSize: 10, color: AppColors.outline), textAlign: TextAlign.center),
              ]),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _buildSortOption(String label, SortMode mode, IconData icon) {
    final selected = widget.currentSort == mode;
    return InkWell(
      onTap: () { widget.onSortChanged(mode); Navigator.of(context).pop(); },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(children: [
          Icon(icon, size: 18, color: selected ? AppColors.secondary : AppColors.onSurfaceVariant),
          const SizedBox(width: 12),
          Text(label, style: TextStyle(fontSize: 14, color: selected ? AppColors.onSurface : AppColors.onSurfaceVariant)),
          const Spacer(),
          if (selected) const Icon(Icons.check_circle, size: 18, color: AppColors.secondary),
        ]),
      ),
    );
  }

  Widget _buildMenuAction(IconData icon, String label, {VoidCallback? onTap}) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(children: [
          Icon(icon, size: 18, color: AppColors.onSurface),
          const SizedBox(width: 12),
          Text(label, style: const TextStyle(fontSize: 14, color: AppColors.onSurface)),
        ]),
      ),
    );
  }
}

class _DisabledMenuAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final String tooltip;
  const _DisabledMenuAction({required this.icon, required this.label, required this.tooltip});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(children: [
          Icon(icon, size: 18, color: AppColors.outline),
          const SizedBox(width: 12),
          Text(label, style: const TextStyle(fontSize: 14, color: AppColors.outline)),
        ]),
      ),
    );
  }
}
