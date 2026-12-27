// 搜索下拉浮层：面板悬浮在搜索框下沿，不占布局高度。
//
// 实现用 OverlayEntry（不是 OverlayPortal）：
// OverlayPortal 的 show/hide 不能在 build 期间调用，否则会抛
// "setState during build"，整个界面直接红屏。OverlayEntry 手动插入/移除，
// 时序完全可控，也能稳定地覆盖在页面内容之上。
import 'package:flutter/material.dart';

class SearchOverlay extends StatefulWidget {
  /// 搜索框本身。
  final Widget anchor;

  /// 下拉内容；[visible] 为 false 时不显示。
  final Widget? panel;
  final bool visible;

  /// 面板与搜索框的间距。
  final double offset;

  /// 和搜索框共用的 TapRegion 组 ID。
  /// 面板在 Overlay 里，如果不同组，点面板会被当成"点了外面"而立刻关闭。
  final Object? tapGroupId;



  const SearchOverlay({
    super.key,
    required this.anchor,
    required this.panel,
    required this.visible,
    this.offset = 6,
    this.tapGroupId,
  });

  @override
  State<SearchOverlay> createState() => _SearchOverlayState();
}

class _SearchOverlayState extends State<SearchOverlay> {
  final GlobalKey _anchorKey = GlobalKey();
  OverlayEntry? _entry;
  bool _insertScheduled = false;

  bool get _shouldShow => widget.visible && widget.panel != null;

  @override
  void initState() {
    super.initState();
    if (_shouldShow) _scheduleSync();
  }

  @override
  void didUpdateWidget(covariant SearchOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible != oldWidget.visible ||
        (widget.panel != null) != (oldWidget.panel != null)) {
      _scheduleSync();
    }
  }

  @override
  void dispose() {
    _removeEntry();
    super.dispose();
  }

  /// 统一在帧末同步，避免在 build/layout 期间改 Overlay。
  void _scheduleSync() {
    if (_insertScheduled) return;
    _insertScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _insertScheduled = false;
      if (!mounted) return;
      _shouldShow ? _show() : _removeEntry();
    });
  }

  void _show() {
    if (_entry != null) {
      // 已经在显示，刷新位置和内容
      _entry!.markNeedsBuild();
      return;
    }
    final box = _anchorKey.currentContext?.findRenderObject() as RenderBox?;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (box == null || !box.hasSize || overlay == null) return;
    final overlayBox = overlay.context.findRenderObject();
    if (overlayBox is! RenderBox) return;

    final origin = box.localToGlobal(Offset.zero, ancestor: overlayBox);
    final overlaySize = overlayBox.size;
    // 搜索框可能被两侧栏挤得很窄（窗口变小时尤其明显）；
    // 下拉面板保底 320 宽，避免范围选项和「查找/替换」被压成一团点不到。
    const minPanelWidth = 320.0;
    final desiredWidth =
        box.size.width < minPanelWidth ? minPanelWidth : box.size.width;
    final maxWidth =
        overlaySize.width - 16 < 0 ? 0.0 : overlaySize.width - 16;
    final width = desiredWidth > maxWidth ? maxWidth : desiredWidth;
    var left = origin.dx;
    if (left + width > overlaySize.width - 8) {
      left = overlaySize.width - width - 8;
    }
    if (left < 8) left = 8;
    final top = origin.dy + box.size.height + widget.offset;

    _entry = OverlayEntry(
      builder: (_) => Stack(children: [
        // 不加全屏遮挡层：收起面板交给各界面自己的 TapRegion / 焦点逻辑，
        // 否则点顶栏上的「替换」按钮会被当成"点外面"而收起面板。
        Positioned(
          left: left,
          top: top,
          width: width,
          child: TapRegion(
            groupId: widget.tapGroupId,
            child: Material(
              type: MaterialType.transparency,
              child: widget.panel!,
            ),
          ),
        ),
      ]),
    );
    overlay.insert(_entry!);
  }

  void _removeEntry() {
    _entry?.remove();
    _entry = null;
  }

  @override
  Widget build(BuildContext context) {
    // 面板内容变了（比如搜索结果更新）要重画浮层
    if (_entry != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _entry != null) _entry!.markNeedsBuild();
      });
    }
    return KeyedSubtree(key: _anchorKey, child: widget.anchor);
  }
}
