// 功能栏分界线上的箭头把手。
//
// 作者要的效果：分界线下来，在中间「两边分开」围成一个小圆角长方形，
// 长方形里画一个 > / < 箭头——整个把手和分界线是一体的；
// 面板收起后，页面边缘凸出同款小长方形（箭头方向相反），点击展开。
import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

class EditorEdgeHandle extends StatelessWidget {
  /// 竖分界线（左右两侧）或横分界线（顶部）。
  final Axis axis;

  /// 凸起方向：竖线时 true = 向右、false = 向左；横线时 true = 向下、false = 向上。
  final bool positive;

  /// true：完整分界线（面板展开时）；false：只在边缘的小块（面板收起后）。
  final bool fullLine;

  /// 分界线的位置（竖线 x / 横线 y）。收起状态下用它判断把手贴哪一边。
  final double? lineOffset;

  /// 点击区域的宽高（只包住把手，不挡正文/搜索框）。
  final double hitWidth;
  final double hitHeight;

  final VoidCallback? onTap;

  const EditorEdgeHandle({
    super.key,
    required this.axis,
    required this.positive,
    required this.fullLine,
    this.lineOffset,
    this.hitWidth = 32,
    this.hitHeight = 48,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    // 没有父级尺寸约束时（比如单独放进 Row）给一个默认尺寸，避免无限宽报错
    return LayoutBuilder(builder: (context, c) {
      final width = c.maxWidth.isFinite
          ? c.maxWidth
          : (axis == Axis.vertical ? 32.0 : 64.0);
      final height = c.maxHeight.isFinite
          ? c.maxHeight
          : (axis == Axis.vertical ? 48.0 : 24.0);
      return SizedBox(
        width: width,
        height: height,
        child: _buildBody(),
      );
    });
  }

  Widget _buildBody() {
    return Stack(
      fit: StackFit.expand,
      children: [
        // 线与把手：不参与点击
        IgnorePointer(
          child: CustomPaint(
            painter: _EdgeHandlePainter(
              axis: axis,
              positive: positive,
              fullLine: fullLine,
              lineOffset: lineOffset,
            ),
          ),
        ),
        // 只有把手附近能点
        Center(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: SizedBox(width: hitWidth, height: hitHeight),
          ),
        ),
      ],
    );
  }
}

class _EdgeHandlePainter extends CustomPainter {
  final Axis axis;
  final bool positive;
  final bool fullLine;
  final double? lineOffset;

  _EdgeHandlePainter({
    required this.axis,
    required this.positive,
    required this.fullLine,
    this.lineOffset,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = AppColors.outlineVariant
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final arrowPaint = Paint()
      ..color = AppColors.onSurfaceVariant
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final mask = Paint()..color = AppColors.background;

    if (axis == Axis.vertical) {
      final mid = size.height / 2;
      final rect = fullLine
          ? Rect.fromCenter(
              center: Offset(lineOffset ?? size.width / 2, mid),
              width: 22,
              height: 40,
            )
          : Rect.fromCenter(
              center: Offset(
                (lineOffset ?? 0) <= size.width / 2 ? 12 : size.width - 12,
                mid,
              ),
              width: 22,
              height: 40,
            );

      if (fullLine) {
        final x = lineOffset ?? size.width / 2;
        // 线在把手处断开，由把手两边连起来
        canvas.drawLine(Offset(x, 0), Offset(x, rect.top), linePaint);
        canvas.drawLine(Offset(x, rect.bottom), Offset(x, size.height), linePaint);
      }
      // 小圆角长方形
      final rr = RRect.fromRectAndRadius(rect, const Radius.circular(11));
      canvas.drawRRect(rr, linePaint);

      // 里面的箭头（> 或 <）
      final cx = rect.center.dx;
      final cy = rect.center.dy;
      final dir = positive ? 1.0 : -1.0;
      final path = Path()
        ..moveTo(cx - 4.5 * dir, cy - 6)
        ..lineTo(cx + 4.5 * dir, cy)
        ..lineTo(cx - 4.5 * dir, cy + 6);
      canvas.drawPath(path, arrowPaint);
    } else {
      final mid = size.width / 2;
      final rect = Rect.fromCenter(
        center: Offset(mid, (lineOffset ?? 0) <= size.height / 2
            ? 12
            : size.height - 12),
        width: 40,
        height: 22,
      );
      if (fullLine) {
        final y = lineOffset ?? size.height / 2;
        // 盖掉原来穿过去的横线中段
        canvas.drawRect(
          Rect.fromLTRB(rect.left - 1, y - 1.5, rect.right + 1, y + 1.5),
          mask,
        );
        canvas.drawLine(Offset(0, y), Offset(rect.left, y), linePaint);
        canvas.drawLine(Offset(rect.right, y), Offset(size.width, y), linePaint);
      }
      final rr = RRect.fromRectAndRadius(rect, const Radius.circular(11));
      canvas.drawRRect(rr, linePaint);

      final cx = rect.center.dx;
      final cy = rect.center.dy;
      final dir = positive ? 1.0 : -1.0;
      final path = Path()
        ..moveTo(cx - 6, cy - 4.5 * dir)
        ..lineTo(cx, cy + 4.5 * dir)
        ..lineTo(cx + 6, cy - 4.5 * dir);
      canvas.drawPath(path, arrowPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _EdgeHandlePainter old) =>
      old.axis != axis ||
      old.positive != positive ||
      old.fullLine != fullLine ||
      old.lineOffset != lineOffset;
}
