// 书架数据源：把磁盘上的作品目录扫描成书架摘要。
//
// 设计约定（作者已确认）：
// - Book 是「书架摘要视图」，不落盘、不手写、不做持久化；
//   每次进入书架都从磁盘扫描重建，不存在第二份真源；
// - 不建全局 index.json（那会变成真正的双写）；
// - Book 与 EditorBook 通过同一个 bookId 对应；
// - 删除一律进回收站（作品/_回收站/<时间戳>/<bookId>/），不做物理删除。
import 'dart:convert';

import '../models/book.dart';
import '../models/card_model.dart';
import '../models/editor_models.dart';
import 'io_adapter.dart';
import 'project_storage.dart';

/// 回收站里的一条记录：摘要 + 它在磁盘上的实际目录。
class TrashEntry {
  final Book book;
  final String dir;

  const TrashEntry({required this.book, required this.dir});
}

class BookIndex {
  BookIndex._();

  // ── 扫描 ──

  /// 扫描全部作品。读不出 / 解析失败的作品会被跳过，不影响其它作品上架。
  static Future<List<Book>> scan() async {
    final root = await ProjectStorage.booksRoot();
    final books = <Book>[];
    for (final name in await listSubDirectories(root)) {
      if (name == ProjectStorage.trashDirName) continue;
      final book = await _readSummary(joinPath(root, name));
      if (book != null) books.add(book);
    }
    return books;
  }

  /// 扫描回收站。结构：`_回收站/时间戳/bookId/`
  static Future<List<TrashEntry>> scanTrash() async {
    final trashRoot = await ProjectStorage.trashRoot();
    final entries = <TrashEntry>[];
    for (final stamp in await listSubDirectories(trashRoot)) {
      final stampDir = joinPath(trashRoot, stamp);
      final deletedAt = _parseStamp(stamp);
      for (final name in await listSubDirectories(stampDir)) {
        final dir = joinPath(stampDir, name);
        final book = await _readSummary(dir, deletedAt: deletedAt);
        if (book != null) entries.add(TrashEntry(book: book, dir: dir));
      }
    }
    return entries;
  }

  /// 读一个作品目录的书架摘要；目录不是作品（没有 作品.json）时返回 null。
  static Future<Book?> _readSummary(String dir, {DateTime? deletedAt}) async {
    final raw = await readTextFile(joinPath(dir, ProjectStorage.fileSkeleton));
    if (raw == null || raw.trim().isEmpty) return null;

    Map<String, dynamic> json;
    try {
      json = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }

    final id = (json['id'] as String?)?.trim() ?? '';
    if (id.isEmpty) return null;

    final createdAt = DateTime.tryParse(json['createdAt'] as String? ?? '');
    final updatedAt =
        DateTime.tryParse(json['updatedAt'] as String? ?? '') ?? createdAt;

    return Book(
      id: id,
      title: json['title'] as String? ?? '未命名作品',
      description: json['description'] as String? ?? '',
      type: json['kind'] == 'article' ? BookType.article : BookType.book,
      wordCount: await _sumWordCount(dir),
      group: json['group'] as String? ?? '未分类',
      createdAt: createdAt ?? updatedAt ?? DateTime.now(),
      lastEditedAt: updatedAt ?? DateTime.now(),
      deletedAt: deletedAt,
    );
  }

  /// 总字数由 正文.json 汇总而来（纯派生，不额外存一份缓存）。
  static Future<int> _sumWordCount(String dir) async {
    final raw = await readTextFile(joinPath(dir, ProjectStorage.fileBody));
    if (raw == null || raw.trim().isEmpty) return 0;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final chapters = json['chapters'];
      if (chapters is! Map) return 0;
      var total = 0;
      for (final entry in chapters.values) {
        if (entry is Map) {
          total += (entry['wordCount'] as num?)?.toInt() ?? 0;
        }
      }
      return total;
    } catch (_) {
      return 0; // 正文文件坏了，卡片仍可上架，字数按 0 显示
    }
  }

  // ── 新建 ──

  /// 在磁盘上新建一部作品，返回它的书架摘要。
  /// 失败会抛出，由调用方如实提示，不假装成功。
  static Future<Book> create({
    required String title,
    String description = '',
    String group = '未分类',
    BookType type = BookType.book,
  }) async {
    final bookId = await ProjectStorage.nextBookId();
    final storage = await ProjectStorage.forBook(bookId);
    final now = DateTime.now();
    storage
      ..description = description
      ..group = group
      ..kind = type == BookType.article ? 'article' : 'book'
      ..createdAt = now;

    await storage.save(
      EditorBook(id: bookId, title: title, volumes: <Volume>[]),
      const <Card>[],
    );

    return Book(
      id: bookId,
      title: title,
      description: description,
      type: type,
      wordCount: 0,
      group: group,
      createdAt: now,
      lastEditedAt: now,
    );
  }

  // ── 回收站 ──

  /// 把作品移入回收站，返回新位置；作品不存在返回 null。
  static Future<String?> moveToTrash(String bookId) async {
    final root = await ProjectStorage.booksRoot();
    final src = joinPath(root, bookId);
    if (!await pathExists(src)) return null;

    final stampDir = joinPath(await ProjectStorage.trashRoot(), _stamp(DateTime.now()));
    final dest = joinPath(stampDir, bookId);
    final ok = await moveDirectory(src, dest);
    return ok ? dest : null;
  }

  /// 从回收站恢复到书架；书架上已有同 ID 作品时拒绝覆盖。
  static Future<bool> restore(String trashDir, String bookId) async {
    final root = await ProjectStorage.booksRoot();
    final dest = joinPath(root, bookId);
    if (await pathExists(dest)) return false;

    final ok = await moveDirectory(trashDir, dest);
    if (!ok) return false;

    // 时间戳目录空了就顺手清掉，避免回收站里堆一串空壳
    final parent = trashDir.substring(0, trashDir.lastIndexOf(separatorOf(trashDir)));
    if ((await listSubDirectories(parent)).isEmpty) {
      await deleteDirectory(parent);
    }
    return true;
  }

  /// 永久删除一条回收站记录。
  static Future<bool> deleteForever(String trashDir) => deleteDirectory(trashDir);

  /// 清空回收站（含残留的时间戳目录）。
  static Future<void> clearTrash() async {
    final trashRoot = await ProjectStorage.trashRoot();
    await deleteDirectory(trashRoot);
  }

  // ── 时间戳目录名 ──

  static String _stamp(DateTime t) {
    String p(int v, [int n = 2]) => v.toString().padLeft(n, '0');
    return '${p(t.year, 4)}${p(t.month)}${p(t.day)}-${p(t.hour)}${p(t.minute)}${p(t.second)}';
  }

  static DateTime? _parseStamp(String stamp) {
    final match = RegExp(r'^(\d{4})(\d{2})(\d{2})-(\d{2})(\d{2})(\d{2})$')
        .firstMatch(stamp);
    if (match == null) return null;
    int at(int i) => int.tryParse(match.group(i) ?? '') ?? 0;
    return DateTime(at(1), at(2), at(3), at(4), at(5), at(6));
  }
}
