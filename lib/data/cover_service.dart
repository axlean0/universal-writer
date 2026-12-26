// 作品封面：存为作品文件夹下的 `封面.png`（没上传就不存在，卡片用默认样式）。
import 'dart:typed_data';

import 'io_adapter.dart';

class CoverService {
  CoverService._();

  static const fileName = '封面.png';

  /// 作品文件夹里的封面路径（文件不一定存在）。
  static String coverPath(String bookDir) => joinPath(bookDir, fileName);

  /// 保存封面（PNG 字节）。
  static Future<bool> save(String bookDir, Uint8List pngBytes) =>
      writeBinaryFile(coverPath(bookDir), pngBytes);

  /// 读取封面字节；没有则 null。
  static Future<Uint8List?> load(String bookDir) =>
      readBinaryFile(coverPath(bookDir));

  /// 删除封面（恢复默认样式）。
  static Future<bool> remove(String bookDir) => deletePath(coverPath(bookDir));
}
