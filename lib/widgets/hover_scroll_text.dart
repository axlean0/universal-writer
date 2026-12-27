// 文字超出时，鼠标移上去自动横向匀速滚动到末尾一次（不来回滚），移开回到开头；
// 只有鼠标放上去时才在"被裁掉的那一侧"做淡出，未悬停时不淡化文字。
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
  bool _hovered = false;
  bool _atStart = true;
  bool _atEnd = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onScroll);
  }

  void _onScroll() {
    if (!_controller.hasClients) return;
    final pos = _controller.position;
    final atStart = pos.pixels <= 0.5;
    final atEnd = pos.pixels >= pos.maxScrollExtent - 0.5;
    if (atStart != _atStart || atEnd != _atEnd) {
      setState(() {
        _atStart = atStart;
        _atEnd = atEnd;
      });
    }
  }

  @override
  void didUpdateWidget(covariant HoverScrollText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _atStart = true;
      _atEnd = false;
      if (_controller.hasClients) _controller.jumpTo(0);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onScroll);
    _controller.dispose();
    super.dispose();
  }

  void _onEnter(PointerEnterEvent _) {
    setState(() => _hovered = true);
    // 鼠标进入时布局已经完成，直接读取可滚动距离
    if (!_controller.hasClients) return;
    final max = _controller.position.maxScrollExtent;
    if (max <= 0) return;
    // 匀速：约每秒 3.5 个字（用字号近似字宽），线性曲线
    // 作品名/卷章名共用这里，统一调快
    final fontSize = widget.style?.fontSize ?? 14;
    final pxPerSecond = fontSize * 3.5;
    final ms = (max / pxPerSecond * 1000).round().clamp(350, 30000);
    _controller.animateTo(
      max,
      duration: Duration(milliseconds: ms),
      curve: Curves.linear,
    );
  }

  void _onExit(PointerExitEvent _) {
    setState(() => _hovered = false);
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
      // 是否真的超出（需要滚动）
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

      // 结构上始终包一层 ShaderMask（悬停切换时不重建内部滚动区，
      // 否则正在进行的滚动动画会丢）；是否淡化在 shaderCallback 里决定。
      if (!overflowing) return scroller;

      return ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (rect) {
          // 未悬停时不淡化；悬停时只淡化被裁掉的一侧：
          // 在开头不淡左边、到末尾不淡右边
          final fadeLeft = _hovered && !_atStart;
          final fadeRight = _hovered && !_atEnd;
          if (!fadeLeft && !fadeRight) {
            return const LinearGradient(
              colors: [Color(0xFF000000), Color(0xFF000000)],
            ).createShader(rect);
          }
          const fadePx = 14.0;
          final f = (fadePx / rect.width).clamp(0.0, 0.4);
          final List<Color> colors;
          final List<double> stops;
          if (fadeLeft && fadeRight) {
            colors = const [
              Color(0x00000000),
              Color(0xFF000000),
              Color(0xFF000000),
              Color(0x00000000),
            ];
            stops = [0.0, f, 1 - f, 1.0];
          } else if (fadeLeft) {
            colors = const [Color(0x00000000), Color(0xFF000000)];
            stops = [0.0, f];
          } else {
            colors = const [Color(0xFF000000), Color(0x00000000)];
            stops = [1 - f, 1.0];
          }
          return LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: colors,
            stops: stops,
          ).createShader(rect);
        },
        child: scroller,
      );
    });
  }
}
