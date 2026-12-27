// 占用空间显示规则：≥1GB 用 GB，≥1MB 用 MB，其余 KB；以及真实目录大小。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/file_system_service.dart';
import 'package:universal_writer/data/io_platform.dart' as io;
import 'package:universal_writer/data/project_storage.dart';
import 'package:universal_writer/data/size_format.dart';

void main() {
  test('formatStorageSize：KB / MB / GB 阈值', () {
    expect(formatStorageSize(0), '0 KB');
    expect(formatStorageSize(512), '0.5 KB');
    expect(formatStorageSize(3 * 1024), '3.0 KB');
    expect(formatStorageSize(320 * 1024), '320 KB');
    expect(formatStorageSize(1024 * 1024 - 1), '1024 KB');
    expect(formatStorageSize(1024 * 1024), '1.0 MB');
    expect(formatStorageSize((1.5 * 1024 * 1024).round()), '1.5 MB');
    expect(formatStorageSize(1024 * 1024 * 1024), '1.0 GB');
    expect(formatStorageSize((2.5 * 1024 * 1024 * 1024).round()), '2.5 GB');
  });

  test('FileSystemService.directorySize：递归统计真实文件夹大小', () async {
    final tempRoot = Directory.systemTemp.createTempSync('uw_size_test_');
    addTearDown(() {
      io.debugRootOverride = null;
      if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
    });
    io.debugRootOverride =
        '${tempRoot.path}${Platform.pathSeparator}UniversalWriter';
    final booksRoot = await ProjectStorage.booksRoot();
    final dir = io.joinPath(booksRoot, '作品A');
    await io.ensureDirectory(io.joinPath(dir, '素材'));
    await io.writeTextFile(io.joinPath(dir, '作品.json'), '{"a":1}');
    await io.writeTextFile(io.joinPath(io.joinPath(dir, '素材'), '资料.txt'), 'hello world');

    final expected = File(io.joinPath(dir, '作品.json')).lengthSync() +
        File(io.joinPath(io.joinPath(dir, '素材'), '资料.txt')).lengthSync();
    expect(await FileSystemService.directorySize(dir), expected);
  });
}
