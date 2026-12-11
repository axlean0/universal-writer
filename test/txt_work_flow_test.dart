// txt 作品的完整链路：打开只解析、保存才物化成文件夹。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/document_store.dart';
import 'package:universal_writer/data/io_platform.dart' as io;
import 'package:universal_writer/data/project_storage.dart';

const _novel = '''
第一章 相遇
北境的寒风里，她第一次见到那个人。

第二章 启程
黎明时分，他们上路了。
''';

void main() {
  late Directory tempRoot;
  late String booksRoot;

  setUp(() async {
    tempRoot = Directory.systemTemp.createTempSync('uw_txtwork_test_');
    io.debugRootOverride = '${tempRoot.path}${Platform.pathSeparator}UniversalWriter';
    booksRoot = await ProjectStorage.booksRoot();
    await io.ensureDirectory(booksRoot);
    await io.writeTextFile(io.joinPath(booksRoot, '测试小说.txt'), _novel);
  });

  tearDown(() async {
    await DocumentStore.i.closeBook();
    io.debugRootOverride = null;
    // Windows 上文件句柄偶尔还没放开，删不掉不算测试失败
    for (var i = 0; i < 3; i++) {
      try {
        if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
        break;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
    }
  });

  test('打开 txt 只解析，不建文件夹', () async {
    final path = io.joinPath(booksRoot, '测试小说.txt');
    await DocumentStore.i.openTxtWork(path, '测试小说');

    final book = DocumentStore.i.bookOrNull;
    expect(book, isNotNull);
    expect(book!.title, '测试小说');
    expect(book.volumes.single.chapters.length, 2);
    expect(book.volumes.single.chapters.first.title, '第一章 相遇');
    expect(book.volumes.single.chapters.first.body, contains('北境的寒风'));

    // 还没修改 → 磁盘上仍然只有一个 txt
    expect(File(path).existsSync(), isTrue);
    expect(Directory(io.joinPath(booksRoot, '测试小说')).existsSync(), isFalse);
  });

  test('保存（改过）后：建同名文件夹、写四个文件、删掉原 txt', () async {
    final path = io.joinPath(booksRoot, '测试小说.txt');
    await DocumentStore.i.openTxtWork(path, '测试小说');

    // 模拟一次正文修改
    DocumentStore.i.bookOrNull!.volumes.single.chapters.first.body = '改过的正文';
    final ok = await DocumentStore.i.saveNow();
    expect(ok, isTrue);

    final dir = io.joinPath(booksRoot, '测试小说');
    expect(Directory(dir).existsSync(), isTrue, reason: '应已升级成文件夹');
    expect(File(path).existsSync(), isFalse, reason: '原 txt 应被取代');
    for (final name in [
      ProjectStorage.fileSkeleton,
      ProjectStorage.fileBody,
      ProjectStorage.fileDrama,
      ProjectStorage.fileCards,
    ]) {
      expect(File(io.joinPath(dir, name)).existsSync(), isTrue, reason: '$name 应存在');
    }

    // 关掉重开，内容还在
    await DocumentStore.i.closeBook();
    await DocumentStore.i.openBook('anything', dir: dir);
    expect(
      DocumentStore.i.bookOrNull!.volumes.single.chapters.first.body,
      '改过的正文',
    );
  });
}
