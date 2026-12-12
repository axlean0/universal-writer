// 搜索下拉浮层：面板悬浮在内容之上，不再把整条顶栏撑高。
//
// 之前搜索框和结果都在同一个 Column 里，结果一出来顶栏就变高，
// 下面的正文跟着跳。这里用 OverlayPortal + LayerLink 把面板挂到 Overlay 上，
// 位置贴着搜索框下沿，完全不占布局空间。
import 'package:flutter/material.dart';

class SearchOverlay extends StatefulWidget {
  /// 搜索框本身。
  final Widget anchor;

  /// 下拉内容；为 null 或 [visible] 为 false 时不显示。
  final Widget? panel;
  final bool visible;

  /// 面板与搜索框的间距。
  final double offset;

  const SearchOverlay({
    super.key,
    required this.anchor,
    required this.panel,
    required this.visible,
    this.offset = 6,
  });

  @override
  State<SearchOverlay> createState() => _SearchOverlayState();
}

class _SearchOverlayState extends State<SearchOverlay> {
  final OverlayPortalController _portal = OverlayPortalController();
  final LayerLink _link = LayerLink();
  double _width = 360;

  bool get _shouldShow => widget.visible && widget.panel != null;

  @override
  void initState() {
    super.initState();
    if (_shouldShow) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _shouldShow) _portal.show();
      });
    }
  }

  @override
  void didUpdateWidget(covariant SearchOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_shouldShow && !_portal.isShowing) {
      _portal.show();
    } else if (!_shouldShow && _portal.isShowing) {
      _portal.hide();
    }
  }

  @override
  Widget build(BuildContext context) {
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (context) => CompositedTransformFollower(
        link: _link,
        showWhenUnlinked: false,
        targetAnchor: Alignment.bottomLeft,
        followerAnchor: Alignment.topLeft,
        offset: Offset(0, widget.offset),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: _width, child: widget.panel!),
        ),
      ),
      child: CompositedTransformTarget(
        link: _link,
        child: LayoutBuilder(builder: (context, constraints) {
          if (constraints.maxWidth.isFinite && constraints.maxWidth > 0) {
            _width = constraints.maxWidth;
          }
          return widget.anchor;
        }),
      ),
    );
  }
}
