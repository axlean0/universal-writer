import 'package:flutter/material.dart';
import '../../models/editor_models.dart';
import '../../data/editor_repository.dart';
import '../../theme/app_theme.dart';
import '../hover_scroll_text.dart';

String _toCn(int n) {
  if (n <= 0) return '零';
  const d = ['', '一', '二', '三', '四', '五', '六', '七', '八', '九'];
  const t = ['', '十', '二十', '三十', '四十', '五十', '六十', '七十', '八十', '九十'];
  if (n < 10) return d[n];
  if (n < 100) return '${t[n ~/ 10]}${d[n % 10]}';
  return '$n';
}

/// 新建章应该进哪一卷。
///
/// 优先级：左侧树里当前所在的卷 → 选中章所在的卷 → 剧作模式选中的卷 →
/// 第一个展开的卷 → 第一卷。
///
/// 「当前所在的卷」是树自己的状态（展开/点击/刚建过卷章都会更新），
/// 这样即使一个卷里**还没有章节**，只要用户点过它，新建章就能进这一卷。
/// 原来的实现只认「选中章所在的卷」，空卷永远选不中，于是新卷永远建不了章。
Volume? pickChapterTargetVolume(
  EditorBook book, {
  String? currentVolumeId,
  String? activeChapterId,
  String? activeVolumeId,
  Set<String> expandedVolumeIds = const {},
}) {
  if (book.volumes.isEmpty) return null;

  Volume? byId(String? id) {
    if (id == null) return null;
    for (final v in book.volumes) {
      if (v.id == id) return v;
    }
    return null;
  }

  final current = byId(currentVolumeId);
  if (current != null) return current;

  if (activeChapterId != null) {
    for (final v in book.volumes) {
      if (v.chapters.any((c) => c.id == activeChapterId)) return v;
    }
  }

  final activeVolume = byId(activeVolumeId);
  if (activeVolume != null) return activeVolume;

  for (final v in book.volumes) {
    if (expandedVolumeIds.contains(v.id)) return v;
  }
  return book.volumes.first;
}

class ChapterTree extends StatefulWidget {
  final String? activeChapterId;
  final String? activeVolumeId;
  final EditorMode initialMode;
  final ValueChanged<Chapter> onSelectChapter;
  final ValueChanged<Volume>? onSelectVolume;
  final VoidCallback onBack;
  final VoidCallback? onChanged;
  final ValueChanged<EditorMode>? onModeChanged;

  /// 剧作-大纲模式：卷名后加「卷纲」、章名后加「章纲」。
  final bool showOutlineSuffix;

  const ChapterTree({
    super.key,
    this.activeChapterId,
    this.activeVolumeId,
    this.initialMode = EditorMode.body,
    required this.onSelectChapter,
    this.onSelectVolume,
    required this.onBack,
    this.onChanged,
    this.onModeChanged,
    this.showOutlineSuffix = false,
  });

  @override
  State<ChapterTree> createState() => _ChapterTreeState();
}

class _ChapterTreeState extends State<ChapterTree> {
  late EditorMode _mode;
  final Set<String> _expandedVolumeIds = {};
  final GlobalKey _newBtnKey = GlobalKey();

  /// 左侧树里「当前所在的卷」：展开、点击卷名、刚建过卷/章、选中章都会更新。
  /// 新建章的目标卷优先看它，这样空的卷也能被选中。
  String? _currentVolumeId;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    // 一进来就让「当前卷」有值：优先选中章所在的卷，其次剧作选中的卷
    final chapterId = widget.activeChapterId;
    if (chapterId != null) {
      _currentVolumeId = _volumeOfChapter(chapterId)?.id;
    }
    _currentVolumeId ??= widget.activeVolumeId;
  }

  @override
  void didUpdateWidget(ChapterTree old) {
    super.didUpdateWidget(old);
    // 外部换了选中章（例如顶部搜索跳转），当前卷跟着走
    if (old.activeChapterId != widget.activeChapterId &&
        widget.activeChapterId != null) {
      final volume = _volumeOfChapter(widget.activeChapterId!);
      if (volume != null) _currentVolumeId = volume.id;
    }
  }

  Volume? _volumeOfChapter(String chapterId) {
    if (EditorRepository.i.chapterById(chapterId) == null) return null;
    for (final v in EditorRepository.i.current.volumes) {
      if (v.chapters.any((c) => c.id == chapterId)) return v;
    }
    return null;
  }

  void _markCurrentVolume(String volumeId, {bool expand = true}) {
    _currentVolumeId = volumeId;
    if (expand) _expandedVolumeIds.add(volumeId);
  }

  /// 新建章的目标卷。
  ///
  /// 判定规则见 [pickChapterTargetVolume]（抽成纯函数方便单测）。
  Volume? _targetVolume(EditorBook book) => pickChapterTargetVolume(
        book,
        currentVolumeId: _currentVolumeId,
        activeChapterId: widget.activeChapterId,
        activeVolumeId: widget.activeVolumeId,
        expandedVolumeIds: _expandedVolumeIds,
      );

  void _showNewMenu() {
    final RenderBox box = _newBtnKey.currentContext!.findRenderObject() as RenderBox;
    final Offset offset = box.localToGlobal(Offset.zero);
    final btnWidth = box.size.width;
    showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(offset.dx, offset.dy + box.size.height + 4,
          offset.dx + btnWidth, offset.dy + box.size.height + 4),
      constraints: BoxConstraints(minWidth: btnWidth),
      elevation: 8, color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg),
        side: const BorderSide(color: AppColors.outlineVariant)),
      items: const [
        PopupMenuItem(value: 'volume', height: 40,
          child: Row(children: [Icon(Icons.create_new_folder, size: 20, color: AppColors.primary), SizedBox(width: 12),
            Text('新建卷', style: TextStyle(fontSize: 15))])),
        PopupMenuItem(value: 'chapter', height: 40,
          child: Row(children: [Icon(Icons.note_add, size: 20, color: AppColors.primary), SizedBox(width: 12),
            Text('新建章', style: TextStyle(fontSize: 15))])),
      ],
    ).then((v) {
      if (v == null || !mounted) return;
      final book = EditorRepository.i.current;
      final isVol = v == 'volume';

      // 一个卷都没有时先建默认卷，否则取不到目标卷会抛异常。
      if (!isVol && book.volumes.isEmpty) {
        EditorRepository.i.addVolume('第一卷');
        _markCurrentVolume(book.volumes.first.id);
        setState(() {});
        widget.onChanged?.call();
      }

      final target = isVol ? null : _targetVolume(book);
      final nextNum = isVol ? book.volumes.length + 1 : target!.chapters.length + 1;
      final numStr = '第${_toCn(nextNum)}${isVol ? '卷' : '章'}';

      _showCreateDialog(isVol ? '新建卷' : '新建章', numStr, (name) {
        final full = '$numStr $name';
        if (isVol) {
          EditorRepository.i.addVolume(full);
          // 新建的卷成为「当前卷」：即使它还没有章节，下一次新建章也会进这里
          _markCurrentVolume(book.volumes.last.id);
        } else {
          final volume = target!;
          final before = volume.chapters.length;
          EditorRepository.i.addChapter(volume.id, full);
          _markCurrentVolume(volume.id);
          if (volume.chapters.length > before) {
            widget.onSelectChapter(volume.chapters.last);
          }
        }
        setState(() {});
        widget.onChanged?.call();
      });
    });
  }

  void _showCreateDialog(String title, String numPrefix, ValueChanged<String> onConfirm) {
    final nameCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          content: Form(
            key: formKey,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              // Number display
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(color: AppColors.surfaceContainerLow, borderRadius: BorderRadius.circular(AppRadius.lg)),
                child: Row(children: [
                  const Icon(Icons.tag, size: 16, color: AppColors.outline),
                  const SizedBox(width: 8),
                  Text('编号：$numPrefix', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.primary)),
                ]),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: nameCtrl,
                autofocus: true, maxLength: 15,
                decoration: const InputDecoration(hintText: '名称（必填，≤15字符）', counterText: ''),
                validator: (v) => (v == null || v.trim().isEmpty) ? '名称不能为空' : null,
                onChanged: (_) => setDlg(() {}),
              ),
              if (nameCtrl.text.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: AppColors.surfaceContainerLow, borderRadius: BorderRadius.circular(AppRadius.lg)),
                  child: Row(children: [
                    const Icon(Icons.visibility, size: 16, color: AppColors.outline),
                    const SizedBox(width: 8),
                    Expanded(child: Text('$numPrefix ${nameCtrl.text}', style: const TextStyle(fontSize: 14, color: AppColors.primary))),
                  ]),
                ),
              ],
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  onConfirm(nameCtrl.text.trim());
                  Navigator.pop(ctx);
                }
              },
              child: const Text('创建'),
            ),
          ],
        ),
      ),
    );
  }

  void _showVolumeMenu(Volume v, BuildContext btnCtx) {
    final box = btnCtx.findRenderObject() as RenderBox;
    final off = box.localToGlobal(Offset.zero);
    showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
          off.dx, off.dy + box.size.height + 4,
          off.dx + box.size.width, off.dy + box.size.height + 4),
      items: [
        _menuItem(Icons.edit, '重命名', 'rename'),
        _menuItem(Icons.delete_outline, '删除', 'delete'),
      ],
      elevation: 8, color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg),
        side: const BorderSide(color: AppColors.outlineVariant)),
    ).then((action) {
      if (action == null || !mounted) return;
      if (action == 'delete') {
        setState(() => EditorRepository.i.deleteVolume(v.id));
        widget.onChanged?.call();
      } else if (action == 'rename') {
        _showRenameDialog('重命名卷', v.title, (newName) {
          EditorRepository.i.renameVolume(v.id, newName);
          setState(() {});
          widget.onChanged?.call();
        });
      }
    });
  }

  void _showChapterMenu(Chapter c, BuildContext btnCtx) {
    final box = btnCtx.findRenderObject() as RenderBox;
    final off = box.localToGlobal(Offset.zero);
    showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
          off.dx, off.dy + box.size.height + 4,
          off.dx + box.size.width, off.dy + box.size.height + 4),
      items: [
        _menuItem(Icons.edit, '重命名', 'rename'),
        _menuItem(Icons.delete_outline, '删除', 'delete'),
      ],
      elevation: 8, color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg),
        side: const BorderSide(color: AppColors.outlineVariant)),
    ).then((action) {
      if (action == null || !mounted) return;
      if (action == 'delete') {
        setState(() => EditorRepository.i.deleteChapter(c.id));
        widget.onChanged?.call();
      } else if (action == 'rename') {
        _showRenameDialog('重命名章节', c.title, (newName) {
          EditorRepository.i.renameChapter(c.id, newName);
          setState(() {});
          widget.onChanged?.call();
        });
      }
    });
  }

  void _showRenameDialog(String title, String current, ValueChanged<String> onConfirm) {
    final ctrl = TextEditingController(text: current);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(onPressed: () {
            if (ctrl.text.trim().isNotEmpty) {
              onConfirm(ctrl.text.trim());
              Navigator.pop(ctx);
            }
          }, child: const Text('确定')),
        ],
      ),
    );
  }

  PopupMenuItem<String> _menuItem(IconData icon, String label, String value) =>
      PopupMenuItem<String>(value: value, height: 36,
        child: Row(children: [Icon(icon, size: 18, color: AppColors.onSurfaceVariant), const SizedBox(width: 12),
          Text(label, style: const TextStyle(fontSize: 14))]));

  @override
  Widget build(BuildContext context) {
    final book = EditorRepository.i.current;
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(right: BorderSide(color: AppColors.outlineVariant)),
      ),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Row(children: [
            InkWell(onTap: widget.onBack, borderRadius: BorderRadius.circular(999),
              child: const Padding(padding: EdgeInsets.all(4),
                child: Icon(Icons.arrow_back, size: 24, color: AppColors.onSurfaceVariant))),
            const SizedBox(width: 12),
            Expanded(
              child: HoverScrollText(
                book.title,
                style: const TextStyle(fontSize: 20,
                    fontWeight: FontWeight.w700, color: AppColors.onSurface),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: AppColors.surfaceContainerLow, borderRadius: BorderRadius.circular(999)),
            child: Row(children: [
              _switcherBtn('正文', EditorMode.body),
              _switcherBtn('剧作', EditorMode.drama),
            ]),
          ),
        ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SizedBox(key: _newBtnKey, width: double.infinity, child: FilledButton.icon(
            onPressed: _showNewMenu,
            icon: const Icon(Icons.add, size: 20),
            label: const Text('新建', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.xl)),
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
          )),
        ),
        const SizedBox(height: 20),
        Expanded(
          child: ListView(padding: const EdgeInsets.symmetric(horizontal: 8),
            children: book.volumes.expand<Widget>((v) => _buildVolume(v)).toList(),
          ),
        ),
      ]),
    );
  }

  Widget _switcherBtn(String label, EditorMode mode) {
    final sel = _mode == mode;
    return Expanded(child: GestureDetector(
      onTap: () {
        setState(() => _mode = mode);
        widget.onModeChanged?.call(mode);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: sel ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          boxShadow: sel ? [BoxShadow(color: Colors.black.withAlpha(8), blurRadius: 2)] : null,
        ),
        child: Text(label, textAlign: TextAlign.center,
          style: TextStyle(fontSize: 18,
              fontWeight: sel ? FontWeight.w700 : FontWeight.w400,
              color: sel ? AppColors.primary : AppColors.onSurfaceVariant)),
      ),
    ));
  }

  Widget _outlineSuffix(String label) {
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: Text(label,
          style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: AppColors.outline)),
    );
  }

  List<Widget> _buildVolume(Volume v) {
    final expanded = _expandedVolumeIds.contains(v.id);
    // 卷的选中态有两个来源，视觉上是同一个「当前卷」：
    // - 剧作模式下选中这一卷（右侧编辑卷纲）；
    // - 正文模式下这一卷是「当前卷」（新建章会落到这里）。
    // 之前正文模式下点卷名没有任何反馈，用户不知道自己选中的是哪一卷。
    final isActive = _currentVolumeId == v.id ||
        (widget.activeVolumeId == v.id && _mode == EditorMode.drama);
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Material(
          color: isActive
              ? AppColors.secondaryContainer.withAlpha(70)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: isActive ? const Border(left: BorderSide(color: AppColors.secondary, width: 2)) : null,
            ),
            child: Row(children: [
              // Arrow — expand/collapse only
              InkWell(
                borderRadius: BorderRadius.circular(4),
                onTap: () => setState(() {
                  if (expanded) {
                    _expandedVolumeIds.remove(v.id);
                  } else {
                    _markCurrentVolume(v.id);
                  }
                }),
                child: Padding(padding: const EdgeInsets.all(2),
                  child: Icon(expanded ? Icons.expand_more : Icons.chevron_right, size: 20, color: AppColors.outline)),
              ),
              const SizedBox(width: 8),
              // Volume title — select for editing or toggle expand
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    if (widget.onSelectVolume != null) {
                      // Select volume for drama mode editing
                      widget.onSelectVolume!(v);
                      // Also expand to show chapters
                      setState(() => _markCurrentVolume(v.id));
                    } else {
                      setState(() {
                        if (expanded) {
                          _expandedVolumeIds.remove(v.id);
                        } else {
                          _markCurrentVolume(v.id);
                        }
                        // 正文模式下点卷名也让这一卷成为「当前卷」：
                        // 空卷没有章节可选，只能靠这个指定新建章的目标
                        _currentVolumeId = v.id;
                      });
                    }
                  },
                  child: Row(children: [
                    Flexible(
                      child: Text(v.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 15,
                              fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                              color: isActive ? AppColors.primary : AppColors.onSurface)),
                    ),
                    if (widget.showOutlineSuffix) _outlineSuffix('卷纲'),
                  ]),
                ),
              ),
              Builder(builder: (ctx) => InkWell(
                onTap: () => _showVolumeMenu(v, ctx),
                borderRadius: BorderRadius.circular(4),
                child: const Padding(padding: EdgeInsets.all(2),
                  child: Icon(Icons.more_vert, size: 18, color: AppColors.outline)))),
            ]),
          ),
        ),
      ),
      if (expanded)
        ...v.chapters.map((c) {
          final active = c.id == widget.activeChapterId;
          return Padding(
            padding: const EdgeInsets.only(left: 24, bottom: 2),
            child: Material(
              color: active ? AppColors.secondaryContainer.withAlpha(50) : Colors.transparent,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadius.lg),
                onTap: () {
                  // 选中章也就选中了它所在的卷
                  _currentVolumeId = v.id;
                  widget.onSelectChapter(c);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    border: active ? const Border(left: BorderSide(color: AppColors.secondary, width: 2)) : null,
                  ),
                  child: Row(children: [
                    Expanded(
                      child: Row(children: [
                        Flexible(
                          child: Text(c.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 15,
                                  fontWeight: FontWeight.w400,
                                  color: active ? AppColors.primary : AppColors.onSurfaceVariant)),
                        ),
                        if (widget.showOutlineSuffix) _outlineSuffix('章纲'),
                      ]),
                    ),
                    Builder(builder: (ctx) => InkWell(
                      onTap: () => _showChapterMenu(c, ctx),
                      borderRadius: BorderRadius.circular(4),
                      child: const Padding(padding: EdgeInsets.all(2),
                        child: Icon(Icons.more_vert, size: 16, color: AppColors.outline)))),
                  ]),
                ),
              ),
            ),
          );
        }),
    ];
  }
}
