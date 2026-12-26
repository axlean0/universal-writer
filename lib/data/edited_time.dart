// 「上次编辑」用的两个小工具：挑最近修改的作品、格式化时间。
import '../models/book.dart';

/// 从作品列表里挑出最后修改的一部（没有则 null）。
Book? pickLastEdited(Iterable<Book> books) {
  Book? latest;
  for (final b in books) {
    if (latest == null || b.lastEditedAt.isAfter(latest.lastEditedAt)) {
      latest = b;
    }
  }
  return latest;
}

/// 显示用：今天 / 昨天 / 更早。传入 [now] 便于测试。
String formatEditedTime(DateTime t, {DateTime? now}) {
  final current = now ?? DateTime.now();
  final today = DateTime(current.year, current.month, current.day);
  final that = DateTime(t.year, t.month, t.day);
  final diff = today.difference(that).inDays;
  String two(int v) => v.toString().padLeft(2, '0');
  final hhmm = '${two(t.hour)}:${two(t.minute)}';
  if (diff == 0) return '今天 $hhmm';
  if (diff == 1) return '昨天 $hhmm';
  if (t.year == current.year) return '${t.month}月${t.day}日 $hhmm';
  return '${t.year}年${t.month}月${t.day}日';
}
