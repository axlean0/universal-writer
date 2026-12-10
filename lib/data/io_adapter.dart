// 存储适配层的统一出口。
// 桌面 / 移动端走真实文件系统；Web 端（无 dart:io）自动降级为内存实现。
export 'io_stub.dart' if (dart.library.io) 'io_platform.dart';
