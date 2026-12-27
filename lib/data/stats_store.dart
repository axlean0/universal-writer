// 写作统计的落盘：`<文档>/UniversalWriter/统计.json`。
//
// 为什么需要它：字数总量能从磁盘算出来，但「每天写了多少」「累计写了多久」
// 是历史量，不算不出来的，必须边写边记。
//
// 结构（独立文件，不动作品目录里的四个文件）：
// {
//   "version": 1,
//   "books": {
//     "book_001": {
//       "totalWords": 4210,                 // 最近一次已知的总字数，用来算增量
//       "days": { "2026-12-11": { "words": 120, "minutes": 25 } }
//     }
//   }
// }
import 'dart:convert';

import 'io_adapter.dart';

class DayRecord {
  int words;
  int minutes;

  /// 按小时拆分的字数/时长（0~23 点），供「日」视图画按小时的折线。
  /// 老数据没有这一层，查询时返回 0。
  final Map<int, int> hourWords;
  final Map<int, int> hourMinutes;

  DayRecord({
    this.words = 0,
    this.minutes = 0,
    Map<int, int>? hourWords,
    Map<int, int>? hourMinutes,
  })  : hourWords = hourWords ?? <int, int>{},
        hourMinutes = hourMinutes ?? <int, int>{};
}

class BookRecord {
  /// 上一次记录时的总字数（用来算当天增量）。
  int totalWords;
  final Map<String, DayRecord> days;

  BookRecord({this.totalWords = 0, Map<String, DayRecord>? days})
      : days = days ?? <String, DayRecord>{};
}

class StatsStore {
  StatsStore._();

  static const fileName = '统计.json';

  static final Map<String, BookRecord> _books = <String, BookRecord>{};
  static bool _loaded = false;

  /// 只有测试用：清掉内存缓存，强制重新读盘。
  static void debugReset() {
    _books.clear();
    _loaded = false;
  }

  static String dayKey(DateTime t) {
    String p(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${p(t.month)}-${p(t.day)}';
  }

  static Future<String> _filePath() async =>
      joinPath(await resolveWorkspaceRoot(), fileName);

  /// 确保统计文件已读进内存（界面要显示真实数据前先调它）。
  static Future<void> ensureLoaded() => _ensureLoaded();

  static Future<void> _ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    final raw = await readTextFile(await _filePath());
    if (raw == null || raw.trim().isEmpty) return;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final books = json['books'];
      if (books is! Map) return;
      books.forEach((key, value) {
        if (key is! String || value is! Map) return;
        final record = BookRecord(
          totalWords: (value['totalWords'] as num?)?.toInt() ?? 0,
        );
        final days = value['days'];
        if (days is Map) {
          days.forEach((d, v) {
            if (d is! String || v is! Map) return;
            final day = DayRecord(
              words: (v['words'] as num?)?.toInt() ?? 0,
              minutes: (v['minutes'] as num?)?.toInt() ?? 0,
            );
            void readHours(String key, Map<int, int> target) {
              final rawHours = v[key];
              if (rawHours is! Map) return;
              rawHours.forEach((h, n) {
                final hour = int.tryParse('$h');
                final value = (n as num?)?.toInt();
                if (hour == null || value == null) return;
                if (hour < 0 || hour > 23) return;
                target[hour] = (target[hour] ?? 0) + value;
              });
            }

            readHours('hourWords', day.hourWords);
            readHours('hourMinutes', day.hourMinutes);
            // 老数据只有当天/分钟总数、没有按小时拆分：
            // 把差额记到 0 点，保证按小时折线的合计和每日总数一致。
            final hwSum =
                day.hourWords.values.fold<int>(0, (s, v) => s + v);
            if (hwSum != day.words) {
              day.hourWords[0] = (day.hourWords[0] ?? 0) + (day.words - hwSum);
            }
            final hmSum =
                day.hourMinutes.values.fold<int>(0, (s, v) => s + v);
            if (hmSum != day.minutes) {
              day.hourMinutes[0] = (day.hourMinutes[0] ?? 0) + (day.minutes - hmSum);
            }
            record.days[d] = day;
          });
        }
        _books[key] = record;
      });
    } catch (_) {
      // 统计文件坏了就当没有历史，不影响创作
    }
  }

  static Future<void> _persist() async {
    final books = <String, dynamic>{};
    _books.forEach((id, record) {
      books[id] = {
        'totalWords': record.totalWords,
        'days': {
          for (final e in record.days.entries)
            e.key: {
              'words': e.value.words,
              'minutes': e.value.minutes,
              if (e.value.hourWords.isNotEmpty)
                'hourWords': {
                  for (final h in e.value.hourWords.entries) '${h.key}': h.value
                },
              if (e.value.hourMinutes.isNotEmpty)
                'hourMinutes': {
                  for (final h in e.value.hourMinutes.entries) '${h.key}': h.value
                },
            },
        },
      };
    });
    await writeTextFile(
      await _filePath(),
      const JsonEncoder.withIndent('  ')
          .convert({'version': 1, 'books': books}),
    );
  }

  // ── 记录 ──

  /// 作品保存后调用：把总字数变化记到今天。
  static Future<void> recordTotalWords(String bookId, int totalWords) async {
    await _ensureLoaded();
    final existing = _books[bookId];
    final record = existing ?? (_books[bookId] = BookRecord());
    final delta = totalWords - record.totalWords;
    record.totalWords = totalWords;
    // 没有变化就不写盘，避免每次防抖保存都多写一个文件
    if (delta == 0 && existing != null) return;
    if (delta != 0) {
      final now = DateTime.now();
      final key = dayKey(now);
      final day = record.days.putIfAbsent(key, () => DayRecord());
      day.words += delta;
      day.hourWords[now.hour] = (day.hourWords[now.hour] ?? 0) + delta;
    }
    await _persist();
  }

  /// 退出编辑器时调用：累加本次编辑时长（分钟）。
  static Future<void> addMinutes(String bookId, int minutes) async {
    if (minutes <= 0) return;
    await _ensureLoaded();
    final record = _books.putIfAbsent(bookId, () => BookRecord());
    final now = DateTime.now();
    final key = dayKey(now);
    final day = record.days.putIfAbsent(key, () => DayRecord());
    day.minutes += minutes;
    day.hourMinutes[now.hour] = (day.hourMinutes[now.hour] ?? 0) + minutes;
    await _persist();
  }

  // ── 查询 ──

  static int get totalWords =>
      _books.values.fold(0, (sum, r) => sum + r.totalWords);

  static int get totalMinutes => _books.values.fold(
      0,
      (sum, r) =>
          sum + r.days.values.fold(0, (s, d) => s + d.minutes));

  /// 某部作品的历史总字数（没有记录就是 0）。
  static int totalWordsFor(String bookId) => _books[bookId]?.totalWords ?? 0;

  /// 某部作品的历史累计时长（分钟）。
  static int totalMinutesFor(String bookId) => _books[bookId]?.days.values
          .fold<int>(0, (s, d) => s + d.minutes) ??
      0;

  /// 每部作品的总字数。
  static Map<String, int> wordsByBook() =>
      {for (final e in _books.entries) e.key: e.value.totalWords};

  static int _pick(String? bookId, int Function(BookRecord r) f) {
    if (bookId != null) {
      final r = _books[bookId];
      return r == null ? 0 : f(r);
    }
    return _books.values.fold(0, (s, r) => s + f(r));
  }

  /// 某一天的新增字数；[bookId] 为空 = 全部作品。
  static int wordsOn(DateTime day, {String? bookId}) =>
      _pick(bookId, (r) => r.days[dayKey(day)]?.words ?? 0);

  /// 某一天的写作时长（分钟）；[bookId] 为空 = 全部作品。
  static int minutesOn(DateTime day, {String? bookId}) =>
      _pick(bookId, (r) => r.days[dayKey(day)]?.minutes ?? 0);

  /// 某天某个小时（0~23）的字数；[bookId] 为空 = 全部作品。
  static int wordsAtHour(DateTime day, int hour, {String? bookId}) => _pick(
      bookId, (r) => r.days[dayKey(day)]?.hourWords[hour] ?? 0);

  /// 某天某个小时（0~23）的写作时长（分钟）；[bookId] 为空 = 全部作品。
  static int minutesAtHour(DateTime day, int hour, {String? bookId}) => _pick(
      bookId, (r) => r.days[dayKey(day)]?.hourMinutes[hour] ?? 0);

  /// 从今天往回数，连续有产出（写了字或写了时长）的天数。
  /// [bookId] 为空 = 全部作品合起来算。
  static int streakDaysOf({String? bookId}) {
    var streak = 0;
    var cursor = DateTime.now();
    for (var i = 0; i < 3650; i++) {
      final hits =
          wordsOn(cursor, bookId: bookId) != 0 || minutesOn(cursor, bookId: bookId) != 0;
      if (hits) {
        streak++;
      } else if (i > 0) {
        // 今天还没写不算断，从昨天开始算
        break;
      }
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return streak;
  }

  static int get streakDays => streakDaysOf();

  /// 最早有产出（写了字或时长）的那一天；没有任何记录返回 null。
  /// [bookId] 为空 = 全部作品。供「历史」视图确定起点。
  static DateTime? firstRecordDay({String? bookId}) {
    DateTime? earliest;
    void visit(BookRecord r) {
      for (final e in r.days.entries) {
        if (e.value.words == 0 && e.value.minutes == 0) continue;
        final parts = e.key.split('-');
        if (parts.length != 3) continue;
        final y = int.tryParse(parts[0]);
        final m = int.tryParse(parts[1]);
        final d = int.tryParse(parts[2]);
        if (y == null || m == null || d == null) continue;
        final day = DateTime(y, m, d);
        if (earliest == null || day.isBefore(earliest!)) earliest = day;
      }
    }

    if (bookId != null) {
      final r = _books[bookId];
      if (r != null) visit(r);
    } else {
      for (final r in _books.values) {
        visit(r);
      }
    }
    return earliest;
  }

  /// 最近 [days] 天的每日新增字数（按日期从早到晚）。
  static List<MapEntry<DateTime, int>> recentWords(int days, {String? bookId}) {
    final today = DateTime.now();
    return List.generate(days, (i) {
      final day = today.subtract(Duration(days: days - 1 - i));
      return MapEntry(day, wordsOn(day, bookId: bookId));
    });
  }

  /// 最近 [days] 天的每日写作时长（分钟）。
  static List<MapEntry<DateTime, int>> recentMinutes(int days, {String? bookId}) {
    final today = DateTime.now();
    return List.generate(days, (i) {
      final day = today.subtract(Duration(days: days - 1 - i));
      return MapEntry(day, minutesOn(day, bookId: bookId));
    });
  }

  /// 从头重算作品总字数（统计文件里没记录过的作品也能显示）。
  /// 由统计界面在进入时调用，保证「总字数」和磁盘一致。
  static Future<void> syncTotals(Map<String, int> totals) async {
    await _ensureLoaded();
    var changed = false;
    totals.forEach((id, words) {
      final record = _books.putIfAbsent(id, () => BookRecord());
      if (record.totalWords != words) {
        record.totalWords = words;
        changed = true;
      }
    });
    if (changed) await _persist();
  }
}
