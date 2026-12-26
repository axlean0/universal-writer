// 「上次编辑」的挑选与时间格式化。
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/edited_time.dart';
import 'package:universal_writer/models/book.dart';

Book _book(String id, DateTime edited) => Book(
      id: id,
      title: '书$id',
      wordCount: 0,
      createdAt: edited,
      lastEditedAt: edited,
    );

void main() {
  test('pickLastEdited：取出最后修改的那一部', () {
    final books = [
      _book('1', DateTime(2026, 1, 1)),
      _book('2', DateTime(2026, 3, 1)),
      _book('3', DateTime(2026, 2, 1)),
    ];
    expect(pickLastEdited(books)?.id, '2');
    expect(pickLastEdited(const <Book>[]), isNull);
  });

  test('formatEditedTime：今天 / 昨天 / 更早', () {
    final now = DateTime(2026, 12, 27, 10, 30);
    expect(formatEditedTime(DateTime(2026, 12, 27, 9, 5), now: now), '今天 09:05');
    expect(formatEditedTime(DateTime(2026, 12, 26, 23, 0), now: now), '昨天 23:00');
    expect(formatEditedTime(DateTime(2026, 12, 20, 8, 0), now: now), '12月20日 08:00');
    expect(formatEditedTime(DateTime(2025, 5, 4, 8, 0), now: now), '2025年5月4日');
  });
}
