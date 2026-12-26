// 导入能力的桥：原生文件选择框 + 接收从资源管理器拖进窗口的文件。
//
// 原生实现写在 windows/runner/flutter_window.cpp 里（通道 `universal_writer/import`）：
// - pickFiles：弹系统打开对话框，返回选中路径；
// - filesDropped：用户把文件拖进窗口时，由 C++ 主动回调，带一组路径。
// 其他平台没有实现，调用时返回空列表，不会抛异常。
import 'dart:async';

import 'package:flutter/services.dart';

class ImportBridge {
  ImportBridge._();

  static const _channel = MethodChannel('universal_writer/import');
  static bool _listening = false;
  static final _drops = StreamController<List<String>>.broadcast();

  static void _ensureListening() {
    if (_listening) return;
    _listening = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'filesDropped') {
        final args = call.arguments;
        if (args is List) {
          final paths = args.whereType<String>().toList();
          if (paths.isNotEmpty) _drops.add(paths);
        }
      }
      return null;
    });
  }

  /// 用户从资源管理器拖进窗口的文件路径。
  static Stream<List<String>> get droppedFiles {
    _ensureListening();
    return _drops.stream;
  }

  /// 选一个文件夹（更换数据存放位置用）。取消返回 null。
  static Future<String?> pickFolder() async {
    try {
      final result = await _channel.invokeMethod<String>('pickFolder');
      if (result == null || result.isEmpty) return null;
      return result;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// 切换全屏（原生去边框铺满）。返回切换后是否处于全屏；不支持时返回 null。
  static Future<bool?> toggleFullscreen() async {
    try {
      return await _channel.invokeMethod<bool>('toggleFullscreen');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// 用系统默认程序打开一个文件（等价于在资源管理器里双击）。
  /// 失败返回 false，由调用方决定是否提示。
  static Future<bool> openPath(String path) async {
    try {
      await _channel.invokeMethod<void>('openPath', {'path': path});
      return true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// 打开系统文件选择框，支持多选。取消或平台不支持时返回空列表。
  static Future<List<String>> pickFiles() async {
    _ensureListening();
    try {
      final result = await _channel.invokeMethod<List<Object?>>('pickFiles');
      return (result ?? const <Object?>[]).whereType<String>().toList();
    } on MissingPluginException {
      return const []; // Web / 未实现该通道的平台
    } on PlatformException {
      return const [];
    }
  }
}
