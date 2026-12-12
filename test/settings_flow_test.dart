// 设置项生效链路的单元测试：启动页、回收站天数、撤销步数。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/command_stack.dart';
import 'package:universal_writer/data/housekeeping.dart';
import 'package:universal_writer/data/io_platform.dart' as io;
import 'package:universal_writer/data/project_storage.dart';
import 'package:universal_writer/data/settings_store.dart';
import 'package:universal_writer/data/trash_store.dart';

void main() {
  late Directory tempRoot;
  late String dataRoot;

  setUp(() async {
    tempRoot = Directory.systemTemp.createTempSync('uw_setflow_');
    io.debugRootOverride = '${tempRoot.path}${Platform.pathSeparator}UniversalWriter';
    dataRoot = await ProjectStorage.dataRoot();
    await io.ensureDirectory(dataRoot);
    await SettingsStore.i.load();
  });

  tearDown(() {
    io.debugRootOverride = null;
    if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
  });

  test('启动页：存下来之后按它启动（main 里就是这么读的）', () async {
    SettingsStore.i.update((s) => s.startPage = 'files');
    await SettingsStore.i.flush();
    SettingsStore.i.value = AppSettings();
    await SettingsStore.i.load();
    expect(SettingsStore.i.value.startPage, 'files');
  });

  test('回收站天数：改完设置，启动维护真的按它清理', () async {
    final booksRoot = await ProjectStorage.booksRoot();
    await io.ensureDirectory(booksRoot);
    await io.writeTextFile(io.joinPath(booksRoot, '旧稿.txt'), 'x');
    await TrashStore.move(io.joinPath(booksRoot, '旧稿.txt'));

    // 把删除时间改到 10 天前
    final trashRoot = await ProjectStorage.trashRoot();
    final stamp = (await io.listSubDirectories(trashRoot)).first;
    final past = DateTime.now().subtract(const Duration(days: 10));
    String two(int v) => v.toString().padLeft(2, '0');
    final newName =
        '${past.year}${two(past.month)}${two(past.day)}-${two(past.hour)}${two(past.minute)}${two(past.second)}';
    await io.renamePath(io.joinPath(trashRoot, stamp), io.joinPath(trashRoot, newName));

    // 保留 30 天：不该被清
    SettingsStore.i.update((s) => s.trashDays = 30);
    await Housekeeping.runStartup();
    expect(await TrashStore.list(), isNotEmpty);

    // 改成保留 3 天：应该被清掉
    SettingsStore.i.update((s) => s.trashDays = 3);
    await Housekeeping.runStartup();
    expect(await TrashStore.list(), isEmpty);
  });

  test('历史保留条数：改完立即影响撤销栈上限（不用重启）', () {
    SettingsStore.i.update((s) => s.undoLimit = 7);
    final stack = CommandStack();
    expect(stack.maxDepth, 10, reason: '下限是 10');
    SettingsStore.i.update((s) => s.undoLimit = 120);
    expect(stack.maxDepth, 120);
  });

  test('换数据位置：整棵树能复制过去，备份包不搬', () async {
    final booksRoot = await ProjectStorage.booksRoot();
    await io.ensureDirectory(io.joinPath(booksRoot, '创作一号'));
    await io.writeTextFile(io.joinPath(io.joinPath(booksRoot, '创作一号'), '正文.json'), '{"a":1}');
    final backupDir = io.joinPath(dataRoot, '备份');
    await io.ensureDirectory(backupDir);
    await io.writeBinaryFile(io.joinPath(backupDir, 'old.zip'), [1, 2, 3]);

    final target = '${tempRoot.path}${Platform.pathSeparator}新位置';
    final copied = await io.copyDirectoryTree(dataRoot, target);

    expect(copied, greaterThanOrEqualTo(1));
    expect(
      File('$target${Platform.pathSeparator}作品${Platform.pathSeparator}创作一号${Platform.pathSeparator}正文.json')
          .existsSync(),
      isTrue,
    );
    expect(
      File('$target${Platform.pathSeparator}备份${Platform.pathSeparator}old.zip').existsSync(),
      isFalse,
      reason: '备份包不该被搬过去',
    );
  });
}