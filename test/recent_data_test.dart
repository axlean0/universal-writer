// 「最近」数据源：文件界面取全树最近修改的用户文件；素材记录真实打开时间。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/file_system_service.dart';
import 'package:universal_writer/data/io_platform.dart' as io;
import 'package:universal_writer/data/material_index.dart';
import 'package:universal_writer/data/material_usage_store.dart';
import 'package:universal_writer/data/project_storage.dart';

void main() {
  late Directory tempRoot;
  late String dataRoot;
  late String booksRoot;

  setUp(() async {
    tempRoot = Directory.systemTemp.createTempSync('uw_recent_test_');
    io.debugRootOverride =
        '${tempRoot.path}${Platform.pathSeparator}UniversalWriter';
    dataRoot = await ProjectStorage.dataRoot();
    booksRoot = await ProjectStorage.booksRoot();
    await io.ensureDirectory(booksRoot);
  });

  tearDown(() {
    io.debugRootOverride = null;
    if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
  });

  test('latestModifiedFile：跨文件夹取最新，跳过系统数据文件', () async {
    // 旧文件
    final oldFile = io.joinPath(booksRoot, '旧.txt');
    await io.writeTextFile(oldFile, 'old');
    File(oldFile).setLastModifiedSync(DateTime(2026, 1, 1));

    // 作品里的素材（较新）
    final matDir = io.joinPath(io.joinPath(booksRoot, '作品A'), '素材');
    await io.ensureDirectory(matDir);
    final newFile = io.joinPath(matDir, '新.png');
    await io.writeTextFile(newFile, 'png');
    File(newFile).setLastModifiedSync(DateTime(2026, 6, 1, 12, 0));

    // 系统数据文件（最新，但不应被选中）
    final sysFile = io.joinPath(io.joinPath(booksRoot, '作品A'), '作品.json');
    await io.writeTextFile(sysFile, '{}');
    File(sysFile).setLastModifiedSync(DateTime(2026, 12, 1));

    final latest = await FileSystemService.latestModifiedFile();
    expect(latest, isNotNull);
    expect(latest!.name, '新.png');
    expect(latest.relativePath, '作品A/素材/新.png');
  });

  test('素材使用记录：打开后写入，scan 合并到 lastOpenedAt', () async {
    final global = await MaterialIndex.globalDir();
    await io.ensureDirectory(global);
    final file = io.joinPath(global, '资料.txt');
    await io.writeTextFile(file, 'hi');
    File(file).setLastModifiedSync(DateTime(2026, 5, 1));

    var entries = await MaterialIndex.scan();
    var entry = entries.firstWhere((e) => e.name == '资料.txt');
    expect(entry.lastUsedAt, isNull);
    expect(entry.toItem().lastOpenedAt, DateTime(2026, 5, 1));

    await MaterialUsageStore.recordOpened(file);

    // 记录文件存在，key 是相对数据根、用 / 分隔
    final usageFile = io.joinPath(dataRoot, MaterialUsageStore.fileName);
    expect(File(usageFile).existsSync(), isTrue);
    expect(File(usageFile).readAsStringSync(), contains('素材/资料.txt'));

    final loaded = await MaterialUsageStore.load();
    expect(loaded.containsKey(file), isTrue);

    entries = await MaterialIndex.scan();
    entry = entries.firstWhere((e) => e.name == '资料.txt');
    expect(entry.lastUsedAt, isNotNull);
    expect(entry.toItem().lastOpenedAt.isAfter(DateTime(2026, 5, 1)), isTrue);
  });
}
