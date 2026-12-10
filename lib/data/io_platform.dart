// 桌面 / 移动端实现：真实文件读写。
// 数据根目录：<系统文档目录>/UniversalWriter/作品/<作品ID>/
// 结构：作品.json（骨架 + 书架元数据）+ 正文.json + 剧作.json + 卡片.json
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 数据根目录（惰性计算并缓存）。
String? _rootCache;

/// 仅供测试注入数据根目录，生产代码不要设置。
String? debugRootOverride;

Future<String> resolveWorkspaceRoot() async {
  if (debugRootOverride != null) return debugRootOverride!;
  if (_rootCache != null) return _rootCache!;
  final docs = await getApplicationDocumentsDirectory();
  final root = '${docs.path}${Platform.pathSeparator}UniversalWriter';
  _rootCache = root;
  return root;
}

String joinPath(String dir, String name) =>
    '$dir${Platform.pathSeparator}$name';

String separatorOf(String path) =>
    path.contains(r'\') ? r'\' : '/';

Future<bool> pathExists(String path) async =>
    await Directory(path).exists() || await File(path).exists();

Future<bool> directoryExists(String path) async => Directory(path).exists();

Future<void> ensureDirectory(String path) async {
  final dir = Directory(path);
  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }
}

/// 读文本文件。
///
/// 若正式文件不存在、但上一次写入留下的 `.bak` 还在（说明进程在
/// 「原文件移开 → 临时文件转正」之间被杀掉了），则先用备份恢复再读，
/// 不让一次崩溃变成永久丢字。
Future<String?> readTextFile(String path) async {
  final file = File(path);
  if (await file.exists()) return file.readAsString();

  final bak = File('$path.bak');
  if (await bak.exists()) {
    try {
      await bak.rename(path);
      return await file.readAsString();
    } catch (_) {
      return bak.readAsString();
    }
  }
  return null;
}

/// 原子写文本文件。
///
/// 步骤：写 `.tmp`（flush）→ 原文件改名为 `.bak` → `.tmp` 转正 → 删除 `.bak`。
/// 任意一步失败都不允许留下「正式文件不存在」的状态：转正失败会把 `.bak` 移动回来。
Future<void> writeTextFile(String path, String content) async {
  final file = File(path);
  final parent = file.parent;
  if (!await parent.exists()) {
    await parent.create(recursive: true);
  }

  final tmp = File('$path.tmp');
  await tmp.writeAsString(content, flush: true);

  final bak = File('$path.bak');
  var movedAside = false;
  if (await file.exists()) {
    if (await bak.exists()) {
      try {
        await bak.delete();
      } catch (_) {}
    }
    await file.rename(bak.path);
    movedAside = true;
  }

  try {
    await tmp.rename(file.path);
  } catch (_) {
    if (movedAside) {
      try {
        await bak.rename(file.path);
      } catch (_) {}
    }
    rethrow;
  }

  if (movedAside) {
    try {
      await bak.delete();
    } catch (_) {}
  }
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

/// 移动整个目录（用于把作品移入回收站、或从回收站恢复）。
Future<bool> moveDirectory(String from, String to) async {
  final src = Directory(from);
  if (!await src.exists()) return false;
  final target = Directory(to);
  if (await target.exists()) {
    await target.delete(recursive: true);
  }
  final parent = target.parent;
  if (!await parent.exists()) {
    await parent.create(recursive: true);
  }
  await src.rename(to);
  return true;
}
