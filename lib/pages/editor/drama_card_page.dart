// 自研的 Card 模型与 Flutter 的 Card 组件同名，这里隐掉组件那个（本文件不用它）
import 'package:flutter/material.dart' hide Card;
import '../../models/card_filter.dart';
import '../../models/card_model.dart';
import '../../data/card_repository.dart';
import '../../theme/app_theme.dart';
import '../../widgets/editor/card_edit_dialog.dart';

class DramaCardPage extends StatefulWidget {
  /// 当前筛选条件。由编辑器状态统一持有，右侧「卡片统计」点击也改它。
  final CardFilter filter;
  final ValueChanged<CardFilter>? onFilterChanged;

  /// 是否处于卡片管理模式。由右侧功能格的「管理」按钮控制，这里只读。
  final bool manageMode;
  final ValueChanged<bool>? onManageModeChanged;

  const DramaCardPage({
    super.key,
    this.filter = CardFilter.all,
    this.onFilterChanged,
    this.manageMode = false,
    this.onManageModeChanged,
  });

  @override
  State<DramaCardPage> createState() => _DramaCardPageState();
}

class _DramaCardPageState extends State<DramaCardPage> {
  final CardRepository _repo = CardRepository.i;
  final Set<String> _selectedIds = {};
  int _viewMode = 1; // 0=list, 1=medium(default), 2=compact

  @override
  void didUpdateWidget(DramaCardPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 退出管理模式时清空选中，避免残留勾选
    if (oldWidget.manageMode && !widget.manageMode) _selectedIds.clear();
  }

  void _toggleManage() => widget.onManageModeChanged?.call(!widget.manageMode);
  void _toggleSelect(String id) => setState(() {
    if (_selectedIds.contains(id)) { _selectedIds.remove(id); } else { _selectedIds.add(id); }
  });
  void _toggleStar(Card card) => setState(() {
    card.starred = !card.starred;
    _repo.markDirty(); // 收藏状态要落盘
  });

  List<Card> get _filteredCards =>
      _repo.all.where(widget.filter.matches).toList();

  /// 关联章节：存的是 ID，显示时反查标题，章节改名不会断链。
  List<String> _refTitles(Card card) {
    final titles = _repo.chapterTitles;
    return card.chapterRefs.map((id) => titles[id] ?? id).toList();
  }

  String get _filterLabel => widget.filter.label;

  void _showCreateDialog() {
    showDialog(
      context: context,
      builder: (_) => CardEditDialog(onSave: (card) => setState(() => _repo.add(card))),
    );
  }

  /// 点卡片 = 编辑卡片（管理模式下的点击用于勾选）。
  void _openCard(Card card) {
    showDialog(
      context: context,
      builder: (_) => CardEditDialog(
        card: card,
        onSave: (edited) => setState(() => _repo.replace(edited)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      // ── Header ──
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(bottom: BorderSide(color: AppColors.outlineVariant, width: 0.3)),
        ),
        child: Row(children: [
          const Text('剧作 / 卡片库', style: TextStyle(fontFamily: 'Manrope', fontSize: 24, fontWeight: FontWeight.w700, color: AppColors.onSurface)),
          const SizedBox(width: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(color: AppColors.surfaceContainerHigh, borderRadius: BorderRadius.circular(999)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(_filterLabel, style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
              if (!widget.filter.isAll) ...[
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () => widget.onFilterChanged?.call(CardFilter.all),
                  child: const Icon(Icons.close, size: 14, color: AppColors.outline),
                ),
              ],
            ]),
          ),
          const Spacer(),
          // View mode switcher
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: AppColors.surfaceContainerLow, borderRadius: BorderRadius.circular(AppRadius.lg)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              _viewBtn(Icons.view_agenda, 0),
              _viewBtn(Icons.grid_view, 1),
              _viewBtn(Icons.view_module, 2),
            ]),
          ),
        ]),
      ),
      // ── Card Grid ──
      Expanded(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: _viewMode == 0 ? _buildListView() : _buildGridView(),
        ),
      ),
      // ── Batch Bar ──
      if (widget.manageMode)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(top: BorderSide(color: AppColors.outlineVariant, width: 0.3)),
          ),
          child: Row(children: [
            Text('已选择 ${_selectedIds.length} 项', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.primary)),
            const SizedBox(width: 16),
            const VerticalDivider(width: 1),
            _batchBtn(Icons.delete, '删除'),
            _batchBtn(Icons.star, '收藏'),
            _batchBtn(Icons.label, '标签'),
            _batchBtn(Icons.drive_file_move, '分组'),
            const Spacer(),
            FilledButton(onPressed: _toggleManage, style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
            ), child: const Text('完成管理', style: TextStyle(fontFamily: 'Manrope', fontSize: 15, fontWeight: FontWeight.w700))),
          ]),
        ),
    ]);
  }

  Widget _viewBtn(IconData icon, int mode) {
    final sel = _viewMode == mode;
    return GestureDetector(
      onTap: () => setState(() => _viewMode = mode),
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: sel ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.normal),
          boxShadow: sel ? [BoxShadow(color: Colors.black.withAlpha(8), blurRadius: 1)] : null,
        ),
        child: Icon(icon, size: 20, color: sel ? AppColors.primary : AppColors.onSurfaceVariant),
      ),
    );
  }

  Widget _batchBtn(IconData icon, String label) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: InkWell(
        onTap: () {},
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 18, color: AppColors.onSurfaceVariant),
          const SizedBox(width: 4),
          Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.onSurfaceVariant)),
        ]),
      ),
    );
  }

  Widget _buildListView() {
    return ListView.separated(
      itemCount: _filteredCards.length,
      separatorBuilder: (_, i) => const Divider(height: 1, color: AppColors.outlineVariant),
      itemBuilder: (_, i) {
        final card = _filteredCards[i];
        return _cardRow(card);
      },
    );
  }

  Widget _cardRow(Card card) {
    final sel = _selectedIds.contains(card.id);
    return InkWell(
      onTap: widget.manageMode ? () => _toggleSelect(card.id) : () => _openCard(card),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        color: Colors.white,
        child: Row(children: [
          if (widget.manageMode) ...[
            Icon(sel ? Icons.check_box : Icons.check_box_outline_blank, size: 20, color: AppColors.primary),
            const SizedBox(width: 12),
          ],
          Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: AppColors.primary.withAlpha(20), borderRadius: BorderRadius.circular(4)),
            child: Text(card.kind.label, style: const TextStyle(fontSize: 11, color: AppColors.primary))),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(card.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.onSurface)),
            if (card.currentDescription.isNotEmpty)
              Text(card.currentDescription, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
          ])),
          if (card.tags.isNotEmpty)
            Row(children: card.tags.take(3).map((t) => Container(
              margin: const EdgeInsets.only(left: 4),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(color: AppColors.surfaceContainerHigh, borderRadius: BorderRadius.circular(999)),
              child: Text(t, style: const TextStyle(fontSize: 10, color: AppColors.outline)),
            )).toList()),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () => _toggleStar(card),
            child: Icon(card.starred ? Icons.star : Icons.star_border, size: 18,
                color: card.starred ? AppColors.secondary : AppColors.outline),
          ),
        ]),
      ),
    );
  }

  Widget _buildGridView() {
    final cards = _filteredCards;
    return GridView.builder(
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2, crossAxisSpacing: 16, mainAxisSpacing: 16, childAspectRatio: 0.85),
      itemCount: cards.length,
      itemBuilder: (_, i) => _cardTile(cards[i]),
    );
  }

  Widget _cardTile(Card card) {
    final sel = _selectedIds.contains(card.id);
    return GestureDetector(
      // 管理模式下的点击用于勾选，普通模式点卡片 = 编辑
      onTap: widget.manageMode ? null : () => _openCard(card),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        elevation: 0,
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.xl),
          border: Border.all(color: AppColors.outlineVariant, width: 0.3),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            if (widget.manageMode) ...[
              GestureDetector(
                onTap: () => _toggleSelect(card.id),
                child: Icon(sel ? Icons.check_box : Icons.check_box_outline_blank, size: 18, color: AppColors.primary),
              ),
              const SizedBox(width: 8),
            ],
            _typeBadge(card.kind),
            const Spacer(),
            GestureDetector(
              onTap: () => _toggleStar(card),
              child: Icon(card.starred ? Icons.star : Icons.star_border, size: 18,
                  color: card.starred ? AppColors.secondary : AppColors.outline),
            ),
          ]),
          const SizedBox(height: 12),
          Text(card.title, style: const TextStyle(fontFamily: 'Manrope', fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.onSurface)),
          const SizedBox(height: 8),
          Expanded(
            child: Text(card.currentDescription, maxLines: 3, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontFamily: 'Manrope', fontSize: 15, height: 1.5, color: AppColors.onSurfaceVariant)),
          ),
          if (card.tags.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 4, runSpacing: 4,
              children: card.tags.map((t) => Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: AppColors.surfaceContainerLow, borderRadius: BorderRadius.circular(999)),
                child: Text(t, style: const TextStyle(fontSize: 11, color: AppColors.outline)),
              )).toList()),
          ],
          if (_refTitles(card).isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.only(top: 8),
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.outlineVariant, width: 0.2))),
              child: Row(children: [
                const Icon(Icons.menu_book, size: 14, color: AppColors.outline),
                const SizedBox(width: 6),
                Expanded(child: Text('关联：${_refTitles(card).join('、')}', maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: AppColors.outline))),
              ]),
            ),
          ],
        ]),
        ),
      ),
    );
  }

  Widget _typeBadge(CardType type) {
    Color bg;
    switch (type) {
      case CardType.character:    bg = AppColors.primary.withAlpha(25); break;
      case CardType.worldSetting: bg = AppColors.secondary.withAlpha(25); break;
      case CardType.event:        bg = AppColors.errorContainer; break;
      case CardType.item:         bg = AppColors.tertiaryFixed; break;
      case CardType.location:
      case CardType.faction:
      default:                    bg = AppColors.surfaceContainerHigh; break;
    }
    return Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(4)),
      child: Text(type.label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.primary)));
  }

  // Public API for EditorShell
  void showCreateDialog() => _showCreateDialog();
}
