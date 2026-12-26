// 功能栏分界线上的收起/展开小按钮。
//
// 作者要的样子：压在分界线上的竖向圆角小矩形（白底不是单独画的，填充色和界面底色一致），
// 中间盖住一小段分界线，里面是细的 ‹ / › 箭头，简洁细边框。
// 收起后箭头反向、按钮跟着边界走；顶部同款横放。
import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

class EditorEdgeHandle extends StatelessWidget {
  /// 竖分界线（左右两侧）或横分界线（顶部）。
  final Axis axis;

  /// 凸起/箭头方向：竖线时 true = 向右（›），false = 向左（‹）；
  /// 横线时 true = 向下，false = 向上。
  final bool positive;

  /// true：面板展开（一直显示）；false：面板收起（边缘。
  final bool fullLine;

  /// 点击区域的宽高（只包住按钮，不挡正文/搜索框）。
  final double hitWidth;
  final double hitHeight;

  final VoidCallback? onTap;

  const EditorEdgeHandle({
    super.key,
    required this.axis,
    required this.positive,
    required this.fullLine,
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
        child: Center(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: _buildButton(),
            ),
          ),
        ),
      );
    });
  }

  Widget _buildButton() {
    final vertical = axis == Axis.vertical;
    final icon = vertical
        ? (positive ? Icons.chevron_right : Icons.chevron_left)
        : (positive ? Icons.expand_more : Icons.expand_less);
    return Container(
      width: vertical ? 22 : 44,
      height: vertical ? 44 : 22,
      decoration: BoxDecoration(
        // 填充色 = 界面底色，只是为了把分界线擦掉一小段，不是单独的白色块
        color: AppColors.background,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.outlineVariant, width: 1),
      ),
      child: Icon(icon, size: vertical ? 16 : 16, color: AppColors.outline),
    );
  }
}
