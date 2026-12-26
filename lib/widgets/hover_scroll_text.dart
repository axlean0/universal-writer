// 文字超出时，鼠标移上去自动横向滚动到末尾一次（不来回滚），移开回到开头。
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

class HoverScrollText extends StatefulWidget {
  final String text;
  final TextStyle? style;
  final TextAlign textAlign;

  const HoverScrollText(
    this.text, {
    super.key,
    this.style,
    this.textAlign = TextAlign.start,
  });

  @override
  State<HoverScrollText> createState() => _HoverScrollTextState();
}

class _HoverScrollTextState extends State<HoverScrollText> {
  final ScrollController _controller = ScrollController();

  @override
  void didUpdateWidget(covariant HoverScrollText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text && _controller.hasClients) {
      _controller.jumpTo(0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onEnter(PointerEnterEvent _) {
    // 鼠标进入时布局已经完成，直接读取可滚动距离
    if (!_controller.hasClients) return;
    final max = _controller.position.maxScrollExtent;
    if (max <= 0) return;
    // 速度约 45 像素/秒；太短或太长都夹一下
    final ms = (max * 22).round().clamp(1200, 6000);
    _controller.animateTo(
      max,
      duration: Duration(milliseconds: ms),
      curve: Curves.easeInOut,
    );
  }

  void _onExit(PointerExitEvent _) {
    if (_controller.hasClients) {
      _controller.animateTo(
        0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: _onEnter,
      onExit: _onExit,
      child: SingleChildScrollView(
        controller: _controller,
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        child: Text(
          widget.text,
          maxLines: 1,
          softWrap: false,
          textAlign: widget.textAlign,
          style: widget.style,
        ),
      ),
    );
  }
}
