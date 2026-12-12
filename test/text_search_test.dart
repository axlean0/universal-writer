// 三级搜索与替换的单元测试。
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/text_search.dart';
import 'package:universal_writer/data/word_count.dart';
import 'package:universal_writer/models/editor_models.dart';

EditorBook _book() {
  final c1 = Chapter(
    id: 'c1',
    title: '初遇',
    body: '北境的寒风里，她第一次见到那个人。他在雪里站了很久，衣服上都是霜。',
    order: 0,
  );
  final c2 = Chapter(
    id: 'c2',
    title: '启程',
    body: '黎明时分，他们上路了。北境的雪还没停。',
    order: 1,
  );
  return EditorBook(
    id: 'b1',
    title: '测试书',
    volumes: [
      Volume(id: 'v1', title: '第一卷', order: 0, chapters: [c1]),
      Volume(id: 'v2', title: '第二卷', order: 1, chapters: [c2]),
    ],
  );
}

void main() {
  test('整部作品搜索：命中正文，带上下文片段', () {
    final result = searchBook(_book(), const SearchQuery(text: '北境'));
    expect(result.hits.length, 2);
    final first = result.hits.first;
    expect(first.chapterId, 'c1');
    expect(first.snippet, contains('北境'));
    expect(first.bodyStart, greaterThanOrEqualTo(0));
    // 片段里高亮位置能对上
    expect(
      first.snippet.substring(
          first.snippetMatchStart, first.snippetMatchStart + 2),
      '北境',
    );
  });

  test('命中标题时单独给一条', () {
    final result = searchBook(_book(), const SearchQuery(text: '初遇'));
    final titleHit = result.hits.firstWhere((h) => h.isTitleMatch);
    expect(titleHit.chapterId, 'c1');
    expect(titleHit.snippet, '初遇');
  });

  test('按卷限定范围', () {
    final result = searchBook(
      _book(),
      const SearchQuery(text: '北境', scope: SearchScope.volume, volumeId: 'v2'),
    );
    expect(result.hits.length, 1);
    expect(result.hits.single.chapterId, 'c2');
  });

  test('按章限定范围', () {
    final result = searchBook(
      _book(),
      const SearchQuery(text: '北境', scope: SearchScope.chapter, chapterId: 'c1'),
    );
    expect(result.hits.length, 1);
    expect(result.hits.single.chapterId, 'c1');
  });

  test('同一章命中太多会被截断，并记录被截数量', () {
    final body = List.filled(30, '关键词').join('，');
    final book = EditorBook(id: 'b', title: 'b', volumes: [
      Volume(id: 'v', title: 'v', order: 0, chapters: [
        Chapter(id: 'c', title: 't', body: body, order: 0),
      ]),
    ]);
    final result = searchBook(book, const SearchQuery(text: '关键词'));
    expect(result.hits.length, kMaxHitsPerChapter);
    expect(result.truncated, greaterThan(0));
    expect(result.total, 30);
  });

  test('当前章全部替换：替换干净并更新字数', () {
    final chapter = Chapter(
      id: 'c',
      title: 't',
      body: '小明说：小明知道了。小明走了。',
      order: 0,
    );
    final count = replaceAllInChapter(chapter, '小明', '小红');
    expect(count, 3);
    expect(chapter.body, '小红说：小红知道了。小红走了。');
    expect(chapter.wordCount, countWords(chapter.body));
  });

  test('逐条替换：位置对得上才替换', () {
    final chapter = Chapter(id: 'c', title: 't', body: '北境很冷', order: 0);
    expect(replaceOne(chapter, 0, '北境', '南境'), isTrue);
    expect(chapter.body, '南境很冷');
    // 位置已经不对了，再按旧位置替换应该失败
    expect(replaceOne(chapter, 0, '北境', '西境'), isFalse);
  });

  test('空关键词不产生结果', () {
    expect(searchBook(_book(), const SearchQuery(text: '')).isEmpty, isTrue);
  });

  test('关键词前面有换行时，高亮位置依然正确', () {
    final book = EditorBook(id: 'b', title: 'b', volumes: [
      Volume(id: 'v', title: 'v', order: 0, chapters: [
        Chapter(
          id: 'c',
          title: 't',
          body: '第一行。\n\n第二行有镜子。\n第三行。',
          order: 0,
        ),
      ]),
    ]);
    final result = searchBook(book, const SearchQuery(text: '镜子'));
    final hit = result.hits.single;
    expect(
      hit.snippet.substring(hit.snippetMatchStart, hit.snippetMatchStart + 2),
      '镜子',
      reason: '高亮位置必须正好是关键词',
    );
  });

  test('批量替换勾选的多条：同一章从后往前替换，位置不会串', () {
    final chapter = Chapter(
        id: 'c', title: 't', body: '镜子在第一处，镜子在第二处，镜子在第三处。', order: 0);
    final book = EditorBook(id: 'b', title: 'b', volumes: [
      Volume(id: 'v', title: 'v', order: 0, chapters: [chapter]),
    ]);
    final hits = searchBook(book, const SearchQuery(text: '镜子')).hits;
    expect(hits.length, 3);

    // 只替换第 1 和第 3 处
    final count = replaceHits(book, [hits[0], hits[2]], '镜子', '灯');
    expect(count, 2);
    expect(chapter.body, '灯在第一处，镜子在第二处，灯在第三处。');
  });
}