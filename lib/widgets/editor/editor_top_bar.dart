// 编辑器顶栏：搜索（三级范围 + 命中片段高亮）、查找替换、回收站/历史入口。
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/text_search.dart';
import '../../models/editor_models.dart';
import '../../theme/app_theme.dart';
import '../search_overlay.dart';

class EditorTopBar extends StatefulWidget {
  final TextEditingController searchCtrl;
  final TextEditingController replaceCtrl;
  final List<SearchHit> searchHits;
  final int searchTruncated;
  final SearchScope searchScope;

  /// 当前章标题（替换条提示用；没有选中章时为 null）
  final String? currentChapterTitle;

  /// 卷 / 章 范围下拉
  final List<Volume> volumes;
  final String? scopeVolumeId;
  final String? scopeChapterId;
  final String? chapterFilterVolumeId;
  final String currentVolumeTitle;

  final ValueChanged<String> onSearch;
  final ValueChanged<SearchScope> onScopeChanged;
  final ValueChanged<String?> onScopeVolumeChanged;
  final ValueChanged<String?> onScopeChapterChanged;
  final ValueChanged<String> onChapterFilterVolumeChanged;

  final ValueChanged<SearchHit> onJumpToHit;
  final Set<String> checkedKeys;
  final ValueChanged<SearchHit> onToggleChecked;
  final VoidCallback onReplaceChecked;
  final VoidCallback onReplaceAllInChapter;
  final VoidCallback? onToggleCollapse;
  final VoidCallback? onOpenTrash;
  final VoidCallback? onOpenHistory;

  const EditorTopBar({
    super.key,
    required this.searchCtrl,
    required this.replaceCtrl,
    required this.searchHits,
    required this.searchTruncated,
    required this.searchScope,
    required this.volumes,
    required this.currentVolumeTitle,
    required this.onSearch,
    required this.onScopeChanged,
    required this.onScopeVolumeChanged,
    required this.onScopeChapterChanged,
    required this.onChapterFilterVolumeChanged,
    required this.onJumpToHit,
    required this.checkedKeys,
    required this.onToggleChecked,
    required this.onReplaceChecked,
    required this.onReplaceAllInChapter,
    this.scopeVolumeId,
    this.scopeChapterId,
    this.chapterFilterVolumeId,
    this.currentChapterTitle,
    this.onToggleCollapse,
    this.onOpenTrash,
    this.onOpenHistory,
  });

  @override
  EditorTopBarState createState() => EditorTopBarState();
}
class EditorTopBarState extends State<EditorTopBar> {
  final FocusNode _focus = FocusNode();
  bool _panelOpen = false;
  bool _findReplaceMode = false;

  /// 鼠标是否在搜索框上（提示只在悬停时显示）
  bool _hoverSearch = false;

  /// 搜索框和面板共用的点击组（避免点面板被当成点外面）
  final Object _searchGroup = Object();

  /// 「当前卷 / 当前章」下拉菜单的浮层（自己插到最上层，避免被搜索面板盖住）
  OverlayEntry? _scopeMenuEntry;
  final GlobalKey _scopeVolumeKey = GlobalKey();
  final GlobalKey _scopeChapterKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (_focus.hasFocus && mounted) setState(() => _panelOpen = true);
    });
  }

  @override
  void dispose() {
    _closeScopeMenu();
    _focus.dispose();
    super.dispose();
  }

  /// Ctrl+F：直接聚焦搜索框并展开面板。
  void focusSearch() {
    _focus.requestFocus();
    setState(() => _panelOpen = true);
  }

  void _close() {
    _closeScopeMenu();
    _focus.unfocus();
    setState(() => _panelOpen = false);
  }

  @override
  Widget build(BuildContext context) {
    return TapRegion(
      groupId: _searchGroup,
      onTapOutside: (_) {
        // 下拉菜单开着时先不关面板（点菜单项/点外面关菜单）
        if (_scopeMenuEntry != null) return;
        _close();
      },
      child: Container(
        decoration: BoxDecoration(color: AppColors.background.withAlpha(204),
          border: const Border(bottom: BorderSide(color: AppColors.outlineVariant, width: 0.5))),
        child: Stack(clipBehavior: Clip.none, children: [
          SafeArea(bottom: false, child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(children: [
              // 顶栏收起按钮：回到搜索框前面，就是一个向上的箭头（作者要求回退）
              if (widget.onToggleCollapse != null)
                Padding(padding: const EdgeInsets.only(right: 12),
                  child: InkWell(onTap: widget.onToggleCollapse, borderRadius: BorderRadius.circular(4),
                    child: const Padding(padding: EdgeInsets.all(4),
                        child: Icon(Icons.expand_less, size: 18, color: AppColors.onSurfaceVariant)))),
              Expanded(child: _buildSearch()),
              const SizedBox(width: AppSpacing.stackMd),
              _iconBtn(Icons.delete_outline, '回收站', widget.onOpenTrash),
              const SizedBox(width: 4),
              _iconBtn(Icons.history, '历史', widget.onOpenHistory),
              const SizedBox(width: 4),
              _iconBtn(Icons.more_vert, '更多', null),
            ]),
          )),
        ]),
      ),
    );
  }

  Widget _buildSearch() {
    final hits = widget.searchHits;
    return Shortcuts(
        shortcuts: const {SingleActivator(LogicalKeyboardKey.escape): DismissIntent()},
        child: Actions(actions: {DismissIntent: CallbackAction<DismissIntent>(onInvoke: (_) => _close())},
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(height: 38, child: SearchOverlay(
              tapGroupId: _searchGroup,
              visible: _panelOpen,
              panel: _panelOpen ? _buildPanel(hits) : null,
              anchor: MouseRegion(
                onEnter: (_) => setState(() => _hoverSearch = true),
                onExit: (_) => setState(() => _hoverSearch = false),
                child: Container(
              constraints: const BoxConstraints(maxWidth: 672),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.pill),
                border: Border.all(color: _focus.hasFocus ? AppColors.primary : AppColors.outline, width: 1.5),
                boxShadow: [BoxShadow(color: Colors.black.withAlpha(8), blurRadius: 4, offset: const Offset(0, 1))]),
              child: Row(children: [
                const Padding(padding: EdgeInsets.only(left: 16, right: 8),
                  child: Icon(Icons.search, size: 20, color: AppColors.outline)),
                Expanded(child: TextField(
                  controller: widget.searchCtrl, focusNode: _focus,
                  onTap: () => setState(() => _panelOpen = true),
                  onChanged: widget.onSearch,
                  style: const TextStyle(fontSize: 15, color: AppColors.onSurface),
                  decoration: InputDecoration(
                    // 提示只在鼠标移到搜索框上时显示（作者要求）
                    hintText: _hoverSearch ? '查找并替换' : null,
                    hintStyle: const TextStyle(fontSize: 15, color: AppColors.outline),
                    border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none,
                    filled: false, isDense: true, contentPadding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                )),
              ]),
            )),
            ),
            ),
          ]),
        ),
    );
  }

  Widget _buildPanel(List<SearchHit> hits) {
    final hasQuery = widget.searchCtrl.text.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Container(
        key: const ValueKey('editor-search-panel'),
        constraints: const BoxConstraints(maxWidth: 672, maxHeight: 520),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.xl),
          border: Border.all(color: AppColors.outlineVariant),
          boxShadow: [BoxShadow(color: Colors.black.withAlpha(12), blurRadius: 40, offset: const Offset(0, 10))]),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // 搜索范围 + 最右侧的 查找/替换 切换
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            // 用 Wrap 而不是「Expanded + 固定宽切换器」：
            // 窗口窄时 查找/替换 自动换到下一行，不会把范围按钮挤到只剩几十像素
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text('范围', style: TextStyle(fontSize: 12, color: AppColors.outline)),
                    _scopeChip('整部作品', SearchScope.work),
                    _scopeDropdownChip(
                      label: _volumeChipLabel,
                      scope: SearchScope.volume,
                      chipKey: _scopeVolumeKey,
                    ),
                    _scopeDropdownChip(
                      label: _chapterChipLabel,
                      scope: SearchScope.chapter,
                      chipKey: _scopeChapterKey,
                    ),
                    if (hasQuery)
                      Text(
                        widget.searchTruncated > 0
                            ? '${hits.length} 条（另有 ${widget.searchTruncated} 条未显示）'
                            : '${hits.length} 条',
                        style: const TextStyle(fontSize: 12, color: AppColors.outline),
                      ),
                  ],
                ),
                _modeSwitcher(),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.outlineVariant),
          Flexible(
            child: !hasQuery
                ? const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('输入关键词，会列出命中的段落并高亮',
                        style: TextStyle(fontSize: 13, color: AppColors.outline)),
                  )
                : hits.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('没有找到', style: TextStyle(fontSize: 13, color: AppColors.outline)),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        itemCount: hits.length,
                        separatorBuilder: (_, _) => const Divider(height: 1, color: AppColors.outlineVariant),
                        itemBuilder: (_, i) => _hitRow(hits[i]),
                      ),
          ),
          if (_findReplaceMode) _buildReplaceBar(),
        ]),
      ),
    );
  }

  Widget _hitRow(SearchHit hit) {
    return InkWell(
      onTap: () { _close(); widget.onJumpToHit(hit); },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.article_outlined, size: 14, color: AppColors.primary),
            const SizedBox(width: 6),
            Expanded(child: Text(hit.isTitleMatch ? '标题命中' : hit.chapterTitle,
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.primary))),
            const SizedBox(width: 8),
            Flexible(child: Text(hit.volumeTitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: AppColors.outline))),
            if (_findReplaceMode) ...[
              const SizedBox(width: 8),
              // 勾选后才能替换，避免误操作
              SizedBox(
                width: 22, height: 22,
                child: Checkbox(
                  value: widget.checkedKeys.contains(hitKey(hit)),
                  onChanged: (_) => widget.onToggleChecked(hit),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
          ]),
          const SizedBox(height: 4),
          _highlighted(hit.snippet, hit.snippetMatchStart, widget.searchCtrl.text.length),
        ]),
      ),
    );
  }

  /// 片段里把关键词标出来。
  Widget _highlighted(String text, int start, int length) {
    const base = TextStyle(fontSize: 13, height: 1.5, color: AppColors.onSurfaceVariant);
    if (start < 0 || length <= 0 || start + length > text.length) {
      return Text(text, style: base, maxLines: 2, overflow: TextOverflow.ellipsis);
    }
    return Text.rich(
      TextSpan(children: [
        if (start > 0) TextSpan(text: text.substring(0, start)),
        TextSpan(
          text: text.substring(start, start + length),
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            color: AppColors.primary,
            backgroundColor: Color(0x332F6FED),
          ),
        ),
        if (start + length < text.length) TextSpan(text: text.substring(start + length)),
      ]),
      style: base,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }

  Widget _buildReplaceBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.outlineVariant)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const SizedBox(width: 44, child: Text('替换为', style: TextStyle(fontSize: 12, color: AppColors.outline))),
          Expanded(child: TextField(
            controller: widget.replaceCtrl,
            style: const TextStyle(fontSize: 14),
            decoration: const InputDecoration(
              hintText: '替换成的文字',
              hintStyle: TextStyle(fontSize: 14, color: AppColors.outline),
              isDense: true, filled: false,
              contentPadding: EdgeInsets.symmetric(vertical: 6),
              border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none,
            ),
          )),
        ]),
        const SizedBox(height: 8),
        // 用 Wrap：窗口窄的时候自动换行，不会撑出溢出条
        Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          _actionChip(
            '替换选中（${widget.checkedKeys.length}）',
            true,
            widget.checkedKeys.isEmpty ? null : widget.onReplaceChecked,
          ),
          _actionChip('当前章全部替换', true, widget.onReplaceAllInChapter),
        ]),
      ]),
    );
  }

  /// 卷范围当前选中的卷（没选就显示「当前卷」）。
  String get _volumeChipLabel {
    if (widget.searchScope == SearchScope.volume && widget.scopeVolumeId != null) {
      for (final v in widget.volumes) {
        if (v.id == widget.scopeVolumeId) return v.title;
      }
    }
    return '当前卷';
  }

  /// 章范围当前选中的章（没选就显示「当前章」）。
  String get _chapterChipLabel {
    if (widget.searchScope == SearchScope.chapter && widget.scopeChapterId != null) {
      for (final v in widget.volumes) {
        for (final c in v.chapters) {
          if (c.id == widget.scopeChapterId) return c.title;
        }
      }
    }
    return '当前章';
  }

  /// 「当前卷 / 当前章」范围按钮：
  /// 点文字只切换范围；点右侧小箭头才弹出下拉菜单选具体卷/章。
  Widget _scopeDropdownChip({
    required String label,
    required SearchScope scope,
    required GlobalKey chipKey,
  }) {
    final active = widget.searchScope == scope;
    final arrowKey = scope == SearchScope.volume
        ? const ValueKey('scope-volume-dropdown')
        : const ValueKey('scope-chapter-dropdown');
    return Container(
      key: chipKey,
      decoration: BoxDecoration(
        color: active ? AppColors.primary : AppColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            // 点文字只切换范围，不弹菜单
            if (widget.searchScope != scope) widget.onScopeChanged(scope);
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 2, 4),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 140),
              child: Text(label,
                  key: ValueKey('scope-${scope.name}-label'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: active ? Colors.white : AppColors.onSurfaceVariant,
                  )),
            ),
          ),
        ),
        GestureDetector(
          key: arrowKey,
          behavior: HitTestBehavior.opaque,
          onTap: () {
            // 只有点下拉箭头才弹菜单；未激活时顺便切换范围
            if (widget.searchScope != scope) widget.onScopeChanged(scope);
            _openScopeMenu(scope);
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(2, 4, 6, 4),
            child: Icon(Icons.arrow_drop_down, size: 16,
                color: active ? Colors.white : AppColors.outline),
          ),
        ),
      ]),
    );
  }

  void _closeScopeMenu() {
    final entry = _scopeMenuEntry;
    _scopeMenuEntry = null;
    entry?.remove();
  }

  /// 在按钮下方弹出卷/章菜单。
  /// 菜单是独立的 OverlayEntry，直接插在最上层（比搜索面板更靠上）；
  /// 同时铺一层透明拦截，点外面只关菜单，不会叠出多个菜单。
  void _openScopeMenu(SearchScope scope) {
    if (_scopeMenuEntry != null) return;
    final chipContext =
        (scope == SearchScope.volume ? _scopeVolumeKey : _scopeChapterKey).currentContext;
    final box = chipContext?.findRenderObject();
    final overlay = Overlay.of(context, rootOverlay: true);
    final overlayBox = overlay.context.findRenderObject();
    if (box is! RenderBox || overlayBox is! RenderBox) return;

    final topLeft = box.localToGlobal(Offset.zero, ancestor: overlayBox);
    final chipRect = Rect.fromLTWH(topLeft.dx, topLeft.dy, box.size.width, box.size.height);
    final overlaySize = overlayBox.size;
    final isVolume = scope == SearchScope.volume;

    Widget header(String label) => Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
      child: Text(label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11, color: AppColors.outline)),
    );

    Widget item(String label, bool selected, VoidCallback onTap) {
      return InkWell(
        onTap: onTap,
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          color: selected ? AppColors.secondaryContainer.withAlpha(50) : null,
          child: Row(children: [
            SizedBox(
              width: 18,
              child: selected
                  ? const Icon(Icons.check, size: 16, color: AppColors.primary)
                  : null,
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? AppColors.primary : AppColors.onSurfaceVariant,
                  )),
            ),
          ]),
        ),
      );
    }

    final rows = <Widget>[];
    if (isVolume) {
      rows.add(item('当前卷', widget.scopeVolumeId == null, () {
        _closeScopeMenu();
        widget.onScopeVolumeChanged(null);
      }));
      for (final v in widget.volumes) {
        rows.add(item(v.title, widget.scopeVolumeId == v.id, () {
          _closeScopeMenu();
          widget.onScopeVolumeChanged(v.id);
        }));
      }
    } else {
      rows.add(item('当前章', widget.scopeChapterId == null, () {
        _closeScopeMenu();
        widget.onScopeChapterChanged(null);
      }));
      for (final v in widget.volumes) {
        rows.add(header(v.title));
        for (final c in v.chapters) {
          rows.add(item(c.title, widget.scopeChapterId == c.id, () {
            _closeScopeMenu();
            widget.onScopeChapterChanged(c.id);
          }));
        }
      }
    }

    const menuWidth = 220.0;
    final double maxLeft = overlaySize.width - menuWidth - 8;
    final double left = maxLeft <= 8 ? 8.0 : topLeft.dx.clamp(8.0, maxLeft).toDouble();
    final spaceBelow = overlaySize.height - chipRect.bottom;
    final showAbove = spaceBelow < 320 && chipRect.top > spaceBelow;
    final maxHeight = (showAbove ? chipRect.top - 10 : spaceBelow - 6)
        .clamp(120.0, 320.0);

    final menu = Material(
      key: const ValueKey('scope-dropdown-menu'),
      color: Colors.white,
      elevation: 8,
      shadowColor: Colors.black26,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: rows),
        ),
      ),
    );

    final entry = OverlayEntry(builder: (_) {
      return Stack(children: [
        // 透明拦截：点菜单外只关菜单，也不会叠出多个菜单
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _closeScopeMenu,
            child: const SizedBox.expand(),
          ),
        ),
        if (showAbove)
          Positioned(
            left: left,
            bottom: overlaySize.height - chipRect.top + 2,
            width: menuWidth,
            child: menu,
          )
        else
          Positioned(
            left: left,
            top: chipRect.bottom + 2,
            width: menuWidth,
            child: menu,
          ),
      ]);
    });
    _scopeMenuEntry = entry;
    overlay.insert(entry);
  }

  Widget _scopeChip(String label, SearchScope scope) {
    final active = widget.searchScope == scope;
    // 只有选中目标列表才展开
    return GestureDetector(
      onTap: () => widget.onScopeChanged(scope),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: active ? AppColors.primary : AppColors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(label,
            style: TextStyle(fontSize: 12,
                color: active ? Colors.white : AppColors.onSurfaceVariant)),
      ),
    );
  }

  Widget _actionChip(String label, bool primary, VoidCallback? onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: onTap == null
              ? AppColors.surfaceContainerLow
              : (primary ? AppColors.primary : AppColors.surfaceContainerLow),
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
        child: Text(label,
            style: TextStyle(fontSize: 12,
                color: onTap == null
                    ? AppColors.outline
                    : (primary ? Colors.white : AppColors.onSurfaceVariant))),
      ),
    );
  }

  Widget _iconBtn(IconData icon, String tooltip, VoidCallback? onTap) =>
      IconButton(onPressed: onTap, icon: Icon(icon, size: 22), splashRadius: 20,
          color: AppColors.onSurfaceVariant, tooltip: tooltip);

  /// 面板里「查找 / 替换」切换（放在范围那一栏的最右侧）。
  Widget _modeSwitcher() {
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        _modePill('查找', !_findReplaceMode, () => setState(() => _findReplaceMode = false)),
        _modePill('替换', _findReplaceMode, () => setState(() => _findReplaceMode = true)),
      ]),
    );
  }

  Widget _modePill(String label, bool active, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: active ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          boxShadow: active
              ? [BoxShadow(color: Colors.black.withAlpha(10), blurRadius: 4, offset: const Offset(0, 1))]
              : null,
        ),
        child: Text(label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              color: active ? AppColors.onSurface : AppColors.onSurfaceVariant,
            )),
      ),
    );
  }
}
