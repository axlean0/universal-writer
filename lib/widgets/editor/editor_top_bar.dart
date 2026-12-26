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

  /// 卷/章选择列表是否展开
  bool _scopeListOpen = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (_focus.hasFocus && mounted) setState(() => _panelOpen = true);
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  /// Ctrl+F：直接聚焦搜索框并展开面板。
  void focusSearch() {
    _focus.requestFocus();
    setState(() => _panelOpen = true);
  }

  void _close() {
    _focus.unfocus();
    setState(() => _panelOpen = false);
  }

  /// 窗口够宽才显示文字标签
  bool _wide = true;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      _wide = constraints.maxWidth > 720;
      return TapRegion(
      groupId: _searchGroup,
      onTapOutside: (_) => _close(),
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
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: AppColors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              // 窄窗口只显示图标，宽窗口带文字
              _modeChip(_wide ? '查找' : '', !_findReplaceMode,
                  icon: Icons.search),
              _modeChip(_wide ? '替换' : '', _findReplaceMode,
                  icon: Icons.find_replace),
            ]),
          ),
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
    });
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
                    hintText: _hoverSearch ? '查找并定位（Ctrl+F）' : null,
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
        constraints: const BoxConstraints(maxWidth: 672, maxHeight: 520),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.xl),
          border: Border.all(color: AppColors.outlineVariant),
          boxShadow: [BoxShadow(color: Colors.black.withAlpha(12), blurRadius: 40, offset: const Offset(0, 10))]),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // 搜索范围
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('范围', style: TextStyle(fontSize: 12, color: AppColors.outline)),
                _scopeChip('整部作品', SearchScope.work),
                _scopeChip('当前卷', SearchScope.volume),
                _scopeChip('当前章', SearchScope.chapter),
                if (widget.searchScope != SearchScope.work) _scopeTargetChip(),
                if (hasQuery)
                  Text(
                    widget.searchTruncated > 0
                        ? '${hits.length} 条（另有 ${widget.searchTruncated} 条未显示）'
                        : '${hits.length} 条',
                    style: const TextStyle(fontSize: 12, color: AppColors.outline),
                  ),
              ],
            ),
          ),
          if (widget.searchScope != SearchScope.work && _scopeListOpen)
            _buildScopePicker(),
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
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 240),
            child: Text(
              widget.currentChapterTitle == null
                  ? '先在左侧选中一章'
                  : '只作用于「${widget.currentChapterTitle}」',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: AppColors.outline),
            ),
          ),
        ]),
      ]),
    );
  }

  /// 卷范围选卷；章范围选「哪一卷的哪一章」，默认都是当前。
  /// 当前选中的范围目标显示文字。
  String get _scopeTargetLabel {
    if (widget.searchScope == SearchScope.volume) {
      final id = widget.scopeVolumeId;
      if (id == null) return '当前卷';
      for (final v in widget.volumes) {
        if (v.id == id) return v.title;
      }
      return '当前卷';
    }
    final id = widget.scopeChapterId;
    if (id == null) return '当前章';
    for (final v in widget.volumes) {
      for (final c in v.chapters) {
        if (c.id == id) return c.title;
      }
    }
    return '当前章';
  }

  /// 范围目标按钮：点开在面板里展开列表。
  Widget _scopeTargetChip() {
    return GestureDetector(
      onTap: () => setState(() => _scopeListOpen = !_scopeListOpen),
      child: Container(
        height: 24,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: AppColors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 140),
            child: Text(_scopeTargetLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
          ),
          const Icon(Icons.arrow_drop_down, size: 16, color: AppColors.outline),
        ]),
      ),
    );
  }

  /// 卷 / 章 列表：内嵌在面板里，不用下拉菜单（避免被浮层盖住）。
  Widget _buildScopePicker() {
    final isVolume = widget.searchScope == SearchScope.volume;
    final rows = <Widget>[];

    Widget item(String label, bool selected, VoidCallback onTap,
        {bool header = false, bool indent = false}) {
      return InkWell(
        onTap: header
            ? null
            : () {
                setState(() => _scopeListOpen = false);
                onTap();
              },
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(indent ? 26 : 14, header ? 8 : 7, 14, 7),
          color: selected ? AppColors.secondaryContainer.withAlpha(50) : null,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: header ? 11 : 13,
              height: 1.3,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: header
                  ? AppColors.outline
                  : (selected ? AppColors.primary : AppColors.onSurfaceVariant),
            ),
          ),
        ),
      );
    }

    if (isVolume) {
      rows.add(item('当前卷', widget.scopeVolumeId == null,
          () => widget.onScopeVolumeChanged(null)));
      for (final v in widget.volumes) {
        rows.add(item(v.title, widget.scopeVolumeId == v.id,
            () => widget.onScopeVolumeChanged(v.id)));
      }
    } else {
      rows.add(item('当前章', widget.scopeChapterId == null,
          () => widget.onScopeChapterChanged(null)));
      for (final v in widget.volumes) {
        rows.add(item(v.title, false, () {}, header: true));
        for (final c in v.chapters) {
          rows.add(item(c.title, widget.scopeChapterId == c.id,
              () => widget.onScopeChapterChanged(c.id), indent: true));
        }
      }
    }

    return Container(
      constraints: const BoxConstraints(maxHeight: 168),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.outlineVariant)),
      ),
      child: ListView(padding: EdgeInsets.zero, children: rows),
    );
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

  Widget _modeChip(String label, bool active, {IconData? icon}) => GestureDetector(
    onTap: () => setState(() => _findReplaceMode = !(label == '查找')),
    child: Container(
      padding: EdgeInsets.symmetric(horizontal: label.isEmpty ? 10 : 16, vertical: 6),
      decoration: BoxDecoration(
        color: active ? Colors.white : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        boxShadow: active
            ? [BoxShadow(color: Colors.black.withAlpha(10), blurRadius: 4, offset: const Offset(0, 1))]
            : null,
      ),
      child: icon != null && label.isEmpty
          ? Icon(icon, size: 16,
              color: active ? AppColors.onSurface : AppColors.onSurfaceVariant)
          : Text(label,
              style: TextStyle(fontSize: 13,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                  color: active ? AppColors.onSurface : AppColors.onSurfaceVariant)),
    ),
  );
}
