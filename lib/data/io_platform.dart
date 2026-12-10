// 桌面 / 移动端实现：真实文件读写。
// 数据根目录：<系统文档目录>/UniversalWriter/作品/<作品名>/
// 结构：作品.json（骨架）+ 正文.json + 剧作.json + 卡片.json
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 数据根目录（惰性计算并缓存）。
String? _rootCache;

Future<String> resolveWorkspaceRoot() async {
  if (_rootCache != null) return _rootCache!;
  final docs = await getApplicationDocumentsDirectory();
  final root = '${docs.path}${Platform.pathSeparator}UniversalWriter';
  _rootCache = root;
  return root;
}

Future<bool> pathExists(String path) async =>
    await Directory(path).exists() || await File(path).exists();

Future<void> ensureDirectory(String path) async {
  final dir = Directory(path);
  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }
}

Future<String?> readTextFile(String path) async {
  final file = File(path);
  if (!await file.exists()) return null;
  return file.readAsString();
}

Future<void> writeTextFile(String path, String content) async {
  final file = File(path);
  final parent = file.parent;
  if (!await parent.exists()) {
    await parent.create(recursive: true);
  }
  // 先写临时文件再替换，避免写入中途崩溃导致数据损坏
  final tmp = File('${file.path}.tmp');
  await tmp.writeAsString(content, flush: true);
  if (await file.exists()) await file.delete();
  await tmp.rename(file.path);
}

Future<List<String>> listSubDirectories(String path) async {
  final dir = Directory(path);
  if (!await dir.exists()) return const [];
  return dir
      .list()
      .where((e) => e is Directory)
      .map((e) => e.path.split(Platform.pathSeparator).last)
      .toList();
}

Future<bool> deleteDirectory(String path) async {
  final dir = Directory(path);
  if (!await dir.exists()) return false;
  await dir.delete(recursive: true);
  return true;
}
