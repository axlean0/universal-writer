// 桌面 / 移动端实现：真实文件读写。
// 数据根目录：<系统文档目录>/UniversalWriter/作品/<作品ID>/
// 结构：作品.json（骨架 + 书架元数据）+ 正文.json + 剧作.json + 卡片.json
import 'dart:convert';
import 'dart:typed_data';
import 'dart:io';

import 'gbk_table.dart';

import 'package:path_provider/path_provider.dart';

/// 数据根目录（惰性计算并缓存）。
String? _rootCache;
String? _markerDir; // 记录 data-root.txt 在哪个目录，改路径时写回原处

/// 仅供测试注入数据根目录，生产代码不要设置。
String? debugRootOverride;

/// 数据根目录的解析顺序（按优先级）：
/// 1. 环境变量 `UNIVERSAL_WRITER_DATA`
/// 2. 从 exe 所在目录逐级向上找 `data-root.txt`（开发期用它把数据钉在工作区，
///    这样 rebuild、flutter clean 都不会碰到用户数据）
/// 3. exe 同级的 `UniversalWriter/`（便携模式，发给别人时默认就是它）
/// 4. 系统文档目录（兜底，只有前面都不可用时才回到 C 盘）
Future<String> resolveWorkspaceRoot() async {
  if (debugRootOverride != null) return debugRootOverride!;
  if (_rootCache != null) return _rootCache!;

  final root = await _resolveRoot();
  _rootCache = root;
  return root;
}

/// 记住新的数据根目录：改写找到的 data-root.txt，下次启动按它走。
Future<bool> saveDataRootMarker(String newRoot) async {
  try {
    final dir = _markerDir ?? _exeDir();
    if (dir.isEmpty) return false;
    await writeTextFile('$dir${Platform.pathSeparator}data-root.txt', newRoot);
    return true;
  } catch (_) {
    return false;
  }
}

/// 让下次解析重新找数据根（切换目录后用）。
void resetRootCache() {
  _rootCache = null;
}

/// 把一个目录整棵树复制到另一个目录（换数据位置时用）。
/// 返回复制成功的文件数。
Future<int> copyDirectoryTree(String from, String to) async {
  var count = 0;
  final source = Directory(from);
  if (!await source.exists()) return 0;
  await ensureDirectory(to);
  await for (final entity in source.list(recursive: true, followLinks: false)) {
    final relative = entity.path.substring(from.length);
    final target = '$to$relative';
    if (entity is Directory) {
      await ensureDirectory(target);
    } else if (entity is File) {
      // 跳过备份包：换位置没必要把它们也搬过去
      final parentName = entity.parent.path.split(Platform.pathSeparator).last;
      if (parentName == '备份' && entity.path.toLowerCase().endsWith('.zip')) continue;
      if (await copyFile(entity.path, target)) count++;
    }
  }
  return count;
}

Future<String> _resolveRoot() async {
  // 1. 环境变量
  final env = Platform.environment['UNIVERSAL_WRITER_DATA'];
  if (env != null && env.trim().isNotEmpty) return env.trim();

  final exeDir = _exeDir();

  // 2. 从 exe 目录向上找 data-root.txt
  var dir = exeDir;
  for (var i = 0; i < 8; i++) {
    final marker = File('$dir${Platform.pathSeparator}data-root.txt');
    if (await marker.exists()) {
      final raw = (await marker.readAsString()).trim();
      _markerDir = dir;
      if (raw.isNotEmpty) {
        final line = raw.split(RegExp(r'\r?\n')).first.trim();
        // 相对路径按 data-root.txt 所在目录解析
        return _isAbsolute(line) ? line : '$dir${Platform.pathSeparator}$line';
      }
    }
    final parent = Directory(dir).parent.path;
    if (parent == dir || parent.isEmpty) break;
    dir = parent;
  }

  // 3. exe 同级的 UniversalWriter（便携模式）
  if (exeDir.isNotEmpty) {
    return '$exeDir${Platform.pathSeparator}UniversalWriter';
  }

  // 4. 兜底：系统文档目录
  final docs = await getApplicationDocumentsDirectory();
  return '${docs.path}${Platform.pathSeparator}UniversalWriter';
}

String _exeDir() {
  try {
    final exe = Platform.resolvedExecutable;
    final index = exe.lastIndexOf(Platform.pathSeparator);
    return index > 0 ? exe.substring(0, index) : '';
  } catch (_) {
    return '';
  }
}

bool _isAbsolute(String path) =>
    RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(path) || path.startsWith(r'\\');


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

/// 读文本：先按 UTF-8 解，失败再按 GBK 解（网上下载的中文 txt 多半是 GBK）。
/// 两种都读不了才返回 null，不抛异常。
Future<String?> readTextFileLenient(String path) async {
  final file = File(path);
  if (!await file.exists()) return null;
  final bytes = await file.readAsBytes();
  try {
    return utf8.decode(bytes);
  } catch (_) {
    // 不是 UTF-8，按 GBK 再试一次
    return decodeGbk(bytes);
  }
}

/// 原子写文本文件。
///
/// 步骤：写 `.tmp`（flush）→ 原文件改名为 `.bak` → `.tmp` 转正 → 删除 `.bak`。
/// 任意一步失败都不允许留下「正式文件不存在」的状态：转正失败会把 `.bak` 移动回来。
/// 原子写二进制文件（备份包这类大文件用）。
Future<bool> writeBinaryFile(String path, List<int> bytes) async {
  final file = File(path);
  final parent = file.parent;
  if (!await parent.exists()) await parent.create(recursive: true);
  final tmp = File('$path.tmp');
  try {
    await tmp.writeAsBytes(bytes, flush: true);
    if (await file.exists()) await file.delete();
    await tmp.rename(path);
    return true;
  } catch (_) {
    try {
      if (await tmp.exists()) await tmp.delete();
    } catch (_) {}
    return false;
  }
}

/// 读二进制文件；不存在或读不了返回 null。
Future<Uint8List?> readBinaryFile(String path) async {
  final file = File(path);
  if (!await file.exists()) return null;
  try {
    return await file.readAsBytes();
  } catch (_) {
    return null;
  }
}

/// 原子写文本文件。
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

// ── 文件界面用到的能力 ──

/// 目录里的一项。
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

/// 列出目录内容（不递归）。目录不存在时返回空表。
Future<List<FsEntry>> listDirectory(String path) async {
  final dir = Directory(path);
  if (!await dir.exists()) return const [];

  final entries = <FsEntry>[];
  await for (final item in dir.list(followLinks: false)) {
    final stat = await item.stat();
    final name = item.path.split(Platform.pathSeparator).last;
    entries.add(FsEntry(
      name: name,
      isDirectory: stat.type == FileSystemEntityType.directory,
      size: stat.type == FileSystemEntityType.directory ? 0 : stat.size,
      modifiedAt: stat.modified,
    ));
  }
  return entries;
}

/// 删除文件或目录（通用）。
Future<bool> deletePath(String path) async {
  final file = File(path);
  if (await file.exists()) {
    await file.delete();
    return true;
  }
  final dir = Directory(path);
  if (await dir.exists()) {
    await dir.delete(recursive: true);
    return true;
  }
  return false;
}

/// 重命名 / 移动文件或目录（两者通用）。
Future<bool> renamePath(String from, String to) async {
  if (!await pathExists(from)) return false;
  if (await pathExists(to)) return false; // 不覆盖已有对象
  final parent = Directory(File(to).parent.path);
  if (!await parent.exists()) await parent.create(recursive: true);
  await Directory(from).exists()
      ? await Directory(from).rename(to)
      : await File(from).rename(to);
  return true;
}

/// 复制文件到目标路径。目标已存在时返回 false，不覆盖。
Future<bool> copyFile(String source, String dest) async {
  final src = File(source);
  if (!await src.exists()) return false;
  if (await pathExists(dest)) return false;
  final parent = File(dest).parent;
  if (!await parent.exists()) await parent.create(recursive: true);
  await src.copy(dest);
  return true;
}

/// 新建文本文件。已存在时返回 false，不覆盖。
Future<bool> createTextFile(String path, String content) async {
  final file = File(path);
  if (await file.exists()) return false;
  final parent = file.parent;
  if (!await parent.exists()) await parent.create(recursive: true);
  await file.writeAsString(content, flush: true);
  return true;
}

/// 用系统默认程序打开文件；是目录时用资源管理器打开。
///
/// 注意：Windows 上 `explorer.exe <文件>` 只会打开**所在文件夹**，
/// 想用默认程序打开文件必须走 `start "" "<路径>"`。
Future<bool> openInSystemFileManager(String path) async {
  try {
    if (Platform.isWindows) {
      final isDir = await Directory(path).exists();
      if (isDir) {
        await Process.run('explorer.exe', [path]);
      } else {
        await Process.run('cmd', ['/c', 'start "" "$path"']);
      }
      return true;
    }
    if (Platform.isMacOS) {
      await Process.run('open', [path]);
      return true;
    }
    await Process.run('xdg-open', [path]);
    return true;
  } catch (_) {
    return false;
  }
}

