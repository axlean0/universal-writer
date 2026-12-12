// 设置持久化的单元测试。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/io_platform.dart' as io;
import 'package:universal_writer/data/settings_store.dart';

void main() {
  late Directory tempRoot;

  setUp(() async {
    tempRoot = Directory.systemTemp.createTempSync('uw_settings_test_');
    io.debugRootOverride =
        '${tempRoot.path}${Platform.pathSeparator}UniversalWriter';
    await SettingsStore.i.load();
  });

  tearDown(() async {
    io.debugRootOverride = null;
    if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
  });

  test('默认值合理', () {
    final s = SettingsStore.i.value;
    expect(s.fontFamily, 'SimHei');
    expect(s.fontSize, 18);
    expect(s.lineHeight, 1.6);
    expect(s.autoSave, isTrue);
    expect(s.undoLimit, 50);
    expect(s.theme, AppThemeMode.light);
    expect(s.startPage, 'writing');
  });

  test('改完设置会落盘，重新加载还在', () async {
    SettingsStore.i.update((s) {
      s.fontSize = 22;
      s.lineHeight = 2.0;
      s.pageWidth = 900;
      s.fontFamily = 'SimSun';
      s.theme = AppThemeMode.eyeCare;
      s.startPage = 'files';
      s.undoLimit = 80;
    });
    await SettingsStore.i.flush();

    final path = io.joinPath(await _dataRoot(), '设置.json');
    expect(File(path).existsSync(), isTrue, reason: '设置.json 应已写出');

    // 模拟重启：清空内存再读
    SettingsStore.i.value = AppSettings();
    await SettingsStore.i.load();
    final s = SettingsStore.i.value;
    expect(s.fontSize, 22);
    expect(s.lineHeight, 2.0);
    expect(s.pageWidth, 900);
    expect(s.fontFamily, 'SimSun');
    expect(s.theme, AppThemeMode.eyeCare);
    expect(s.startPage, 'files');
    expect(s.undoLimit, 80);
  });

  test('设置文件坏了也能启动，用默认值兜底', () async {
    final path = io.joinPath(await _dataRoot(), '设置.json');
    await io.writeTextFile(path, '这不是 json');
    await SettingsStore.i.load();
    expect(SettingsStore.i.value.fontSize, 18);
  });
}

Future<String> _dataRoot() async {
  final root = io.debugRootOverride!;
  await io.ensureDirectory(root);
  return root;
}
