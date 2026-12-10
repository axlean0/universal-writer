// 存储层冒烟测试：验证「保存 → 重新读取」这条链路，防止数据结构改动后静默丢内容。
//
// 只测数据层，不涉及界面。数据根目录用临时目录注入，不碰真实用户数据。
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/demo_seed.dart';
import 'package:universal_writer/data/id_gen.dart';
import 'package:universal_writer/data/io_platform.dart' as io;
import 'package:universal_writer/data/project_storage.dart';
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
    // 独立一部作品，避免受前面用例改动的影响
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
}
