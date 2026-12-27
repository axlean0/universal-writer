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

  /// 「快速查看」筛选器和预览定位用的作品结构。
  final List<Volume> volumes;
  final String? currentChapterId;
  final String? currentVolumeId;

  /// 手动选中的快速查看目标；null 表示跟随当前章节。
  final QuickViewTarget? quickViewTarget;

  /// 快速查看当前实际显示的目标（手动目标或跟随当前章节）。
  final QuickViewTarget? quickViewSelection;
  final ValueChanged<QuickViewTarget>? onQuickViewTargetChanged;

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
    this.volumes = const [],
    this.currentChapterId,
    this.currentVolumeId,
    this.quickViewTarget,
    this.quickViewSelection,
    this.onQuickViewTargetChanged,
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

  Future<void> _showQuickViewPicker() async {
    final picked = await showDialog<QuickViewTarget>(
      context: context,
      builder: (_) => _QuickViewPickerDialog(
        volumes: widget.volumes,
        mode: widget.editorMode,
        currentChapterId: widget.currentChapterId,
        currentVolumeId: widget.currentVolumeId,
        selection: widget.quickViewSelection,
      ),
    );
    if (picked == null || !mounted) return;
    widget.onQuickViewTargetChanged?.call(picked);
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
                  active: widget.quickViewTarget != null,
                  onTap: _showQuickViewPicker)),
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

enum _QuickViewEntryKind { header, bookOutline, volumeOutline, chapter }

class _QuickViewPickerEntry {
  final _QuickViewEntryKind kind;
  final String label;
  final QuickViewTarget? target;
  final String? chapterId;
  final bool isCurrentChapter;
  final bool isSelected;

  const _QuickViewPickerEntry({
    required this.kind,
    required this.label,
    this.target,
    this.chapterId,
    this.isCurrentChapter = false,
    this.isSelected = false,
  });
}

/// 快速查看筛选：左栏先选卷，右栏再选总纲/卷纲/章纲（正文模式）或章节（剧作模式）。
///
/// 章节多的作品不能把全部章节一次塞进一个菜单：这里用两个分组列表 + 懒加载，
/// 打开时自动定位到当前章所在的卷，并在列表里标出「当前章」。
class _QuickViewPickerDialog extends StatefulWidget {
  final List<Volume> volumes;
  final EditorMode mode;
  final String? currentChapterId;
  final String? currentVolumeId;
  final QuickViewTarget? selection;

  const _QuickViewPickerDialog({
    required this.volumes,
    required this.mode,
    required this.currentChapterId,
    required this.currentVolumeId,
    required this.selection,
  });

  @override
  State<_QuickViewPickerDialog> createState() => _QuickViewPickerDialogState();
}

class _QuickViewPickerDialogState extends State<_QuickViewPickerDialog> {
  static const double _rowExtent = 38;
  static const double _volumeExtent = 42;

  String? _selectedVolumeId;
  late final ScrollController _volumeScroll;
  late final ScrollController _contentScroll;

  @override
  void initState() {
    super.initState();
    _selectedVolumeId = _initialVolumeId();
    _volumeScroll = ScrollController(initialScrollOffset: _volumeScrollOffset());
    _contentScroll =
        ScrollController(initialScrollOffset: _contentScrollOffset(_entries));
  }

  @override
  void dispose() {
    _volumeScroll.dispose();
    _contentScroll.dispose();
    super.dispose();
  }

  String? _volumeIdOfChapter(String? chapterId) {
    if (chapterId == null) return null;
    for (final v in widget.volumes) {
      if (v.chapters.any((c) => c.id == chapterId)) return v.id;
    }
    return null;
  }

  String? get _currentVolumeId =>
      _volumeIdOfChapter(widget.currentChapterId) ?? widget.currentVolumeId;

  String? get _previewVolumeId {
    final selection = widget.selection;
    if (selection == null) return null;
    switch (selection.scope) {
      case QuickViewScope.book:
        return null;
      case QuickViewScope.volume:
        return selection.volumeId;
      case QuickViewScope.chapter:
        return _volumeIdOfChapter(selection.chapterId);
    }
  }

  String? _initialVolumeId() {
    // 需求：检测当前章属于哪一卷，打开筛选直接先选这一卷。
    final current = _currentVolumeId;
    if (current != null && widget.volumes.any((v) => v.id == current)) {
      return current;
    }
    final preview = _previewVolumeId;
    if (preview != null && widget.volumes.any((v) => v.id == preview)) {
      return preview;
    }
    return widget.volumes.isNotEmpty ? widget.volumes.first.id : null;
  }

  Volume? get _selectedVolume {
    final id = _selectedVolumeId;
    if (id == null) return null;
    for (final v in widget.volumes) {
      if (v.id == id) return v;
    }
    return null;
  }

  double _volumeScrollOffset() {
    final index =
        widget.volumes.indexWhere((v) => v.id == _selectedVolumeId);
    if (index <= 0) return 0;
    return (index - 2) * _volumeExtent;
  }

  /// 先用当前章所在的卷，没有当前章时再用正在查看的卷。
  double _contentScrollOffset(List<_QuickViewPickerEntry> entries) {
    var focus = -1;
    final currentId = widget.currentChapterId;
    if (currentId != null) {
      focus = entries.indexWhere((e) =>
          e.kind == _QuickViewEntryKind.chapter &&
          e.chapterId == currentId);
    }
    if (focus < 0) {
      final selection = widget.selection;
      if (selection != null) {
        if (selection.scope == QuickViewScope.book) {
          focus = entries.indexWhere(
              (e) => e.kind == _QuickViewEntryKind.bookOutline);
        } else if (selection.scope == QuickViewScope.volume &&
            selection.volumeId == _selectedVolumeId) {
          focus = entries.indexWhere(
              (e) => e.kind == _QuickViewEntryKind.volumeOutline);
        } else if (selection.scope == QuickViewScope.chapter) {
          focus = entries.indexWhere((e) =>
              e.kind == _QuickViewEntryKind.chapter &&
              e.chapterId == selection.chapterId);
        }
      }
    }
    // 前面的总纲/卷纲行别一打开就被滚走；章节靠后才自动滚过去
    if (focus < 8) return 0;
    return (focus - 2) * _rowExtent;
  }

  Volume? _volumeOfChapter(String? chapterId) {
    if (chapterId == null) return null;
    for (final v in widget.volumes) {
      if (v.chapters.any((c) => c.id == chapterId)) return v;
    }
    return null;
  }

  Chapter? _chapterById(String? chapterId) {
    if (chapterId == null) return null;
    for (final v in widget.volumes) {
      for (final c in v.chapters) {
        if (c.id == chapterId) return c;
      }
    }
    return null;
  }

  /// 弹窗顶部显示「正在查看：xxx」，手动预览和自动跟随都不会搞混。
  String get _selectionSummary {
    final selection = widget.selection;
    if (selection == null) return '未选择章节';
    if (selection.scope == QuickViewScope.book) return '作品总纲';
    if (selection.scope == QuickViewScope.volume) {
      final volume = widget.volumes
          .where((v) => v.id == selection.volumeId)
          .toList();
      final name = volume.isEmpty ? '这一卷' : volume.first.title;
      return '$name · 卷纲';
    }
    final chapter = _chapterById(selection.chapterId);
    final volume = _volumeOfChapter(selection.chapterId);
    final parts = <String>[
      if (volume != null) volume.title,
      if (chapter != null) chapter.title,
    ];
    final who = parts.isEmpty ? '这一章' : parts.join(' · ');
    return widget.mode == EditorMode.body ? '$who · 章纲' : '$who · 正文';
  }

  List<_QuickViewPickerEntry> get _entries {
    final volume = _selectedVolume;
    final selection = widget.selection;
    final entries = <_QuickViewPickerEntry>[];

    if (widget.mode == EditorMode.body) {
      entries.add(_QuickViewPickerEntry(
        kind: _QuickViewEntryKind.bookOutline,
        label: '作品总纲',
        target: const QuickViewTarget.book(),
        isSelected: selection?.scope == QuickViewScope.book,
      ));
      if (volume == null) {
        entries.add(const _QuickViewPickerEntry(
            kind: _QuickViewEntryKind.header, label: '还没有卷'));
        return entries;
      }
      entries.add(_QuickViewPickerEntry(
        kind: _QuickViewEntryKind.volumeOutline,
        label: '${volume.title} · 卷纲',
        target: QuickViewTarget.volume(volume.id),
        isSelected: selection?.scope == QuickViewScope.volume &&
            selection?.volumeId == volume.id,
      ));
      entries.add(_QuickViewPickerEntry(
        kind: _QuickViewEntryKind.header,
        label: '${volume.title} · 章纲',
      ));
      if (volume.chapters.isEmpty) {
        entries.add(const _QuickViewPickerEntry(
            kind: _QuickViewEntryKind.header, label: '这一卷还没有章节'));
      } else {
        for (final c in volume.chapters) {
          entries.add(_QuickViewPickerEntry(
            kind: _QuickViewEntryKind.chapter,
            label: c.title.trim().isEmpty ? '未命名章节' : c.title,
            target: QuickViewTarget.chapter(c.id),
            chapterId: c.id,
            isCurrentChapter: c.id == widget.currentChapterId,
            isSelected: selection?.scope == QuickViewScope.chapter &&
                selection?.chapterId == c.id,
          ));
        }
      }
      return entries;
    }

    // 剧作-大纲：快速查看显示的是正文，只列章节；卷只作为分组。
    if (volume == null) {
      entries.add(const _QuickViewPickerEntry(
          kind: _QuickViewEntryKind.header, label: '还没有卷'));
      return entries;
    }
    entries.add(_QuickViewPickerEntry(
      kind: _QuickViewEntryKind.header,
      label: '${volume.title} · 章节',
    ));
    if (volume.chapters.isEmpty) {
      entries.add(const _QuickViewPickerEntry(
          kind: _QuickViewEntryKind.header, label: '这一卷还没有章节'));
      return entries;
    }
    for (final c in volume.chapters) {
      entries.add(_QuickViewPickerEntry(
        kind: _QuickViewEntryKind.chapter,
        label: c.title.trim().isEmpty ? '未命名章节' : c.title,
        target: QuickViewTarget.chapter(c.id),
        chapterId: c.id,
        isCurrentChapter: c.id == widget.currentChapterId,
        isSelected: selection?.scope == QuickViewScope.chapter &&
            selection?.chapterId == c.id,
      ));
    }
    return entries;
  }

  void _selectVolume(String id) {
    if (id == _selectedVolumeId) return;
    setState(() => _selectedVolumeId = id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_contentScroll.hasClients) return;
      final offset = _contentScrollOffset(_entries);
      final max = _contentScroll.position.maxScrollExtent;
      _contentScroll.jumpTo(offset.clamp(0.0, max));
    });
  }

  Widget _tag(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.secondaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(label,
          style: const TextStyle(
              fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.primary)),
    );
  }

  Widget _volumeRow(Volume v) {
    final selected = v.id == _selectedVolumeId;
    final isCurrent = v.id == _currentVolumeId;
    final isPreview = v.id == _previewVolumeId;
    return InkWell(
      key: ValueKey('quick-view-volume-${v.id}'),
      onTap: () => _selectVolume(v.id),
      child: Container(
        height: _volumeExtent,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: selected ? AppColors.secondaryContainer.withAlpha(70) : null,
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        child: Row(children: [
          Expanded(
            child: Text(
              v.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? AppColors.primary : AppColors.onSurfaceVariant,
              ),
            ),
          ),
          if (isCurrent) _tag('当前卷'),
          if (isPreview && !isCurrent)
            Tooltip(
              message: '正在查看这一卷',
              child: const Padding(
                padding: EdgeInsets.only(left: 4),
                child:
                    Icon(Icons.check_circle, size: 14, color: AppColors.secondary),
              ),
            ),
        ]),
      ),
    );
  }

  Widget _entryRow(_QuickViewPickerEntry entry) {
    if (entry.kind == _QuickViewEntryKind.header) {
      return Container(
        height: _rowExtent,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.centerLeft,
        child: Text(
          entry.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.3,
            color: AppColors.outline,
          ),
        ),
      );
    }

    final icon = switch (entry.kind) {
      _QuickViewEntryKind.bookOutline => Icons.menu_book_outlined,
      _QuickViewEntryKind.volumeOutline => Icons.account_tree_outlined,
      _QuickViewEntryKind.chapter => Icons.article_outlined,
      _QuickViewEntryKind.header => Icons.segment,
    };
    Key? rowKey;
    if (entry.kind == _QuickViewEntryKind.bookOutline) {
      rowKey = const ValueKey('quick-view-book-outline');
    } else if (entry.kind == _QuickViewEntryKind.volumeOutline) {
      rowKey = ValueKey('quick-view-volume-outline-${entry.target?.volumeId}');
    } else if (entry.kind == _QuickViewEntryKind.chapter) {
      rowKey = ValueKey('quick-view-chapter-${entry.chapterId}');
    }

    return InkWell(
      key: rowKey,
      onTap: entry.target == null
          ? null
          : () => Navigator.of(context).pop(entry.target),
      child: Container(
        height: _rowExtent,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: entry.isSelected
              ? AppColors.secondaryContainer.withAlpha(40)
              : null,
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        child: Row(children: [
          Icon(icon,
              size: 16,
              color: entry.isSelected ? AppColors.primary : AppColors.outline),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              entry.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: entry.isSelected || entry.isCurrentChapter
                    ? FontWeight.w600
                    : FontWeight.w400,
                color: entry.isSelected
                    ? AppColors.primary
                    : AppColors.onSurfaceVariant,
              ),
            ),
          ),
          if (entry.isCurrentChapter) _tag('当前'),
          if (entry.isSelected)
            const Padding(
              padding: EdgeInsets.only(left: 4),
              child: Icon(Icons.check_circle, size: 16, color: AppColors.primary),
            ),
        ]),
      ),
    );
  }

  Widget _paneHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.4,
            color: AppColors.outline,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final width = (screen.width - 64).clamp(280.0, 480.0).toDouble();
    final height = (screen.height - 140).clamp(260.0, 420.0).toDouble();
    final leftWidth = (width * 0.34).clamp(110.0, 160.0).toDouble();
    final entries = _entries;

    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.xl)),
      child: SizedBox(
        width: width,
        height: height,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
            child: Row(children: [
              const Text('快速查看',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '正在查看：$_selectionSummary',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: AppColors.outline),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close, size: 18, color: AppColors.outline),
                tooltip: '关闭',
                splashRadius: 16,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              ),
            ]),
          ),
          const Divider(height: 1, color: AppColors.outlineVariant),
          Expanded(
            child: Row(children: [
              SizedBox(
                width: leftWidth,
                child: Column(children: [
                  _paneHeader('卷'),
                  Expanded(
                    child: ListView.builder(
                      controller: _volumeScroll,
                      itemExtent: _volumeExtent,
                      itemCount: widget.volumes.length,
                      itemBuilder: (_, i) => _volumeRow(widget.volumes[i]),
                    ),
                  ),
                ]),
              ),
              const VerticalDivider(
                  width: 1, color: AppColors.outlineVariant),
              Expanded(
                child: Column(children: [
                  _paneHeader(widget.mode == EditorMode.body ? '大纲' : '正文'),
                  Expanded(
                    child: ListView.builder(
                      controller: _contentScroll,
                      itemExtent: _rowExtent,
                      itemCount: entries.length,
                      itemBuilder: (_, i) => _entryRow(entries[i]),
                    ),
                  ),
                ]),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
