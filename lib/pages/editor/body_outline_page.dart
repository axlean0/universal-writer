import 'dart:async';

import 'package:flutter/material.dart';
import '../../models/editor_models.dart';
import '../../data/settings_store.dart';
import '../../theme/app_theme.dart';
import '../../data/word_count.dart';

/// 正文编辑器（正文-大纲 / 正文-卡片的中间工作区）。
///
/// 两条约定：
/// 1. 每敲一个字就写回数据模型（缺陷 6.1），切章不会再丢字；
/// 2. 撤销不再在这里做「文本快照」，而是按「停手 0.4 秒」把这一轮改动
///    提交给文档级命令栈（缺陷 6.8）。
class BodyOutlinePage extends StatefulWidget {
  final Chapter chapter;
  final bool readOnly;

  /// 专注模式：不再按「设置」里的页宽限制，文字区域自适应铺满中间工作区
  final bool expandWidth;
  final ValueChanged<int>? onWordCountChanged;

  /// 内容有实际改动时回调，父级据此调度落盘。
  final VoidCallback? onEdited;

  /// 一轮输入结束（停手 0.4 秒 / 切章 / 退出）时提交这条改动，
  /// 用于记进撤销栈：(改动前标题, 改动前正文, 改动后标题, 改动后正文)。
  final void Function(String beforeTitle, String beforeBody,
      String afterTitle, String afterBody)? onTextCommitted;

  const BodyOutlinePage({
    super.key,
    required this.chapter,
    this.readOnly = false,
    this.expandWidth = false,
    this.onWordCountChanged,
    this.onEdited,
    this.onTextCommitted,
  });

  @override
  State<BodyOutlinePage> createState() => BodyOutlinePageState();
}

class BodyOutlinePageState extends State<BodyOutlinePage> {
  late TextEditingController _titleCtrl;
  late TextEditingController _bodyCtrl;
  final FocusNode _bodyFocus = FocusNode();

  /// 程序化改文本（切章回填、撤销重做）时置位，避免把「回填」当成用户输入。
  bool _suppressEcho = false;

  /// 上一次已经提交进撤销栈的内容。
  late String _committedTitle;
  late String _committedBody;

  Timer? _commitTimer;

  /// 「停手」多久算一段输入结束。太长会让一次撤销吃掉整场输入，
  /// 太短会把正常打字切得稀碎，0.4 秒是实测比较贴近手感的值。
  static const _commitDelay = Duration(milliseconds: 400);

  int get wordCount => countWords(_bodyCtrl.text);

  /// 把正文某一段选中并滚动到可见（搜索结果跳转用）。
  void selectRange(int start, int length) {
    if (start < 0) return;
    final end = (start + length).clamp(0, _bodyCtrl.text.length);
    final safeStart = start.clamp(0, end);
    // 先聚焦，选区才会显示出来；再设选区，输入框会自动滚到那一行
    _bodyFocus.requestFocus();
    _bodyCtrl.selection = TextSelection(baseOffset: safeStart, extentOffset: end);
  }

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.chapter.title);
    _bodyCtrl = TextEditingController(text: widget.chapter.body);
    _committedTitle = widget.chapter.title;
    _committedBody = widget.chapter.body;
    _titleCtrl.addListener(_onTextChanged);
    _bodyCtrl.addListener(_onTextChanged);
    _notifyStats();
  }

  @override
  void didUpdateWidget(BodyOutlinePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chapter.id != widget.chapter.id) {
      // 换章前先把上一章没提交的改动提交掉
      _commitPending();
      _suppressEcho = true;
      _titleCtrl.text = widget.chapter.title;
      _bodyCtrl.text = widget.chapter.body;
      _suppressEcho = false;
      _committedTitle = widget.chapter.title;
      _committedBody = widget.chapter.body;
      _notifyStats();
    }
  }

  /// 撤销/重做之后，把模型里的文本重新灌回输入框（不产生新的改动）。
  void reloadFromModel() {
    _commitTimer?.cancel();
    _suppressEcho = true;
    _titleCtrl.text = widget.chapter.title;
    _bodyCtrl.text = widget.chapter.body;
    _suppressEcho = false;
    _committedTitle = widget.chapter.title;
    _committedBody = widget.chapter.body;
    _notifyStats();
  }

  /// 把还没提交进撤销栈的改动提交掉（切章、退出、点撤销前调用）。
  void commitPending() => _commitPending();

  void _onTextChanged() {
    if (_suppressEcho) return;

    // ★ 每敲一个字就写回数据模型：切章、切模式都不会再丢字。
    widget.chapter.title = _titleCtrl.text;
    widget.chapter.body = _bodyCtrl.text;
    widget.chapter.wordCount = wordCount;
    widget.onEdited?.call();
    _scheduleCommit();
    _notifyStats();
  }

  void _scheduleCommit() {
    _commitTimer?.cancel();
    _commitTimer = Timer(_commitDelay, _commitPending);
  }

  void _commitPending() {
    _commitTimer?.cancel();
    _commitTimer = null;
    final title = _titleCtrl.text;
    final body = _bodyCtrl.text;
    if (title == _committedTitle && body == _committedBody) return;
    widget.onTextCommitted?.call(_committedTitle, _committedBody, title, body);
    _committedTitle = title;
    _committedBody = body;
  }

  void _notifyStats() {
    final count = wordCount;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onWordCountChanged?.call(count);
    });
  }

  @override
  void dispose() {
    // 退出前把最后一段输入提交进撤销栈
    _commitPending();
    _titleCtrl.removeListener(_onTextChanged);
    _bodyCtrl.removeListener(_onTextChanged);
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 排版跟随「设置 → 编辑器」里的字号 / 行高 / 页宽 / 字体
    final settings = SettingsStore.i.value;
    final bodyStyle = TextStyle(
      fontSize: settings.fontSize,
      fontWeight: FontWeight.w400,
      height: settings.lineHeight,
      color: AppColors.onSurfaceVariant,
    );
    return Container(
      color: AppColors.background,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(32, 12, 32, 32),
        child: ConstrainedBox(
          constraints: BoxConstraints(
              maxWidth: widget.expandWidth ? double.infinity : settings.pageWidth),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
              controller: _titleCtrl,
              readOnly: widget.readOnly,
              style: const TextStyle(fontSize: 40,
                  fontWeight: FontWeight.w700, height: 48 / 40, letterSpacing: -0.8),
              decoration: const InputDecoration(
                hintText: '在此输入章节标题...',
                hintStyle: TextStyle(fontSize: 40, fontWeight: FontWeight.w700,
                    color: AppColors.outlineVariant),
                border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none,
                filled: false, isDense: true, contentPadding: EdgeInsets.zero,
              ),
              maxLines: 2,
            ),
            const SizedBox(height: 40),
            TextField(
              controller: _bodyCtrl,
              focusNode: _bodyFocus,
              readOnly: widget.readOnly,
              maxLines: null,
              style: bodyStyle,
              decoration: InputDecoration(
                hintText: '开始您的创作之旅...',
                hintStyle: bodyStyle.copyWith(color: AppColors.outlineVariant),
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
