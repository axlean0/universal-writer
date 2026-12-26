// 功能栏分界线上的箭头把手。
//
// 作者要的效果：不是悬浮的独立按钮，而是让分界线本身在中间「拐一下」，
// 形成一个 > / < 的箭头形状，浑然一体；收起后换成页面边缘的小箭头凸起。
// 整个把手就是一条线 + 一个折角，没有填充标签，也没有悬停变色。
import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

class EditorEdgeHandle extends StatelessWidget {
  /// 竖分界线（左右两侧）或横分界线（顶部）。
  final Axis axis;

  /// 凸起方向：竖线时 true = 向右、false = 向左；横线时 true = 向下、false = 向上。
  final bool positive;

  /// true：完整分界线（面板展开时，线本身拐一下）；
  /// false：只有边缘的小箭头（面板收起后）。
  final bool fullLine;

  /// 分界线的位置（竖线为 x，横线为 y），默认取盒子中线。
  final double? lineOffset;

  /// 整个可点击盒子的大小。
  final double width;
  final double height;

  final VoidCallback? onTap;

  const EditorEdgeHandle({
    super.key,
    required this.axis,
    required this.positive,
    required this.fullLine,
    this.lineOffset,
    this.width = 32,
    this.height = 48,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final line = lineOffset ?? (axis == Axis.vertical ? width / 2 : height / 2);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: CustomPaint(
          painter: _EdgeHandlePainter(
            axis: axis,
            positive: positive,
            fullLine: fullLine,
            line: line,
          ),
          child: SizedBox(width: width, height: height),
        ),
      ),
    );
  }
}

class _EdgeHandlePainter extends CustomPainter {
  final Axis axis;
  final bool positive;
  final bool fullLine;
  final double line;

  _EdgeHandlePainter({
    required this.axis,
    required this.positive,
    required this.fullLine,
    required this.line,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 1.4;
    const half = 9.0; // 折角上下各延伸多少
    const tip = 7.0; // 折角凸出多少

    final paint = Paint()
      ..color = AppColors.outlineVariant
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final mask = Paint()..color = AppColors.background;

    if (axis == Axis.vertical) {
      final mid = size.height / 2;
      final dir = positive ? 1.0 : -1.0;
      if (fullLine) {
        // 盖掉原来的直分界线中段，再画拐过的线
        canvas.drawRect(
          Rect.fromLTRB(line - 1.4, mid - half, line + 1.4, mid + half),
          mask,
        );
        final path = Path()
          ..moveTo(line, 0)
          ..lineTo(line, mid - half)
          ..lineTo(line + dir * tip, mid)
          ..lineTo(line, mid + half)
          ..lineTo(line, size.height);
        canvas.drawPath(path, paint);
      } else {
        // 收起状态：从边缘伸出的箭头
        final path = Path()
          ..moveTo(line, mid - half)
          ..lineTo(line + dir * tip, mid)
          ..lineTo(line, mid + half);
        canvas.drawPath(path, paint);
      }
    } else {
      final mid = size.width / 2;
      final dir = positive ? 1.0 : -1.0;
      if (fullLine) {
        canvas.drawRect(
          Rect.fromLTRB(mid - half, line - 1.4, mid + half, line + 1.4),
          mask,
        );
        final path = Path()
          ..moveTo(0, line)
          ..lineTo(mid - half, line)
          ..lineTo(mid, line + dir * tip)
          ..lineTo(mid + half, line)
          ..lineTo(size.width, line);
        canvas.drawPath(path, paint);
      } else {
        final path = Path()
          ..moveTo(mid - half, line)
          ..lineTo(mid, line + dir * tip)
          ..lineTo(mid + half, line);
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _EdgeHandlePainter old) =>
      old.axis != axis ||
      old.positive != positive ||
      old.fullLine != fullLine ||
      old.line != line;
}
