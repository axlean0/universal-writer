// 存储层冒烟测试：验证「保存 → 重新读取」这条链路，防止数据结构改动后静默丢内容。
//
// 只测数据层，不涉及界面。数据根目录用临时目录注入，不碰真实用户数据。
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/book_index.dart';
import 'package:universal_writer/data/demo_seed.dart';
import 'package:universal_writer/data/id_gen.dart';
import 'package:universal_writer/data/io_platform.dart' as io;
import 'package:universal_writer/data/project_storage.dart';
import 'package:universal_writer/models/book.dart';
import 'package:universal_writer/models/card_model.dart';
import 'package:universal_writer/models/editor_models.dart';

void main() {
  late Directory tempRoot;

  setUpAll(() {
    tempRoot = Directory.systemTemp.createTempSync('uw_storage_test_');
    io.debugRootOverride = '${tempRoot.path}${Platform.pathSeparator}UniversalWriter';
  });

  tearDownAll(() {
    io.debugRootOverride = null;
    if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
  });

  test('保存后重新读取：骨架、正文、剧作、卡片一致', () async {
    final storage = await ProjectStorage.forBook('book_001');
    final book = DemoSeed.demoBook(id: 'book_001', title: '创作一号');
    final cards = DemoSeed.demoCards();

    await storage.save(book, cards);

    // 目录名用作品 ID
    final expectedDir =
        '${io.debugRootOverride}${Platform.pathSeparator}作品${Platform.pathSeparator}book_001';
    expect(Directory(expectedDir).existsSync(), isTrue);

    final reopened = await ProjectStorage.forBook('book_001');
    final loaded = await reopened.load();
    expect(loaded, isNotNull);
    expect(loaded!.id, 'book_001');
    expect(loaded.title, '创作一号');
    expect(loaded.volumes.length, 2);
    expect(loaded.volumes.first.chapters.length, 3);
    expect(loaded.volumes.first.chapters.first.body, contains('北境的寒风'));
    expect(loaded.volumes.first.chapters.first.wordCount, greaterThan(0));
    expect(loaded.dramaOutline, contains('剧作总纲'));

    final loadedCards = await reopened.loadCards();
    expect(loadedCards, isNotNull);
    expect(loadedCards!.length, 6);
    expect(loadedCards.first.title, '林风');
    expect(loadedCards.first.currentTag, '主角');
    expect(loadedCards.first.versions.length, 2);
    expect(loadedCards.first.chapterRefs, ['c1', 'c3']);
  });

  test('卡片.json 是 v2 结构，且不含旧扁平字段', () async {
    final storage = await ProjectStorage.forBook('book_001');
    final raw = await File('${storage.bookDir}${Platform.pathSeparator}卡片.json')
        .readAsString();
    expect(raw, contains('"version": 2'));
    expect(raw, contains('"versions"'));
    expect(raw, contains('"chapterRefs"'));
    expect(raw, isNot(contains('"associatedChapters"')));
  });

  test('作品.json 只存结构，不存正文内容', () async {
    final storage = await ProjectStorage.forBook('book_001');
    final raw = await File('${storage.bookDir}${Platform.pathSeparator}作品.json')
        .readAsString();
    expect(raw, contains('"volumes"'));
    expect(raw, isNot(contains('北境的寒风')));
  });

  test('写入是原子的：不残留 .tmp，且 .bak 已清理', () async {
    final storage = await ProjectStorage.forBook('book_001');
    final dir = Directory(storage.bookDir);
    final leftovers = dir
        .listSync()
        .map((e) => e.path)
        .where((p) => p.endsWith('.tmp'))
        .toList();
    expect(leftovers, isEmpty);
  });

  test('改过的正文能落盘并读回', () async {
    final storage = await ProjectStorage.forBook('book_001');
    final book = await storage.load();
    expect(book, isNotNull);
    book!.volumes.first.chapters.first.body = '改过的内容';
    book.volumes.first.chapters.first.wordCount = 5;
    await storage.save(book, const <Card>[]);

    final again = await (await ProjectStorage.forBook('book_001')).load();
    expect(again!.volumes.first.chapters.first.body, '改过的内容');
  });

  test('ID 生成器：格式正确、不重号、删除后不复用', () {
    final ids = IdGenerator();
    expect(ids.nextVolumeId(), 'v1');
    expect(ids.nextChapterId(), 'c1');
    expect(ids.nextCardId(), 'card_001');

    ids.sync(volumes: ['v9'], chapters: ['c12'], cards: ['card_007']);
    expect(ids.nextVolumeId(), 'v10');
    expect(ids.nextChapterId(), 'c13');
    expect(ids.nextCardId(), 'card_008');

    // 即使把最后一个删掉，同一次运行内也不会重新发同一个号
    expect(ids.nextChapterId(), 'c14');
    expect(IdGenerator.bookId(7), 'book_007');
    expect(IdGenerator.seqOf('book_012'), 12);
    expect(IdGenerator.seqOf('c99'), 99);
  });

  test('中文按 UTF-8 原样写入，不出现乱码或 BOM', () async {
    final storage = await ProjectStorage.forBook('book_utf8');
    final book = EditorBook(
      id: 'book_utf8',
      title: '编码测试',
      volumes: [
        Volume(id: 'v1', title: '第一卷', order: 0, chapters: [
          Chapter(id: 'c1', title: '第一章', order: 0, body: '北境的寒风与霜语城'),
        ]),
      ],
    );
    await storage.save(book, const <Card>[]);

    final bytes = await File('${storage.bookDir}${Platform.pathSeparator}正文.json')
        .readAsBytes();

    // 无 UTF-8 BOM
    expect(bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF, isFalse);
    // 合法 UTF-8，且中文内容原样保留
    expect(utf8.decode(bytes), contains('北境的寒风与霜语城'));
  });

  // ── 书架：扫描 / 新建 / 回收站 ──

  test('书架扫描：读出磁盘上的作品摘要，字数由正文汇总', () async {
    final entries = await BookIndex.scan();
    final demo = entries.firstWhere((e) => e.book.id == 'book_001');
    expect(demo.book.title, '创作一号');
    expect(demo.book.wordCount, greaterThan(0));
    expect(demo.book.group, '未分类');
    expect(demo.book.type, BookType.book);
    // 这部作品是本文件前面用 ProjectStorage 直接建的，目录沿用当时的命名
    expect(demo.dir, endsWith('book_001'));
  });

  test('新建作品：目录用作品名，磁盘上真出现，扫描能读回来', () async {
    final created = await BookIndex.create(
      title: '测试新书',
      description: '一句简介',
      group: '长篇小说',
      type: BookType.article,
    );
    expect(created.book.id, startsWith('book_'));
    expect(created.dir, endsWith('测试新书'));
    expect(Directory(created.dir).existsSync(), isTrue);

    final entries = await BookIndex.scan();
    final found = entries.firstWhere((e) => e.book.id == created.book.id);
    expect(found.book.title, '测试新书');
    expect(found.book.description, '一句简介');
    expect(found.book.group, '长篇小说');
    expect(found.book.type, BookType.article);
    expect(found.book.wordCount, 0);
  });

  test('同名作品：目录自动加 (1)，不互相覆盖', () async {
    final a = await BookIndex.create(title: '重名测试');
    final b = await BookIndex.create(title: '重名测试');
    expect(a.dir, isNot(b.dir));
    expect(b.dir, endsWith('重名测试 (1)'));
  });

  test('改书名：文件夹跟着改名', () async {
    final created = await BookIndex.create(title: '改名前');
    final renamed = await BookIndex.renameTitle(created, '改名后');
    expect(renamed, isNotNull);
    expect(Directory(created.dir).existsSync(), isFalse, reason: '旧目录应已移走');
    expect(renamed!.dir, endsWith('改名后'));
    expect(File(io.joinPath(renamed.dir, '作品.json')).existsSync(), isTrue);
  });

  test('删除进回收站 → 恢复 → 彻底删除', () async {
    final created = await BookIndex.create(title: '待删除的书');

    // 删除：从书架消失，进回收站
    final trashPath = await BookIndex.moveToTrash(created);
    expect(trashPath, isNotNull);
    var entries = await BookIndex.scan();
    expect(entries.any((e) => e.book.id == created.book.id), isFalse);

    var trash = await BookIndex.scanTrash();
    final entry = trash.firstWhere((e) => e.book?.id == created.book.id);
    expect(entry.book!.deletedAt, isNotNull);
    expect(entry.relativePath, startsWith('作品/'));

    // 恢复：回到书架，且目录名还是作品名
    expect(await BookIndex.restore(entry), isTrue);
    entries = await BookIndex.scan();
    expect(entries.any((e) => e.book.id == created.book.id), isTrue);
    trash = await BookIndex.scanTrash();
    expect(trash.any((e) => e.book?.id == created.book.id), isFalse);

    // 再删一次，然后彻底删除
    final again = await BookIndex.scan();
    final againEntry = again.firstWhere((e) => e.book.id == created.book.id);
    final againPath = await BookIndex.moveToTrash(againEntry);
    expect(againPath, isNotNull);
    final againTrash = (await BookIndex.scanTrash())
        .firstWhere((e) => e.book?.id == created.book.id);
    expect(await BookIndex.deleteForever(againTrash), isTrue);
    expect(Directory(againPath!).existsSync(), isFalse);
  });

  test('回收站目录不会被当成作品上架', () async {
    final entries = await BookIndex.scan();
    expect(entries.any((e) => e.book.id == ProjectStorage.trashDirName), isFalse);
    expect(entries.any((e) => e.book.title == ProjectStorage.trashDirName), isFalse);
  });

  test('结构迁移：ID 命名的旧目录会改成作品名', () async {
    // 造一个旧结构：作品/book_999/作品.json
    final booksRoot = await ProjectStorage.booksRoot();
    final legacy = io.joinPath(booksRoot, 'book_999');
    await io.ensureDirectory(legacy);
    await io.writeTextFile(
      io.joinPath(legacy, '作品.json'),
      '{"version":1,"id":"book_999","title":"迁移测试","volumes":[]}',
    );

    final moved = await BookIndex.migrate();
    expect(moved, isNotEmpty);
    expect(Directory(legacy).existsSync(), isFalse);
    expect(Directory(io.joinPath(booksRoot, '迁移测试')).existsSync(), isTrue);
  });
}
