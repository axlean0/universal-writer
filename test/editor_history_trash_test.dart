// 编辑历史 + 编辑器回收站的数据层测试。
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/editor_repository.dart';
import 'package:universal_writer/data/editor_trash.dart';
import 'package:universal_writer/data/history_store.dart';
import 'package:universal_writer/data/document_store.dart';
import 'package:universal_writer/data/io_platform.dart' as io;
import 'package:universal_writer/data/project_storage.dart';
import 'package:universal_writer/models/card_model.dart';
import 'package:universal_writer/models/editor_models.dart';

EditorBook _sampleBook({String title2 = '第二章', String body1 = '开头的正文'}) {
  return EditorBook(
    id: 'b1',
    title: '测试书',
    volumes: [
      Volume(id: 'v1', title: '第一卷', order: 0, chapters: [
        Chapter(id: 'c1', title: '第一章', body: body1, order: 0, wordCount: 4),
        Chapter(id: 'c2', title: title2, body: '第二章正文', order: 1, wordCount: 5),
      ]),
    ],
  );
}

void main() {
  group('历史：快照差分', () {
    test('改正文 / 改章名 / 增删章节与卡片都能识别出来', () {
      final before = BookSnapshot.of(_sampleBook(), const []);
      final after = BookSnapshot.of(
        EditorBook(
          id: 'b1',
          title: '测试书',
          volumes: [
            Volume(id: 'v1', title: '第一卷', order: 0, chapters: [
              Chapter(id: 'c1', title: '第一章', body: '改过的正文', order: 0, wordCount: 5),
              Chapter(id: 'c3', title: '第三章', body: '新的', order: 1, wordCount: 2),
            ]),
          ],
        ),
        [
          Card(
            id: 'card1',
            title: '人物卡',
            kind: CardType.character,
            currentTag: 'v1',
            versions: const [],
          ),
        ],
      );

      final entries = before.diffTo(after, DateTime(2026, 1, 1, 10));
      final types = entries.map((e) => e.type).toList();
      expect(types, contains('body'));
      expect(types, contains('structure'));
      // c2 被删了
      expect(entries.any((e) => e.detail.contains('删除章节「第二章」')), isTrue);
      // c3 是新增
      expect(entries.any((e) => e.detail.contains('新增章节「第三章」')), isTrue);
      // 卡片新增
      expect(entries.any((e) => e.detail.contains('新增卡片「人物卡」')), isTrue);
    });

    test('改章名单独一条 title', () {
      final before = BookSnapshot.of(_sampleBook(), const []);
      final after = BookSnapshot.of(_sampleBook(title2: '第二章·改名'), const []);
      final entries = before.diffTo(after, DateTime(2026, 1, 1));
      final titleEntry = entries.firstWhere((e) => e.type == 'title');
      expect(titleEntry.detail, contains('第二章·改名'));
    });
  });

  group('历史：存储', () {
    late Directory tempRoot;
    setUp(() {
      tempRoot = Directory.systemTemp.createTempSync('uw_hist_test_');
      io.debugRootOverride =
          '${tempRoot.path}${Platform.pathSeparator}UniversalWriter';
    });
    tearDown(() {
      io.debugRootOverride = null;
      if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
    });

    test('追加后按时间倒序读出，最多保留 200 条', () async {
      final dir = '${tempRoot.path}/book';
      await io.ensureDirectory(dir);
      final entries = [
        for (var i = 0; i < 250; i++)
          HistoryEntry(
            type: 'body',
            chapterTitle: '章$i',
            detail: '',
            wordCount: i,
            at: DateTime(2026, 1, 1).add(Duration(minutes: i)),
          ),
      ];
      await HistoryStore.append(dir, entries);

      final loaded = await HistoryStore.load(dir);
      expect(loaded.length, 200);
      // 最新的在最前
      expect(loaded.first.chapterTitle, '章249');
      expect(loaded.last.chapterTitle, '章50');
    });
  });

  group('编辑器回收站', () {
    test('章节 / 卷 序列化往返不丢字段', () {
      final chapter = Chapter(
          id: 'c1', title: '第一章', body: '正文', dramaOutline: '大纲', order: 2, wordCount: 3);
      final back = chapterFromJson(chapterToJson(chapter));
      expect(back.id, 'c1');
      expect(back.title, '第一章');
      expect(back.body, '正文');
      expect(back.dramaOutline, '大纲');
      expect(back.wordCount, 3);

      final volume = Volume(id: 'v1', title: '第一卷', order: 0, dramaOutline: '卷纲', chapters: [chapter]);
      final vBack = volumeFromJson(volumeToJson(volume));
      expect(vBack.title, '第一卷');
      expect(vBack.chapters.single.title, '第一章');
    });

    test('删除章节会留底，恢复时能回到原卷原位置', () async {
      final tempRoot = Directory.systemTemp.createTempSync('uw_trash_test_');
      io.debugRootOverride =
          '${tempRoot.path}${Platform.pathSeparator}UniversalWriter';

      final booksRoot = await ProjectStorage.booksRoot();
      await io.ensureDirectory(booksRoot);
      final dir = io.joinPath(booksRoot, '测试书');
      await io.ensureDirectory(dir);
      await io.writeTextFile(
        io.joinPath(dir, '作品.json'),
        jsonEncode({
          'version': 1,
          'id': 'b1',
          'title': '测试书',
          'volumes': [
            {
              'id': 'v1',
              'title': '第一卷',
              'order': 0,
              'chapters': [
                {'id': 'c1', 'title': '第一章', 'order': 0},
                {'id': 'c2', 'title': '第二章', 'order': 1},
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
            'c1': {'text': '第一章正文', 'wordCount': 5},
            'c2': {'text': '第二章正文', 'wordCount': 5},
          },
        }),
      );

      // 打开作品
      final store = EditorRepository.i;
      await DocumentStore.i.openBook('b1', dir: dir);

      // 删除第二章
      store.deleteChapter('c2');
      expect(store.chapterById('c2'), isNull);

      // 等留底写入（unawaited）
      await Future<void>.delayed(const Duration(milliseconds: 150));
      final trash = await EditorTrashStore.load(dir);
      expect(trash.length, 1);
      expect(trash.single.kind, 'chapter');
      expect(trash.single.name, '第二章');

      // 恢复
      final ok = store.restoreTrashItem(trash.single);
      expect(ok, isTrue);
      expect(store.chapterById('c2')?.title, '第二章');
      // 回到原来的位置（第一卷第二位）
      final volume = DocumentStore.i.book.volumes.first;
      expect(volume.chapters[1].id, 'c2');

      io.debugRootOverride = null;
      if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
    });
  });
}
