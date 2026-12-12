// zip 读写与备份恢复的单元测试。
import 'dart:convert';
import 'dart:typed_data';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/backup_service.dart';
import 'package:universal_writer/data/io_platform.dart' as io;
import 'package:universal_writer/data/project_storage.dart';
import 'package:universal_writer/data/zip_reader.dart';
import 'package:universal_writer/data/zip_writer.dart';

void main() {
  group('zip', () {
    test('写进去能读回来，中文文件名不乱码', () {
      final bytes = buildZip([
        ZipEntryData('作品/创作一号/正文.json', utf8.encode('{"a":1}')),
        ZipEntryData('根文件.txt', utf8.encode('hello')),
      ]);
      final entries = readZip(bytes);
      expect(entries.length, 2);

      final txt = entries.firstWhere((e) => e.name == '根文件.txt');
      expect(utf8.decode(txt.bytes), 'hello');
      final json = entries.firstWhere((e) => e.name.endsWith('正文.json'));
      expect(utf8.decode(json.bytes), '{"a":1}');
    });

    test('不是 zip 的数据会抛异常，不会崩', () {
      expect(() => readZip(Uint8List.fromList(utf8.encode('not a zip'))), throwsFormatException);
    });
  });

  group('备份 / 恢复', () {
    late Directory tempRoot;

    setUp(() async {
      tempRoot = Directory.systemTemp.createTempSync('uw_backup_test_');
      io.debugRootOverride =
          '${tempRoot.path}${Platform.pathSeparator}UniversalWriter';
      final booksRoot = await ProjectStorage.booksRoot();
      final dataRoot = await ProjectStorage.dataRoot();
      await io.ensureDirectory(io.joinPath(io.joinPath(booksRoot, '创作一号'), '素材'));
      await io.writeTextFile(
          io.joinPath(io.joinPath(booksRoot, '创作一号'), '正文.json'), '{"v":1}');
      await io.writeTextFile(
          io.joinPath(io.joinPath(io.joinPath(booksRoot, '创作一号'), '素材'), '图.png'),
          'pngdata');
      await io.ensureDirectory(io.joinPath(dataRoot, '素材'));
      await io.writeTextFile(io.joinPath(io.joinPath(dataRoot, '素材'), '全局.pdf'), 'pdf');
      await io.writeTextFile(io.joinPath(dataRoot, '统计.json'), '{"days":[]}');
    });

    tearDown(() {
      io.debugRootOverride = null;
      if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
    });

    test('导出：生成 zip，包含作品、素材、统计', () async {
      final path = await BackupService.export();
      expect(path, isNotNull);
      expect(File(path!).existsSync(), isTrue);

      final entries = readZip(File(path).readAsBytesSync());
      final names = entries.map((e) => e.name).toList();
      expect(names, contains('统计.json'));
      expect(names.any((n) => n.contains('创作一号') && n.endsWith('正文.json')), isTrue);
      expect(names.any((n) => n.contains('创作一号') && n.endsWith('图.png')), isTrue);
      expect(names, contains('素材/全局.pdf'));
    });

    test('恢复：内容能还原，重名不覆盖而是加 (1)', () async {
      final path = await BackupService.export();
      expect(path, isNotNull);

      final booksRoot = await ProjectStorage.booksRoot();
      // 先删掉作品，模拟"新机器恢复"
      await io.deleteDirectory(io.joinPath(booksRoot, '创作一号'));
      expect(Directory(io.joinPath(booksRoot, '创作一号')).existsSync(), isFalse);

      final report = await BackupService.restore(path!);
      expect(report.errors, isEmpty);
      expect(File(io.joinPath(io.joinPath(booksRoot, '创作一号'), '正文.json')).existsSync(), isTrue);

      // 再恢复一次：应生成「创作一号 (1)」，原目录不动
      final again = await BackupService.restore(path);
      expect(again.errors, isEmpty);
      expect(Directory(io.joinPath(booksRoot, '创作一号 (1)')).existsSync(), isTrue);
      expect(File(io.joinPath(io.joinPath(booksRoot, '创作一号'), '正文.json')).readAsStringSync(),
          '{"v":1}');
    });
  });
}


