import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/book_index.dart';
import 'package:universal_writer/data/io_platform.dart' as io;
import 'package:universal_writer/data/project_storage.dart';
import 'package:universal_writer/data/writing_search_index.dart';
import 'package:universal_writer/models/book.dart';

void main() {
  test('书架搜索索引：真实统计作品/正文/大纲/卡片，并能按类型搜到内容', () async {
    final tempRoot = Directory.systemTemp.createTempSync('uw_search_index_test_');
    io.debugRootOverride =
        '${tempRoot.path}${Platform.pathSeparator}UniversalWriter';
    try {
      final root = await ProjectStorage.booksRoot();
      final dir = io.joinPath(root, 'book_001');
      await io.ensureDirectory(dir);
      await io.writeTextFile(
        io.joinPath(dir, '作品.json'),
        jsonEncode({
          'version': 1,
          'id': 'b1',
          'title': '测试书',
          'description': '作品简介里的关键词',
          'group': '玄幻',
          'volumes': [
            {
              'id': 'v1',
              'title': '第一卷',
              'order': 0,
              'chapters': [
                {'id': 'c1', 'title': '第一章 相遇', 'order': 0},
                {'id': 'c2', 'title': '第二章 启程', 'order': 1},
              ],
            },
          ],
        }),
      );
      await io.writeTextFile(
        io.joinPath(dir, '正文.json'),
        jsonEncode({
          'version': 1,
          'chapters': {
            'c1': {'text': '苹果树下，正文关键词。', 'wordCount': 9},
            'c2': {'text': '另一个章节内容', 'wordCount': 8},
          },
        }),
      );
      await io.writeTextFile(
        io.joinPath(dir, '剧作.json'),
        jsonEncode({
          'version': 1,
          'bookOutline': '总纲关键词在这里',
          'volumeOutlines': {'v1': '卷纲关键词在这里'},
          'chapterOutlines': {'c1': '章纲关键词在这里', 'c2': ''},
        }),
      );
      await io.writeTextFile(
        io.joinPath(dir, '卡片.json'),
        jsonEncode({
          'version': 2,
          'cards': [
            {
              'id': 'card_001',
              'kind': 'character',
              'title': '林风',
              'currentTag': '主角',
              'starred': true,
              'versions': [
                {
                  'tag': '主角',
                  'createdAt': '2026-12-10T18:57:27.876870',
                  'fields': {'描述': '卡片关键词在这里'},
                },
              ],
              'chapterRefs': ['c1'],
            },
          ],
        }),
      );
      // 还没升级成文件夹的 txt 也算一部作品，里面的章节也要能搜到
      await io.writeTextFile(
        io.joinPath(root, 'txt作品.txt'),
        '第一章 开始\n这是一段苹果正文。\n第二章 继续\n更多内容',
      );

      final entries = await BookIndex.scan(force: true);
      final index = await WritingSearchIndex.build(entries);

      expect(index.counts[SearchType.work], 2);
      expect(index.counts[SearchType.chapter], 4);
      expect(index.counts[SearchType.outline], 3);
      expect(index.counts[SearchType.card], 1);
      expect(index.counts[SearchType.graph], 0);

      // 作品：书名/简介可检索
      final works = index.items.where((i) => i.type == SearchType.work).toList();
      expect(works.length, 2);
      final work = works.firstWhere((i) => i.bookId == 'b1');
      expect(work.displayTitle, '《测试书》');
      expect(work.matches('作品简介'), isTrue);

      // 正文：章标题 + 正文可检索，带章节/卷 ID
      final folderChapters =
          index.items.where((i) => i.type == SearchType.chapter && i.bookId == 'b1').toList();
      expect(folderChapters.length, 2);
      final c1 = folderChapters.firstWhere((i) => i.chapterId == 'c1');
      expect(c1.title, '第一章 相遇');
      expect(c1.volumeId, 'v1');
      expect(c1.subtitle, '《测试书》 · 第一卷');
      expect(c1.matches('苹果'), isTrue);
      expect(c1.matches('正文关键词'), isTrue);
      // txt 章节没有稳定 ID，按标题定位
      final txtChapters = index.items
          .where((i) => i.type == SearchType.chapter && i.bookId.startsWith('txt:'))
          .toList();
      expect(txtChapters.length, 2);
      expect(txtChapters.first.chapterId, isNull);
      expect(txtChapters.first.chapterTitle, '第一章 开始');
      expect(txtChapters.first.matches('苹果'), isTrue);

      // 大纲：总纲/卷纲/章纲都收，层级和定位字段正确
      final outlines = index.items.where((i) => i.type == SearchType.outline).toList();
      expect(outlines.length, 3);
      expect(
        outlines.any((i) =>
            i.outlineScope == OutlineScope.book && i.matches('总纲关键词')),
        isTrue,
      );
      expect(
        outlines.any((i) =>
            i.outlineScope == OutlineScope.volume &&
            i.volumeId == 'v1' &&
            i.matches('卷纲关键词')),
        isTrue,
      );
      expect(
        outlines.any((i) =>
            i.outlineScope == OutlineScope.chapter &&
            i.chapterId == 'c1' &&
            i.matches('章纲关键词')),
        isTrue,
      );

      // 卡片：标题和当前版本字段可检索
      final cards = index.items.where((i) => i.type == SearchType.card).toList();
      expect(cards.length, 1);
      expect(cards.first.cardId, 'card_001');
      expect(cards.first.title, '林风');
      expect(cards.first.subtitle, '《测试书》 · 角色');
      expect(cards.first.matches('卡片关键词'), isTrue);
    } finally {
      io.debugRootOverride = null;
      BookIndex.invalidate();
      if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
    }
  });
}
