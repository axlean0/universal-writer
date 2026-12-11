// 鼠标悬停时轻微上浮放大的包装。
//
// 用在一个个卡片外面：鼠标移入时轻微放大 + 加一点阴影，移出复原，
// 让"可以点"这件事在桌面端更明显。触摸设备上没有悬停，不会有副作用。
import 'package:flutter/material.dart';

class HoverLift extends StatefulWidget {
  final Widget child;
  final double scale;
  final BorderRadius? borderRadius;

  const HoverLift({
    super.key,
    required this.child,
    this.scale = 1.02,
    this.borderRadius,
  });

  @override
  State<HoverLift> createState() => _HoverLiftState();
}

class _HoverLiftState extends State<HoverLift> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedScale(
        scale: _hovered ? widget.scale : 1.0,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            borderRadius: widget.borderRadius,
            boxShadow: _hovered
                ? [
                    BoxShadow(
                      color: Colors.black.withAlpha(20),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ]
                : const [],
          ),
          child: widget.child,
        ),
      ),
    );
  }
}
