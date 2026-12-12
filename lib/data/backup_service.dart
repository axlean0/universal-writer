// 备份与恢复：把整个数据目录打包成一个标准 zip，也能从备份还原。
//
// 备份包内容（都是明文，用资源管理器就能解开看）：
//   作品/<作品名>/作品.json / 正文.json / 剧作.json / 卡片.json / 素材/...
//   素材/...            ← 全局素材
//   统计.json
//
// 不备份回收站（那是临时中转站）。
import 'io_adapter.dart';
import 'project_storage.dart';
import 'zip_reader.dart';
import 'zip_writer.dart';

class RestoreReport {
  int works = 0;
  int files = 0;
  int skipped = 0;
  final List<String> errors = [];

  String get summary {
    if (errors.isNotEmpty) return '恢复完成（有 ${errors.length} 个文件失败）';
    return '恢复了 $works 部作品、共 $files 个文件';
  }
}

class BackupService {
  BackupService._();

  static const backupFolderName = '备份';

  /// 导出备份，返回生成的 zip 路径；失败返回 null。
  static Future<String?> export() async {
    try {
      final dataRoot = await ProjectStorage.dataRoot();
      final entries = <ZipEntryData>[];

      // 作品目录（含各作品的素材）
      final booksRoot = await ProjectStorage.booksRoot();
      for (final name in await listSubDirectories(booksRoot)) {
        await _collect(dataRoot, '作品/$name', entries);
      }

      // 作品根目录下还没升级的 txt（它们也是作品）
      for (final row in await listDirectory(booksRoot)) {
        if (row.isDirectory) continue;
        if (row.name.endsWith('.tmp') || row.name.endsWith('.bak')) continue;
        final bytes = await readBinaryFile(joinPath(booksRoot, row.name));
        if (bytes != null) entries.add(ZipEntryData('作品/${row.name}', bytes));
      }

      // 全局素材
      final materialRoot = joinPath(dataRoot, '素材');
      if (await pathExists(materialRoot)) {
        await _collect(dataRoot, '素材', entries);
      }

      // 统计
      final statsPath = joinPath(dataRoot, '统计.json');
      final stats = await readBinaryFile(statsPath);
      if (stats != null) entries.add(ZipEntryData('统计.json', stats));

      if (entries.isEmpty) return null;

      final bytes = buildZip(entries);
      final now = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      final stamp =
          '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}${two(now.second)}';
      final dir = joinPath(dataRoot, backupFolderName);
      await ensureDirectory(dir);
      final target = joinPath(dir, 'UniversalWriter-备份-$stamp.zip');
      final ok = await writeBinaryFile(target, bytes);
      return ok ? target : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _collect(
      String dataRoot, String relativeDir, List<ZipEntryData> out) async {
    final dir = joinPath(dataRoot, relativeDir.replaceAll('/', separatorOf(dataRoot)));
    for (final row in await listDirectory(dir)) {
      final childRelative = '$relativeDir/${row.name}';
      if (row.isDirectory) {
        await _collect(dataRoot, childRelative, out);
      } else {
        if (row.name.endsWith('.tmp') || row.name.endsWith('.bak')) continue;
        final bytes = await readBinaryFile(joinPath(dir, row.name));
        if (bytes != null) out.add(ZipEntryData(childRelative, bytes));
      }
    }
  }

  /// 从备份包恢复。已存在的作品会被改名成「名字 (1)」，不覆盖现有数据。
  static Future<RestoreReport> restore(String zipPath) async {
    final report = RestoreReport();
    final raw = await readBinaryFile(zipPath);
    if (raw == null) {
      report.errors.add('读不出备份包');
      return report;
    }

    List<ZipArchiveEntry> entries;
    try {
      entries = readZip(raw);
    } catch (e) {
      report.errors.add('备份包解析失败：$e');
      return report;
    }

    final dataRoot = await ProjectStorage.dataRoot();
    final booksRoot = await ProjectStorage.booksRoot();
    final sep = separatorOf(dataRoot);

    // 作品重名时整棵子树换个名字，绝不覆盖现有作品
    final resolvedWorks = <String, String>{};
    Future<String> resolveWork(String work) async {
      final cached = resolvedWorks[work];
      if (cached != null) return cached;
      var candidate = work;
      var index = 1;
      while (await pathExists(joinPath(booksRoot, candidate))) {
        candidate = '$work ($index)';
        index++;
        if (index > 999) break;
      }
      resolvedWorks[work] = candidate;
      return candidate;
    }

    // 同名文件（例如全局素材、统计.json）换个名字，避免覆盖
    Future<String> resolveFile(String target) async {
      if (!await pathExists(target)) return target;
      final dot = target.lastIndexOf('.');
      final base = dot > 0 ? target.substring(0, dot) : target;
      final ext = dot > 0 ? target.substring(dot) : '';
      var index = 1;
      while (true) {
        final candidate = '$base ($index)$ext';
        if (!await pathExists(candidate)) return candidate;
        index++;
        if (index > 999) return '$base ($index)$ext';
      }
    }

    for (final entry in entries) {
      final name = entry.name;
      if (!(name.startsWith('作品/') || name.startsWith('素材/') || name == '统计.json')) {
        report.skipped++;
        continue;
      }

      String target;
      if (name == '统计.json') {
        target = await resolveFile(joinPath(dataRoot, name));
      } else {
        final parts = name.split('/');
        if (parts.first == '作品' && parts.length >= 3) {
          final work = await resolveWork(parts[1]);
          final rest = parts.skip(2).join(sep);
          target = joinPath(joinPath(joinPath(booksRoot, work), ''), rest);
        } else {
          target = await resolveFile(joinPath(dataRoot, name.replaceAll('/', sep)));
        }
      }

      final written = await writeBinaryFile(target, entry.bytes);
      if (written) {
        report.files++;
      } else {
        report.errors.add(name);
      }
    }
    report.works = resolvedWorks.length;
    return report;
  }
}
