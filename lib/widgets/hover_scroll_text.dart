// 文字超出时，鼠标移上去自动横向匀速滚动到末尾一次（不来回滚），移开回到开头；
// 两端带淡出/淡入遮罩，避免文字边缘生硬地被切断。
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
    // 匀速：约每秒 2 个字（用字号近似字宽），线性曲线
    final fontSize = widget.style?.fontSize ?? 14;
    final pxPerSecond = fontSize * 2;
    final ms = (max / pxPerSecond * 1000).round().clamp(600, 30000);
    _controller.animateTo(
      max,
      duration: Duration(milliseconds: ms),
      curve: Curves.linear,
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
    final style = widget.style ?? DefaultTextStyle.of(context).style;
    return LayoutBuilder(builder: (context, constraints) {
      // 是否真的超出（需要滚动/需要两端淡入淡出）
      var overflowing = false;
      if (constraints.maxWidth.isFinite && widget.text.isNotEmpty) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        overflowing = painter.width > constraints.maxWidth + 0.5;
      }

      final scroller = MouseRegion(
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
            style: style,
          ),
        ),
      );

      if (!overflowing) return scroller;

      // 两端淡出/淡入
      return ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (rect) {
          const fadePx = 14.0;
          final f = (fadePx / rect.width).clamp(0.0, 0.4);
          return LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: const [
              Color(0x00000000),
              Color(0xFF000000),
              Color(0xFF000000),
              Color(0x00000000),
            ],
            stops: [0.0, f, 1 - f, 1.0],
          ).createShader(rect);
        },
        child: scroller,
      );
    });
  }
}
