// 统计存储的单元测试：每日增量、时长累加、落盘与重读。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/io_platform.dart' as io;
import 'package:universal_writer/data/stats_store.dart';

void main() {
  late Directory tempRoot;

  setUp(() {
    tempRoot = Directory.systemTemp.createTempSync('uw_stats_test_');
    io.debugRootOverride = '${tempRoot.path}${Platform.pathSeparator}UniversalWriter';
    StatsStore.debugReset();
  });

  tearDown(() {
    io.debugRootOverride = null;
    StatsStore.debugReset();
    if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
  });

  test('总字数按增量记账：同一天两次保存累加', () async {
    await StatsStore.recordTotalWords('book_001', 100);
    expect(StatsStore.totalWords, 100);
    expect(StatsStore.wordsOn(DateTime.now()), 100);

    await StatsStore.recordTotalWords('book_001', 150);
    expect(StatsStore.totalWords, 150);
    expect(StatsStore.wordsOn(DateTime.now()), 150, reason: '当天增量应累加');
  });

  test('字数变少时记负数增量，总字数跟着降', () async {
    await StatsStore.recordTotalWords('book_001', 200);
    await StatsStore.recordTotalWords('book_001', 120);
    expect(StatsStore.totalWords, 120);
    expect(StatsStore.wordsOn(DateTime.now()), 120);
  });

  test('写作时长按分钟累加', () async {
    await StatsStore.addMinutes('book_001', 25);
    await StatsStore.addMinutes('book_001', 35);
    expect(StatsStore.totalMinutes, 60);
    expect(StatsStore.minutesOn(DateTime.now()), 60);
  });

  test('多部作品的字数分别记账，总数相加', () async {
    await StatsStore.recordTotalWords('book_001', 100);
    await StatsStore.recordTotalWords('book_002', 300);
    expect(StatsStore.totalWords, 400);
    final byBook = StatsStore.wordsByBook();
    expect(byBook['book_001'], 100);
    expect(byBook['book_002'], 300);
  });

  test('落盘后重新读取：数据还在', () async {
    await StatsStore.recordTotalWords('book_001', 500);
    await StatsStore.addMinutes('book_001', 45);

    final file = File(io.joinPath(io.debugRootOverride!, StatsStore.fileName));
    expect(file.existsSync(), isTrue);

    StatsStore.debugReset(); // 模拟重启：清缓存重读
    expect(StatsStore.totalWords, 0, reason: '清掉缓存后应为空');

    await StatsStore.recordTotalWords('book_001', 500); // 触发加载，增量 0
    expect(StatsStore.totalWords, 500);
    expect(StatsStore.totalMinutes, 45);
    expect(StatsStore.wordsOn(DateTime.now()), 500, reason: '增量 0 不应再记账');
  });

  test('连续创作天数：今天写过就是 1 天', () async {
    expect(StatsStore.streakDays, 0);
    await StatsStore.recordTotalWords('book_001', 10);
    expect(StatsStore.streakDays, greaterThanOrEqualTo(1));
  });

  test('最近 N 天序列长度正确，且末位是今天', () async {
    await StatsStore.recordTotalWords('book_001', 77);
    final days = StatsStore.recentWords(7);
    expect(days.length, 7);
    expect(days.last.value, 77);
    expect(StatsStore.recentMinutes(7).length, 7);
  });

  test('syncTotals 把磁盘上的真实字数补进来（历史为空也能显示）', () async {
    await StatsStore.syncTotals({'book_009': 1234});
    expect(StatsStore.totalWords, 1234);
  });

  test('ensureLoaded：只把磁盘统计读进内存，供书架显示', () async {
    await StatsStore.recordTotalWords('book_001', 500);
    StatsStore.debugReset();
    expect(StatsStore.totalWords, 0);
    await StatsStore.ensureLoaded();
    expect(StatsStore.totalWords, 500);
    expect(StatsStore.wordsOn(DateTime.now()), 500);
    expect(StatsStore.streakDays, greaterThanOrEqualTo(1));
  });

  test('按作品筛选：每日字数/时长、累计与连续都能单算', () async {
    await StatsStore.recordTotalWords('book_001', 100);
    await StatsStore.recordTotalWords('book_002', 300);
    await StatsStore.addMinutes('book_001', 30);
    await StatsStore.addMinutes('book_002', 20);

    expect(StatsStore.wordsOn(DateTime.now()), 400);
    expect(StatsStore.wordsOn(DateTime.now(), bookId: 'book_001'), 100);
    expect(StatsStore.wordsOn(DateTime.now(), bookId: 'book_002'), 300);
    expect(StatsStore.minutesOn(DateTime.now(), bookId: 'book_001'), 30);
    expect(StatsStore.totalWordsFor('book_001'), 100);
    expect(StatsStore.totalMinutesFor('book_002'), 20);
    expect(StatsStore.streakDaysOf(bookId: 'book_002'), greaterThanOrEqualTo(1));
    expect(StatsStore.recentWords(7, bookId: 'book_001').last.value, 100);
    expect(StatsStore.recentMinutes(7, bookId: 'book_001').last.value, 30);

    // 没有记录的作品返回 0，而不是全部
    expect(StatsStore.totalWordsFor('missing'), 0);
    expect(StatsStore.totalMinutesFor('missing'), 0);
    expect(StatsStore.wordsOn(DateTime.now(), bookId: 'missing'), 0);
    expect(StatsStore.streakDaysOf(bookId: 'missing'), 0);
  });

  test('firstRecordDay：取最早有产出的那天，可按作品筛选', () async {
    final file = io.joinPath(io.debugRootOverride!, StatsStore.fileName);
    await io.writeTextFile(
      file,
      '{"version":1,"books":{'
      '"b1":{"totalWords":100,"days":{"2026-11-05":{"words":10,"minutes":0},"2026-12-01":{"words":5,"minutes":3}}},'
      '"b2":{"totalWords":50,"days":{"2026-10-01":{"words":0,"minutes":2}}}'
      '}}',
    );
    StatsStore.debugReset();
    await StatsStore.ensureLoaded();

    expect(StatsStore.firstRecordDay(), DateTime(2026, 10, 1));
    expect(StatsStore.firstRecordDay(bookId: 'b1'), DateTime(2026, 11, 5));
    expect(StatsStore.firstRecordDay(bookId: 'b2'), DateTime(2026, 10, 1));
    expect(StatsStore.firstRecordDay(bookId: 'missing'), isNull);
  });

  test('按小时记录：字数/时长能按当前小时查到，写盘后还在', () async {
    await StatsStore.recordTotalWords('b1', 70);
    await StatsStore.addMinutes('b1', 20);
    final hour = DateTime.now().hour;
    expect(StatsStore.wordsAtHour(DateTime.now(), hour, bookId: 'b1'), 70);
    expect(StatsStore.minutesAtHour(DateTime.now(), hour, bookId: 'b1'), 20);

    final file = io.joinPath(io.debugRootOverride!, StatsStore.fileName);
    expect(File(file).readAsStringSync(), contains('hourWords'));
    expect(File(file).readAsStringSync(), contains('hourMinutes'));

    StatsStore.debugReset();
    await StatsStore.ensureLoaded();
    expect(StatsStore.wordsAtHour(DateTime.now(), hour, bookId: 'b1'), 70);
    expect(StatsStore.minutesAtHour(DateTime.now(), hour, bookId: 'b1'), 20);
  });

  test('老数据没有按小时拆分时，差额补到 0 点（合计仍对得上）', () async {
    final file = io.joinPath(io.debugRootOverride!, StatsStore.fileName);
    final today = StatsStore.dayKey(DateTime.now());
    await io.writeTextFile(
      file,
      '{"version":1,"books":{"b1":{"totalWords":300,"days":{'
      '"$today":{"words":300,"minutes":15}'
      '}}}}',
    );
    StatsStore.debugReset();
    await StatsStore.ensureLoaded();
    expect(StatsStore.wordsAtHour(DateTime.now(), 0, bookId: 'b1'), 300);
    expect(StatsStore.minutesAtHour(DateTime.now(), 0, bookId: 'b1'), 15);
  });
}