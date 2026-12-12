// 后台维护的单元测试：回收站过期清理、备份保留份数。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/backup_service.dart';
import 'package:universal_writer/data/housekeeping.dart';
import 'package:universal_writer/data/io_platform.dart' as io;
import 'package:universal_writer/data/project_storage.dart';
import 'package:universal_writer/data/trash_store.dart';

void main() {
  late Directory tempRoot;
  late String dataRoot;

  setUp(() async {
    tempRoot = Directory.systemTemp.createTempSync('uw_house_test_');
    io.debugRootOverride =
        '${tempRoot.path}${Platform.pathSeparator}UniversalWriter';
    dataRoot = await ProjectStorage.dataRoot();
    await io.ensureDirectory(dataRoot);
  });

  tearDown(() {
    io.debugRootOverride = null;
    if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
  });

  test('回收站：超过保留天数的会被清掉，新的留着', () async {
    final booksRoot = await ProjectStorage.booksRoot();
    await io.ensureDirectory(booksRoot);
    // 造两个文件，删进回收站
    await io.writeTextFile(io.joinPath(booksRoot, '旧.txt'), 'old');
    await io.writeTextFile(io.joinPath(booksRoot, '新.txt'), 'new');
    await TrashStore.move(io.joinPath(booksRoot, '旧.txt'));
    expect((await TrashStore.list()).length, 1);

    // 把回收站里那条的删除时间改到 40 天前（改时间戳目录名最省事）
    final trashRoot = await ProjectStorage.trashRoot();
    final stamps = await io.listSubDirectories(trashRoot);
    final oldStamp = DateTime.now().subtract(const Duration(days: 40));
    String two(int v) => v.toString().padLeft(2, '0');
    final newName =
        '${oldStamp.year}${two(oldStamp.month)}${two(oldStamp.day)}-${two(oldStamp.hour)}${two(oldStamp.minute)}${two(oldStamp.second)}';
    await io.renamePath(io.joinPath(trashRoot, stamps.first), io.joinPath(trashRoot, newName));

    final listed = await TrashStore.list();
    expect(listed.first.deletedAt.isBefore(DateTime.now().subtract(const Duration(days: 30))), isTrue);

    final removed = await Housekeeping.pruneTrash(30);
    expect(removed, 1);
    expect((await TrashStore.list()), isEmpty);
  });

  test('回收站：保留天数为 0 时不清', () async {
    expect(await Housekeeping.pruneTrash(0), 0);
  });

  test('备份保留份数：只留最新的 N 份', () async {
    final booksRoot = await ProjectStorage.booksRoot();
    await io.ensureDirectory(booksRoot);
    await io.writeTextFile(io.joinPath(booksRoot, '正文.json'), '{"a":1}');

    // 造 5 份备份（直接放 zip 文件，内容不关心）
    final backupDir = io.joinPath(dataRoot, BackupService.backupFolderName);
    await io.ensureDirectory(backupDir);
    for (var i = 0; i < 5; i++) {
      final path = io.joinPath(backupDir, 'UniversalWriter-备份-2026010${i + 1}-000000.zip');
      await io.writeBinaryFile(path, [1, 2, 3]);
      // 让修改时间有先后
      await Future<void>.delayed(const Duration(milliseconds: 15));
    }

    final removed = await Housekeeping.pruneBackups(3);
    expect(removed, 2);
    final left = Directory(backupDir)
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.zip'))
        .length;
    expect(left, 3);
  });
}
