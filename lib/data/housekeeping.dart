// 后台维护：启动时清理回收站、按设置自动备份、控制备份数量。
import 'backup_service.dart';
import 'io_adapter.dart';
import 'project_storage.dart';
import 'settings_store.dart';
import 'trash_store.dart';

class Housekeeping {
  Housekeeping._();

  /// 启动时跑一次：清回收站 + 按需自动备份。
  static Future<void> runStartup() async {
    final settings = SettingsStore.i.value;
    await TrashStore.pruneEmptyStampDirs(); // 顺手清掉空的时间戳目录
    await pruneTrash(settings.trashDays);
    if (!settings.autoBackup) return;
    if (settings.backupFreq == 'exit') return; // 退出时才备份的，启动时不动
    await autoBackupIfDue();
  }

  /// 删除超过 [days] 天的回收站条目（days <= 0 表示不清理）。
  static Future<int> pruneTrash(int days) async {
    if (days <= 0) return 0;
    final cutoff = DateTime.now().subtract(Duration(days: days));
    var removed = 0;
    for (final item in await TrashStore.list()) {
      if (item.deletedAt.isBefore(cutoff)) {
        await TrashStore.deleteForever(item);
        removed++;
      }
    }
    return removed;
  }

  /// 按频率判断该不该备份：看最新一份备份的时间。
  static Future<String?> autoBackupIfDue() async {
    final settings = SettingsStore.i.value;
    final interval = switch (settings.backupFreq) {
      'hourly' => const Duration(hours: 1),
      'daily' => const Duration(days: 1),
      _ => const Duration(days: 1),
    };

    final latest = await latestBackupTime();
    if (latest != null && DateTime.now().difference(latest) < interval) {
      return null;
    }
    final path = await BackupService.export();
    if (path != null) await pruneBackups(settings.backupKeep);
    return path;
  }

  /// 最新一份备份的时间（没有则 null）。
  static Future<DateTime?> latestBackupTime() async {
    final files = await _backupFiles();
    if (files.isEmpty) return null;
    return files.first.modifiedAt;
  }

  /// 只保留最近 [keep] 份备份，多的删掉。
  static Future<int> pruneBackups(int keep) async {
    if (keep <= 0) return 0;
    final files = await _backupFiles();
    if (files.length <= keep) return 0;
    final dirOfBackups =
        joinPath(await ProjectStorage.dataRoot(), BackupService.backupFolderName);
    var removed = 0;
    for (final row in files.skip(keep)) {
      if (await deletePath(joinPath(dirOfBackups, row.name))) removed++;
    }
    return removed;
  }

  /// 备份目录里的 zip，按时间从新到旧。
  static Future<List<FsEntry>> _backupFiles() async {
    final dir = joinPath(await ProjectStorage.dataRoot(), BackupService.backupFolderName);
    if (!await pathExists(dir)) return const [];
    final rows = [
      for (final row in await listDirectory(dir))
        if (!row.isDirectory &&
            row.name.toLowerCase().endsWith('.zip') &&
            !row.name.endsWith('.tmp'))
          row,
    ];
    rows.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
    return rows;
  }
}