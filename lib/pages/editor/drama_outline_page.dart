import 'package:flutter/material.dart';
import '../../models/editor_models.dart';
import '../../data/editor_repository.dart';
import '../../data/word_count.dart';
import '../../theme/app_theme.dart';

/// 剧作编辑区 — auto-switches between 总纲/卷纲/章纲 based on selection.
class DramaOutlinePage extends StatefulWidget {
  final Chapter? chapter;
  final Volume? volume;
  final bool readOnly;

  /// 专注模式：文字区域自适应铺满中间工作区
  final bool expandWidth;

  /// 内容有改动时回调，父级据此调度落盘。
  final VoidCallback? onEdited;

  /// 字数变化时回调（右侧功能栏的「字数」用）。
  final ValueChanged<int>? onWordCountChanged;

  const DramaOutlinePage({
    super.key,
    this.chapter,
    this.volume,
    this.readOnly = false,
    this.expandWidth = false,
    this.onEdited,
    this.onWordCountChanged,
  });

  @override
  State<DramaOutlinePage> createState() => _DramaOutlinePageState();
}

class _DramaOutlinePageState extends State<DramaOutlinePage> {
  late TextEditingController _ctrl;

  /// 切换选中时把新内容灌进输入框，避免触发「正在保存」逻辑
  bool _suppressEcho = false;

  String get _title {
    if (widget.chapter != null) return widget.chapter!.title;
    if (widget.volume != null) return widget.volume!.title;
    return '作品总纲';
  }

  String get _content {
    if (widget.chapter != null) return widget.chapter!.dramaOutline;
    if (widget.volume != null) return widget.volume!.dramaOutline;
    return EditorRepository.i.current.dramaOutline;
  }

  /// 把输入框里的内容写回指定对象（不能拿新选中的 widget 来存旧文本）。
  void _saveTo(Chapter? chapter, Volume? volume) {
    final text = _ctrl.text;
    if (chapter != null) {
      chapter.dramaOutline = text;
    } else if (volume != null) {
      volume.dramaOutline = text;
    } else {
      EditorRepository.i.current.dramaOutline = text;
    }
  }

  void _saveContent() => _saveTo(widget.chapter, widget.volume);

  void _notifyWordCount() {
    if (widget.onWordCountChanged == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final callback = widget.onWordCountChanged;
      if (callback != null) callback(countWords(_ctrl.text));
    });
  }

  void _onTextChanged() {
    if (_suppressEcho) return;
    // 每改一个字就写回模型并触发自动保存，和正文-大纲一致
    _saveContent();
    widget.onEdited?.call();
    _notifyWordCount();
  }

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: _content);
    _ctrl.addListener(_onTextChanged);
    _notifyWordCount();
  }

  @override
  void didUpdateWidget(DramaOutlinePage old) {
    super.didUpdateWidget(old);
    if (old.chapter?.id != widget.chapter?.id || old.volume?.id != widget.volume?.id) {
      // 先把旧内容保存回旧对象，再加载新对象自己的内容；
      // 否则总纲/卷纲/章纲会互相覆盖，变成同一份内容。
      _saveTo(old.chapter, old.volume);
      _suppressEcho = true;
      _ctrl.text = _content;
      _suppressEcho = false;
      _notifyWordCount();
    }
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onTextChanged);
    _saveContent();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.background,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(32, 12, 32, 32),
        child: ConstrainedBox(
          constraints: BoxConstraints(
              maxWidth: widget.expandWidth ? double.infinity : 672),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            // Title：字号/字重/行高和正文-大纲的章节标题保持一致
            Text(_title, style: const TextStyle(fontSize: 40,
                fontWeight: FontWeight.w700, height: 48 / 40,
                letterSpacing: -0.8, color: AppColors.primary)),
            const SizedBox(height: 24),
            // Content area
            TextField(
              controller: _ctrl,
              readOnly: widget.readOnly,
              maxLines: null,
              style: const TextStyle(fontSize: 18,
                  fontWeight: FontWeight.w400, height: 1.8, color: AppColors.onSurfaceVariant),
              decoration: const InputDecoration(
                hintText: '在此编写大纲...',
                hintStyle: TextStyle(fontSize: 18,
                    color: AppColors.outlineVariant, height: 1.8),
                border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none,
                filled: false, isDense: true, contentPadding: EdgeInsets.zero,
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
