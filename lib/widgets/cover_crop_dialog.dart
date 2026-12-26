// 封面裁剪：图片上框选一块（固定 2:3 竖版，和书架卡片一致），确认后输出 PNG。
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class CoverCropDialog extends StatefulWidget {
  final Uint8List bytes;

  const CoverCropDialog({super.key, required this.bytes});

  @override
  State<CoverCropDialog> createState() => _CoverCropDialogState();
}

class _CoverCropDialogState extends State<CoverCropDialog> {
  ui.Image? _image;
  String? _error;

  // 预览区里图片实际显示的区域（BoxFit.contain）
  Rect _imageRect = Rect.zero;
  // 框选区域（相对预览区坐标），宽高比固定 2:3
  Rect _crop = Rect.zero;

  static const double _aspect = 2 / 3; // 宽 / 高
  static const double _minWidth = 60;

  @override
  void initState() {
    super.initState();
    _decode();
  }

  Future<void> _decode() async {
    try {
      final codec = await ui.instantiateImageCodec(widget.bytes);
      final frame = await codec.getNextFrame();
      if (!mounted) return;
      setState(() => _image = frame.image);
    } catch (_) {
      if (mounted) setState(() => _error = '这张图片解码失败，换一张试试');
    }
  }

  /// 预览框变化时重新布局：算出图片显示区域 + 默认裁剪框（居中最大 2:3）。
  void _layoutFor(Size box) {
    final image = _image;
    if (image == null) return;
    final imageW = image.width.toDouble();
    final imageH = image.height.toDouble();
    final scale = (box.width / imageW) < (box.height / imageH)
        ? box.width / imageW
        : box.height / imageH;
    final displayW = imageW * scale;
    final displayH = imageH * scale;
    final rect = Rect.fromLTWH(
      (box.width - displayW) / 2,
      (box.height - displayH) / 2,
      displayW,
      displayH,
    );
    _imageRect = rect;

    // 默认裁剪：在图片区域内最大的 2:3 居中框
    var cropW = displayW;
    var cropH = cropW / _aspect;
    if (cropH > displayH) {
      cropH = displayH;
      cropW = cropH * _aspect;
    }
    if (_crop == Rect.zero) {
      _crop = Rect.fromCenter(
        center: rect.center,
        width: cropW,
        height: cropH,
      );
    } else {
      // 窗口变了：把已有裁剪框夹回图片范围
      _crop = _clampCrop(_crop);
    }
  }

  Rect _clampCrop(Rect r) {
    var w = r.width.clamp(_minWidth, _imageRect.width);
    var h = w / _aspect;
    if (h > _imageRect.height) {
      h = _imageRect.height;
      w = h * _aspect;
    }
    final left = r.left.clamp(_imageRect.left, _imageRect.right - w);
    final top = r.top.clamp(_imageRect.top, _imageRect.bottom - h);
    return Rect.fromLTWH(left, top, w, h);
  }

  void _move(Offset delta) {
    setState(() {
      _crop = _clampCrop(_crop.shift(delta));
    });
  }

  void _resize(Offset delta) {
    setState(() {
      // 拖右下角：宽度跟着走，高度按 2:3 联动
      final newWidth = (_crop.width + delta.dx).clamp(_minWidth, _imageRect.width);
      final newHeight = newWidth / _aspect;
      if (newHeight > _imageRect.height) return;
      _crop = _clampCrop(Rect.fromLTWH(_crop.left, _crop.top, newWidth, newHeight));
    });
  }

  Future<Uint8List?> _cropToPng() async {
    final image = _image;
    if (image == null || _imageRect.width <= 0) return null;
    final scale = image.width / _imageRect.width;
    final src = Rect.fromLTWH(
      (_crop.left - _imageRect.left) * scale,
      (_crop.top - _imageRect.top) * scale,
      _crop.width * scale,
      _crop.height * scale,
    );
    final outW = src.width.round().clamp(1, image.width);
    final outH = src.height.round().clamp(1, image.height);

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawImageRect(
      image,
      src,
      Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
      Paint()..filterQuality = FilterQuality.high,
    );
    final picture = recorder.endRecording();
    final cropped = await picture.toImage(outW, outH);
    final data = await cropped.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        width: 520,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppRadius.xl),
        ),
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            const Text('裁剪封面',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.onSurface)),
            const Spacer(),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: _image == null
                  ? null
                  : () async {
                      final bytes = await _cropToPng();
                      if (!context.mounted) return;
                      Navigator.pop(context, bytes);
                    },
              child: const Text('确定'),
            ),
          ]),
          const SizedBox(height: 8),
          const Text('拖动选框可以移动，拖右下角可以缩放；卡片按 2:3 竖版显示。',
              style: TextStyle(fontSize: 12, color: AppColors.outline)),
          const SizedBox(height: 12),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Text(_error!, style: const TextStyle(fontSize: 14, color: AppColors.error)),
            )
          else if (_image == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: CircularProgressIndicator(),
            )
          else
            LayoutBuilder(builder: (context, constraints) {
              final box = Size(constraints.maxWidth, 380);
              _layoutFor(box);
              return SizedBox(
                width: box.width,
                height: box.height,
                child: Stack(children: [
                  Positioned(
                    left: _imageRect.left,
                    top: _imageRect.top,
                    width: _imageRect.width,
                    height: _imageRect.height,
                    child: RawImage(image: _image, fit: BoxFit.fill),
                  ),
                  // 半透明遮罩 + 裁剪框
                  IgnorePointer(
                    child: CustomPaint(
                      size: box,
                      painter: _CropPainter(imageRect: _imageRect, crop: _crop),
                    ),
                  ),
                  // 拖动移动
                  Positioned(
                    left: _crop.left,
                    top: _crop.top,
                    width: _crop.width,
                    height: _crop.height,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanUpdate: (d) => _move(d.delta),
                      child: const SizedBox.expand(),
                    ),
                  ),
                  // 右下角缩放把手
                  Positioned(
                    left: _crop.right - 14,
                    top: _crop.bottom - 14,
                    width: 28,
                    height: 28,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanUpdate: (d) => _resize(d.delta),
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColors.primary, width: 2),
                        ),
                        child: const Icon(Icons.open_in_full, size: 14, color: AppColors.primary),
                      ),
                    ),
                  ),
                ]),
              );
            }),
        ]),
      ),
    );
  }
}

class _CropPainter extends CustomPainter {
  final Rect imageRect;
  final Rect crop;

  _CropPainter({required this.imageRect, required this.crop});

  @override
  void paint(Canvas canvas, Size size) {
    final mask = Paint()..color = Colors.black.withAlpha(120);
    // 图片范围内、裁剪框之外的区域压暗（用四条矩形拼出来，避免混合模式兼容问题）
    canvas.save();
    canvas.clipRect(imageRect);
    canvas.drawRect(
      Rect.fromLTRB(imageRect.left, imageRect.top, imageRect.right, crop.top),
      mask,
    );
    canvas.drawRect(
      Rect.fromLTRB(imageRect.left, crop.bottom, imageRect.right, imageRect.bottom),
      mask,
    );
    canvas.drawRect(
      Rect.fromLTRB(imageRect.left, crop.top, crop.left, crop.bottom),
      mask,
    );
    canvas.drawRect(
      Rect.fromLTRB(crop.right, crop.top, imageRect.right, crop.bottom),
      mask,
    );
    canvas.restore();

    canvas.drawRect(
      crop,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant _CropPainter old) =>
      old.crop != crop || old.imageRect != imageRect;
}
