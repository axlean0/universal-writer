// 顶部「最近」区域：标签 + 名称 + 时间，可点击跳转。
// 悬停时有浅底色、手型光标和颜色变化作为可点击提示。
import 'package:flutter/material.dart';

import '../data/edited_time.dart';
import '../theme/app_theme.dart';

class RecentLink extends StatefulWidget {
  final String title;
  final DateTime time;
  final VoidCallback? onTap;
  final String tooltip;

  /// 名称最大宽度，超出省略（避免长名字挤坏标题行）。
  final double maxTitleWidth;

  const RecentLink({
    super.key,
    required this.title,
    required this.time,
    this.onTap,
    this.tooltip = '点击查看',
    this.maxTitleWidth = 220,
  });

  @override
  State<RecentLink> createState() => _RecentLinkState();
}

class _RecentLinkState extends State<RecentLink> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final clickable = widget.onTap != null;
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 600),
      child: MouseRegion(
        cursor: clickable ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              // 用同一颜色的 0 透明度，避免从“透明黑”渐变到浅色时中间闪一下灰
              color: _hovered && clickable
                  ? AppColors.surfaceContainerLow
                  : AppColors.surfaceContainerLow.withAlpha(0),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                const Text(
                  '最近',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.72,
                    color: AppColors.outline,
                  ),
                ),
                const SizedBox(height: 2),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: widget.maxTitleWidth),
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: _hovered && clickable
                          ? AppColors.primary
                          : AppColors.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  formatEditedTime(widget.time),
                  style: const TextStyle(fontSize: 11, color: AppColors.outline),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
