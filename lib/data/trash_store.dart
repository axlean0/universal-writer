// 统一回收站。
//
// 结构：`<数据根>/_回收站/<时间戳>/<原名字>` + 同名 `.uwpath` 小文件记原路径。
//
// 为什么不用「把相对路径编码成文件名」：中文路径 URL 编码后长度会翻三倍，
// 很容易撞上 Windows 的 260 字符上限，改名直接失败（曾经表现为"删除没反应"，
// 回收站里只剩一堆空时间戳目录）。
import '../data/io_adapter.dart';
import 'project_storage.dart';

class TrashRecord {
  final String name;

  /// 回收站里的绝对路径。
  final String trashPath;

  /// 原始相对数据根的路径（用 `/` 分隔）。
  final String relativePath;

  final bool isDirectory;
  final DateTime deletedAt;

  const TrashRecord({
    required this.name,
    required this.trashPath,
    required this.relativePath,
    required this.isDirectory,
    required this.deletedAt,
  });
}

class TrashStore {
  TrashStore._();

  /// 记录原路径的小文件后缀。
  static const sidecarSuffix = '.uwpath';

  static String _stamp(DateTime t) {
    String p(int v, [int n = 2]) => v.toString().padLeft(n, '0');
    return '${p(t.year, 4)}${p(t.month)}${p(t.day)}-${p(t.hour)}${p(t.minute)}${p(t.second)}';
  }

  static DateTime? _parseStamp(String stamp) {
    final match =
        RegExp(r'^(\d{4})(\d{2})(\d{2})-(\d{2})(\d{2})(\d{2})$').firstMatch(stamp);
    if (match == null) return null;
    int at(int i) => int.tryParse(match.group(i) ?? '') ?? 0;
    return DateTime(at(1), at(2), at(3), at(4), at(5), at(6));
  }

  /// 相对数据根的路径，用 / 分隔。
  static String relativeOf(String dataRoot, String path) {
    final sep = separatorOf(dataRoot);
    final r = dataRoot.endsWith(sep) ? dataRoot.substring(0, dataRoot.length - 1) : dataRoot;
    if (path.length <= r.length) return '';
    var rel = path.substring(r.length);
    if (rel.startsWith(sep)) rel = rel.substring(sep.length);
    return rel.split(sep).join('/');
  }

  /// 把文件或目录移进回收站，返回回收站里的路径；失败返回 null。
  static Future<String?> move(String path) async {
    final dataRoot = await ProjectStorage.dataRoot();
    final relative = relativeOf(dataRoot, path);
    if (relative.isEmpty) return null;

    final stampDir = joinPath(await ProjectStorage.trashRoot(), _stamp(DateTime.now()));
    await ensureDirectory(stampDir);

    final name = path.split(separatorOf(path)).last;
    var dest = joinPath(stampDir, name);
    var index = 1;
    // 同一秒删两个同名文件时避免互相覆盖
    while (await pathExists(dest) || await pathExists('$dest$sidecarSuffix')) {
      dest = joinPath(stampDir, '$name ($index)');
      index++;
      if (index > 999) return null;
    }

    final moved = await moveDirectory(path, dest) || await renamePath(path, dest);
    if (!moved) return null;

    await writeTextFile('$dest$sidecarSuffix', relative);
    return dest;
  }

  /// 列出回收站内容。
  static Future<List<TrashRecord>> list() async {
    final root = await ProjectStorage.trashRoot();
    final items = <TrashRecord>[];
    for (final stamp in await listSubDirectories(root)) {
      final stampDir = joinPath(root, stamp);
      final deletedAt = _parseStamp(stamp) ?? DateTime.now();
      for (final row in await listDirectory(stampDir)) {
        if (row.name.endsWith(sidecarSuffix)) continue; // 路径记录文件不算内容
        final trashPath = joinPath(stampDir, row.name);
        final raw = await readTextFile('$trashPath$sidecarSuffix');
        final relative = (raw == null || raw.trim().isEmpty)
            ? row.name // 老数据没有记录文件时，至少还能按名字还原
            : raw.trim();
        items.add(TrashRecord(
          name: row.name,
          trashPath: trashPath,
          relativePath: relative,
          isDirectory: row.isDirectory,
          deletedAt: deletedAt,
        ));
      }
    }
    items.sort((a, b) => b.deletedAt.compareTo(a.deletedAt));
    return items;
  }

  /// 还原到原位置；原位置已有同名对象时返回 false。
  static Future<bool> restore(TrashRecord item) async {
    final dataRoot = await ProjectStorage.dataRoot();
    final sep = separatorOf(dataRoot);
    final target = joinPath(dataRoot, item.relativePath.replaceAll('/', sep));
    if (await pathExists(target)) return false;

    final ok = await moveDirectory(item.trashPath, target) ||
        await renamePath(item.trashPath, target);
    if (!ok) return false;

    await deletePath('${item.trashPath}$sidecarSuffix');
    await _pruneStampDir(item.trashPath);
    return true;
  }

  static Future<bool> deleteForever(TrashRecord item) async {
    final ok = await deletePath(item.trashPath);
    await deletePath('${item.trashPath}$sidecarSuffix');
    await _pruneStampDir(item.trashPath);
    return ok;
  }

  /// 清掉已经空了的时间戳目录（历史遗留或上次删除失败留下的壳）。
  /// 返回清掉的目录数。
  static Future<int> pruneEmptyStampDirs() async {
    final root = await ProjectStorage.trashRoot();
    if (!await pathExists(root)) return 0;
    var removed = 0;
    for (final stamp in await listSubDirectories(root)) {
      final dir = joinPath(root, stamp);
      final rows = await listDirectory(dir);
      // 没有内容文件（只有路径记录小文件也算空）才删
      final hasContent = rows.any((r) => !r.name.endsWith(sidecarSuffix));
      if (!hasContent) {
        if (await deleteDirectory(dir)) removed++;
      }
    }
    return removed;
  }

  static Future<void> clear() async {
    await deleteDirectory(await ProjectStorage.trashRoot());
  }

  static Future<void> _pruneStampDir(String path) async {
    final index = path.lastIndexOf(separatorOf(path));
    if (index <= 0) return;
    final parent = path.substring(0, index);
    if ((await listDirectory(parent)).isEmpty) await deleteDirectory(parent);
  }
}
