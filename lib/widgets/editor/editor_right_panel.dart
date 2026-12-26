// 自研的 Card 模型与 Flutter 的 Card 组件同名，这里隐掉组件那个（本文件不用它）
import 'package:flutter/material.dart' hide Card;
import '../../models/card_filter.dart';
import '../../models/card_model.dart';
import '../../models/editor_models.dart';
import '../../theme/app_theme.dart';

class EditorRightPanel extends StatefulWidget {
  final VoidCallback? onToggleCollapse;
  final VoidCallback? onToggleReadOnly;
  final VoidCallback? onToggleFullscreen;

  /// 当前是否处于全屏（决定图标是「全屏」还是「退出全屏」）
  final bool isFullscreen;
  final VoidCallback? onToggleFocus;
  final VoidCallback? onSave;
  final VoidCallback? onUndo;
  final VoidCallback? onRedo;
  final VoidCallback? onSelectBookOutline;
  final ValueChanged<int>? onTabChanged;
  final bool isReadOnly;
  final bool quickViewExpanded;
  final VoidCallback? onToggleQuickView;
  final int wordCount;
  final int elapsedSeconds;
  final bool canUndo;
  final bool canRedo;
  final EditorMode editorMode;
  /// 当前标签序号 0=大纲 1=卡片 2=图谱。由编辑器状态统一持有，这里只读。
  final int tabIndex;
  final String outlineContent;
  final List<String> outlineFilterLabels;

  /// 卡片标签页展示的卡片（正文模式下已按当前章过滤好）。
  final List<Card> cards;

  /// 全量卡片库，用于剧作模式的分类统计。
  final List<Card> allCards;

  final CardFilter cardFilter;
  final ValueChanged<CardFilter>? onCardFilterChanged;

  /// 新建卡片。
  final VoidCallback? onCreateCard;

  /// 剧作-卡片的「管理」按钮：进入/退出卡片批量管理模式。
  final bool isManagingCards;
  final VoidCallback? onToggleCardManage;

  const EditorRightPanel({
    super.key,
    this.onToggleCollapse, this.onToggleReadOnly, this.onToggleFullscreen,
    this.onToggleFocus, this.onSave, this.onUndo, this.onRedo,
    this.isFullscreen = false,
    this.onSelectBookOutline, this.onTabChanged,
    this.isReadOnly = false, this.quickViewExpanded = false, this.onToggleQuickView,
    this.wordCount = 0, this.elapsedSeconds = 0,
    this.canUndo = false, this.canRedo = false,
    this.editorMode = EditorMode.body,
    this.tabIndex = 0,
    this.outlineContent = '',
    this.outlineFilterLabels = const [],
    this.cards = const [],
    this.allCards = const [],
    this.cardFilter = CardFilter.all,
    this.onCardFilterChanged,
    this.onCreateCard,
    this.isManagingCards = false,
    this.onToggleCardManage,
  });

  @override
  State<EditorRightPanel> createState() => _EditorRightPanelState();
}

class _EditorRightPanelState extends State<EditorRightPanel> {
  int? _filterIndex;
  final GlobalKey _filterBtnKey = GlobalKey();
  final GlobalKey _cardFilterBtnKey = GlobalKey();
  static const _tabs = ['大纲', '卡片', '图谱'];

  /// 剧作-卡片「快速查看」里分类的显示顺序（按《剧作-卡片结构书》第九节）。
  static const _statTypeOrder = [
    CardType.character,
    CardType.worldSetting,
    CardType.location,
    CardType.faction,
    CardType.event,
    CardType.item,
    CardType.custom,
  ];

  void _showFilterMenu() {
    if (widget.outlineFilterLabels.isEmpty) return;
    final box = _filterBtnKey.currentContext!.findRenderObject() as RenderBox;
    final off = box.localToGlobal(Offset.zero);
    showMenu<int>(
      context: context,
      position: RelativeRect.fromLTRB(
          off.dx - 80, off.dy + box.size.height + 4,
          off.dx + box.size.width, off.dy + box.size.height + 4),
      elevation: 8, color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg),
        side: const BorderSide(color: AppColors.outlineVariant)),
      items: [
        PopupMenuItem(value: 0, height: 36,
          child: Row(children: [
            Icon(_filterIndex == 0 ? Icons.radio_button_checked : Icons.radio_button_unchecked, size: 18, color: AppColors.primary),
            const SizedBox(width: 10),
            const Text('总纲', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          ])),
        ...widget.outlineFilterLabels.asMap().entries.where((e) => e.key > 0).map((e) {
          final isChapter = e.value.contains('章纲');
          return PopupMenuItem(value: e.key, height: 36,
            child: Row(children: [
              Icon(_filterIndex == e.key ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                  size: 18, color: _filterIndex == e.key ? AppColors.primary : AppColors.outline),
              const SizedBox(width: 10),
              if (isChapter) Padding(padding: const EdgeInsets.only(left: 20),
                  child: Text(e.value, style: TextStyle(fontSize: 13, color: _filterIndex == e.key ? AppColors.primary : AppColors.outline))),
              if (!isChapter) Text(e.value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600,
                  color: _filterIndex == e.key ? AppColors.primary : AppColors.outline)),
            ]));
        }),
      ],
    ).then((v) { if (v != null && mounted) setState(() => _filterIndex = v < 0 ? null : v); });
  }

  Widget _sectionHeader(String title, {Widget? trailing}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700,
            letterSpacing: 0.6, color: AppColors.outline)),
        ?trailing,
      ]),
    );
  }

  Widget _headerIcon(IconData icon, {required bool active, Key? key, VoidCallback? onTap}) {
    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Padding(padding: const EdgeInsets.all(2),
          child: Icon(icon, size: 18,
              color: active ? AppColors.secondary : AppColors.outline)),
    );
  }

  Widget _outlinePreview() {
    return AnimatedSize(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Stack(children: [
          Container(
            width: double.infinity, height: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: AppColors.outlineVariant, width: 0.3),
            ),
            child: SingleChildScrollView(
              child: Text(widget.outlineContent,
                style: const TextStyle(fontSize: 13,
                    height: 1.6, color: AppColors.onSurfaceVariant)),
            ),
          ),
          Positioned(right: 4, bottom: 4,
            child: InkWell(
              onTap: widget.onToggleQuickView,
              borderRadius: BorderRadius.circular(4),
              child: Padding(padding: const EdgeInsets.all(4),
                child: Icon(widget.quickViewExpanded ? Icons.close_fullscreen : Icons.open_in_full,
                    size: 16, color: AppColors.outline)),
            ),
          ),
        ]),
      ),
    );
  }

  /// 正文-卡片的「筛选」菜单：全部 / 收藏 / 各卡片类型。
  void _showCardFilterMenu() {
    final box = _cardFilterBtnKey.currentContext!.findRenderObject() as RenderBox;
    final off = box.localToGlobal(Offset.zero);
    final options = <CardFilter>[
      CardFilter.all,
      CardFilter.starred,
      for (final t in _statTypeOrder) CardFilter.ofType(t),
    ];

    showMenu<CardFilter>(
      context: context,
      position: RelativeRect.fromLTRB(
          off.dx - 120, off.dy + box.size.height + 4,
          off.dx + box.size.width, off.dy + box.size.height + 4),
      elevation: 8, color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg),
        side: const BorderSide(color: AppColors.outlineVariant)),
      items: options.map((f) {
        final selected = f == widget.cardFilter;
        final count = widget.allCards.where(f.matches).length;
        return PopupMenuItem<CardFilter>(
          value: f,
          height: 36,
          child: Row(children: [
            Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                size: 18, color: selected ? AppColors.primary : AppColors.outline),
            const SizedBox(width: 10),
            Expanded(child: Text(f.label, style: TextStyle(fontSize: 13,
                color: selected ? AppColors.primary : AppColors.onSurfaceVariant))),
            Text('$count', style: const TextStyle(fontSize: 12, color: AppColors.outline)),
          ]),
        );
      }).toList(),
    ).then((v) {
      if (v != null && mounted) widget.onCardFilterChanged?.call(v);
    });
  }

  /// 正文-卡片的卡片表格：一行一张卡，左边名称、右边类型。
  Widget _cardTable() {
    final cards = widget.cards;
    if (cards.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Center(
          child: Text(widget.cardFilter.isAll ? '当前章节还没有关联卡片' : '没有符合条件的卡片',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: AppColors.outline)),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: AppColors.outlineVariant, width: 0.3),
        ),
        child: Column(children: [
          // 表头
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: AppColors.outlineVariant, width: 0.3)),
            ),
            child: const Row(children: [
              Expanded(child: Text('名称', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.outline))),
              Text('类型', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.outline)),
            ]),
          ),
          Expanded(child: ListView.separated(
            padding: EdgeInsets.zero,
            itemCount: cards.length,
            separatorBuilder: (_, i) => const Divider(height: 1, color: AppColors.outlineVariant),
            itemBuilder: (_, i) {
              final card = cards[i];
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Row(children: [
                  Expanded(child: Text(card.title,
                      maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, color: AppColors.onSurface))),
                  const SizedBox(width: 6),
                  Text(card.kind.label,
                      style: const TextStyle(fontSize: 11, color: AppColors.outline)),
                ]),
              );
            },
          )),
        ]),
      ),
    );
  }

  /// 剧作-卡片的「快速查看」：当前作品卡片分类统计，点击筛选中间卡片区。
  Widget _cardStats() {
    final rows = <_CardStat>[
      _CardStat('收藏', CardFilter.starred),
      for (final t in _statTypeOrder) _CardStat(t.label, CardFilter.ofType(t)),
    ];

    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: rows.map((row) {
        final count = widget.allCards.where(row.filter.matches).length;
        final selected = row.filter == widget.cardFilter;
        return InkWell(
          onTap: () => widget.onCardFilterChanged?.call(selected ? CardFilter.all : row.filter),
          borderRadius: BorderRadius.circular(AppRadius.normal),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
            child: Row(children: [
              Expanded(child: Text(row.label, style: TextStyle(fontSize: 13,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                  color: selected ? AppColors.primary : AppColors.onSurfaceVariant))),
              Text('$count', style: TextStyle(fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: selected ? AppColors.primary : AppColors.outline)),
            ]),
          ),
        );
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: AppSpacing.sidebarWidth,
      decoration: const BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        border: Border(left: BorderSide(color: AppColors.outlineVariant, width: 0.3)),
      ),
      child: Column(children: [
        if (widget.onToggleCollapse != null)
          InkWell(
            onTap: widget.onToggleCollapse,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.outlineVariant, width: 0.3))),
              child: const Center(child: Icon(Icons.chevron_right, size: 16, color: AppColors.onSurfaceVariant)),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: AppColors.surfaceContainerLow, borderRadius: BorderRadius.circular(999)),
            child: Row(children: List.generate(3, (i) {
              final sel = i == widget.tabIndex;
              return Expanded(child: GestureDetector(
                onTap: () { widget.onTabChanged?.call(i); },
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  decoration: BoxDecoration(
                    color: sel ? Colors.white : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: sel ? [BoxShadow(color: Colors.black.withAlpha(8), blurRadius: 2)] : null,
                  ),
                  child: Text(_tabs[i], textAlign: TextAlign.center, style: TextStyle(fontSize: 12,
                      fontWeight: FontWeight.w700, color: sel ? AppColors.primary : AppColors.onSurfaceVariant)),
                ),
              ));
            })),
          ),
        ),
        // Mode-specific top button
        if (widget.editorMode == EditorMode.drama && widget.tabIndex == 0)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SizedBox(width: double.infinity, child: FilledButton.icon(
              onPressed: widget.onSelectBookOutline,
              icon: const Icon(Icons.account_tree, size: 20),
              label: const Text('总纲', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
              style: _primaryBtnStyle(),
            )),
          ),
        if (widget.tabIndex == 1)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SizedBox(width: double.infinity, child: FilledButton.icon(
              onPressed: widget.onCreateCard,
              icon: const Icon(Icons.add, size: 20),
              label: const Text('新建卡片', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
              style: _primaryBtnStyle(),
            )),
          ),
        // Tab content
        if (widget.tabIndex == 0) ...[
          _sectionHeader('快速查看',
              trailing: _headerIcon(Icons.filter_list,
                  key: _filterBtnKey,
                  active: _filterIndex != null,
                  onTap: _showFilterMenu)),
          const SizedBox(height: 8),
          Expanded(child: _outlinePreview()),
        ],
        if (widget.tabIndex == 1) ...[
          if (widget.editorMode == EditorMode.body)
            _sectionHeader('筛选',
                trailing: _headerIcon(Icons.filter_list,
                    key: _cardFilterBtnKey,
                    active: !widget.cardFilter.isAll,
                    onTap: _showCardFilterMenu))
          else
            _sectionHeader('快速查看'),
          const SizedBox(height: 8),
          Expanded(child: widget.editorMode == EditorMode.body
              ? _cardTable()
              : _cardStats()),
        ],
        if (widget.tabIndex == 2)
          Expanded(
            child: Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.hub, size: 48, color: AppColors.outline.withAlpha(60)),
              const SizedBox(height: 8),
              Text('图谱显示框', style: TextStyle(fontSize: 12, color: AppColors.outline.withAlpha(120))),
            ])),
          ),
        // Function grid
        AnimatedSize(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: widget.quickViewExpanded
              ? const SizedBox.shrink()
              : Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 8),
          // 字数统计：按作者要求先只保留「本章字数」
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.outlineVariant, width: 0.3)),
            ),
            child: Row(children: [
              const Icon(Icons.text_fields, size: 16, color: AppColors.outline),
              const SizedBox(width: 8),
              const Text('本章字数',
                  style: TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
              const Spacer(),
              Text('${widget.wordCount} 字',
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.primary)),
            ]),
          ),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.outlineVariant, width: 0.3))),
            child: GridView.count(
              crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 4, crossAxisSpacing: 4, childAspectRatio: 2.2,
              children: [
                _fnBtn(widget.isFullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
                    widget.isFullscreen ? '退出全屏' : '全屏', widget.onToggleFullscreen),
                _fnBtn(Icons.self_improvement, '专注', widget.onToggleFocus),
                // 第二排：中侧是文本编辑器时才需要撤销/重做；
                // 剧作-卡片的中间是卡片管理区，按设计稿换成管理/关联。
                if (widget.editorMode == EditorMode.drama) ...[
                  _fnBtn(Icons.dashboard_customize, '管理', widget.onToggleCardManage,
                      active: widget.isManagingCards),
                  _fnBtn(Icons.link, '关联', null),
                ] else ...[
                  _fnBtn(Icons.undo, '撤销', widget.canUndo ? widget.onUndo : null),
                  _fnBtn(Icons.redo, '重做', widget.canRedo ? widget.onRedo : null),
                ],
                _fnBtn(Icons.visibility, '显示', null),
                _fnBtn(Icons.lock, '只读', widget.onToggleReadOnly, active: widget.isReadOnly),
                _fnBtn(Icons.save, '保存', widget.onSave),
                _fnBtn(Icons.more_horiz, '更多', null),
                _fnBtn(Icons.text_fields, '${widget.wordCount} 字', null),
                _fnBtn(Icons.timer, _fmtTime(widget.elapsedSeconds), null),
              ],
            ),
          ),
          ]),
        ),
        Container(
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.outlineVariant, width: 0.3))),
          child: InkWell(
            onTap: () {},
            child: const Padding(padding: EdgeInsets.all(16),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.settings, size: 20, color: AppColors.onSurfaceVariant),
                SizedBox(width: 8),
                Text('设置', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.onSurfaceVariant)),
              ]),
            ),
          ),
        ),
      ]),
    );
  }

  String _fmtTime(int sec) {
    final m = sec ~/ 60;
    final s = sec % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  ButtonStyle _primaryBtnStyle() => FilledButton.styleFrom(
    backgroundColor: AppColors.primary,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.xl)),
    padding: const EdgeInsets.symmetric(vertical: 10),
  );

  Widget _fnBtn(IconData icon, String label, VoidCallback? onTap, {bool active = false}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(AppRadius.lg)),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 18,
              color: active ? AppColors.secondary : (onTap != null ? AppColors.onSurfaceVariant : AppColors.outline)),
          const SizedBox(height: 2),
          Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600,
              color: active ? AppColors.onSurfaceVariant : (onTap != null ? AppColors.onSurfaceVariant : AppColors.outline))),
        ]),
      ),
    );
  }
}

/// 剧作-卡片「快速查看」里的一行统计。
class _CardStat {
  final String label;
  final CardFilter filter;

  const _CardStat(this.label, this.filter);
}
