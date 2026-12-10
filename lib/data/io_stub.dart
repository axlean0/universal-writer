// Web 端降级实现：不做真实读写，返回空结果。
// 目的：保证同一套业务代码可以在 Web 上编译运行，数据仅存活于内存。

Future<String> resolveWorkspaceRoot() async => '';

String joinPath(String dir, String name) => '$dir/$name';

String separatorOf(String path) => path.contains(r'\') ? r'\' : '/';

Future<bool> pathExists(String path) async => false;

Future<bool> directoryExists(String path) async => false;

Future<void> ensureDirectory(String path) async {}

Future<String?> readTextFile(String path) async => null;

Future<void> writeTextFile(String path, String content) async {}

Future<List<String>> listSubDirectories(String path) async => const [];

Future<bool> deleteDirectory(String path) async => false;

Future<bool> moveDirectory(String from, String to) async => false;
