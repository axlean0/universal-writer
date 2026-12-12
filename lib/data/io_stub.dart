import 'dart:typed_data';
// Web 端降级实现：不做真实读写，返回空结果。
// 目的：保证同一套业务代码可以在 Web 上编译运行，数据仅存活于内存。

Future<String> resolveWorkspaceRoot() async => '';

String joinPath(String dir, String name) => '$dir/$name';

String separatorOf(String path) => path.contains(r'\') ? r'\' : '/';

Future<bool> pathExists(String path) async => false;

Future<bool> directoryExists(String path) async => false;

Future<void> ensureDirectory(String path) async {}

Future<String?> readTextFile(String path) async => null;

Future<String?> readTextFileLenient(String path) async => null;

Future<void> writeTextFile(String path, String content) async {}

Future<List<String>> listSubDirectories(String path) async => const [];

Future<bool> deleteDirectory(String path) async => false;

Future<bool> moveDirectory(String from, String to) async => false;

// ── 文件界面用到的能力（Web 端全部降级为空实现）──

class FsEntry {
  final String name;
  final bool isDirectory;
  final int size;
  final DateTime modifiedAt;

  const FsEntry({
    required this.name,
    required this.isDirectory,
    required this.size,
    required this.modifiedAt,
  });
}

Future<List<FsEntry>> listDirectory(String path) async => const [];

Future<bool> renamePath(String from, String to) async => false;

Future<bool> deletePath(String path) async => false;

Future<bool> createTextFile(String path, String content) async => false;

Future<bool> copyFile(String source, String dest) async => false;

Future<bool> openInSystemFileManager(String path) async => false;

Future<bool> writeBinaryFile(String path, List<int> bytes) async => false;
Future<Uint8List?> readBinaryFile(String path) async => null;

Future<bool> saveDataRootMarker(String newRoot) async => false;

void resetRootCache() {}

Future<int> copyDirectoryTree(String from, String to) async => 0;