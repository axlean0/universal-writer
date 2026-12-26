// 封面的存、读、删。
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/cover_service.dart';
import 'package:universal_writer/data/io_platform.dart' as io;

void main() {
  late Directory tempRoot;

  setUp(() {
    tempRoot = Directory.systemTemp.createTempSync('uw_cover_test_');
    io.debugRootOverride =
        '${tempRoot.path}${Platform.pathSeparator}UniversalWriter';
  });

  tearDown(() {
    io.debugRootOverride = null;
    if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
  });

  test('保存封面后能读回，路径固定在作品文件夹下的 封面.png', () async {
    final dir = '${tempRoot.path}${Platform.pathSeparator}书';
    await io.ensureDirectory(dir);
    final bytes = Uint8List.fromList([1, 2, 3, 4]);

    expect(await CoverService.save(dir, bytes), isTrue);
    expect(CoverService.coverPath(dir), endsWith('封面.png'));
    expect(await CoverService.load(dir), bytes);

    expect(await CoverService.remove(dir), isTrue);
    expect(await CoverService.load(dir), isNull);
  });

  test('没有封面时读取返回 null', () async {
    final dir = '${tempRoot.path}${Platform.pathSeparator}空书';
    expect(await CoverService.load(dir), isNull);
  });
}
