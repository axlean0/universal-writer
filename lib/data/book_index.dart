// 书架数据源：把磁盘上的作品目录扫描成书架摘要。
//
// 目录约定（作者已确认）：
// - 作品文件夹直接用**作品名**（重名自动加 (1)(2)），ID 存在 作品.json 里；
// - 回收站统一放在数据根目录下 `<数据根>/_回收站/<时间戳>/<编码后的相对路径>`，
//   作品和素材共用；记录用 URL 编码压成一个名字，保证整条记录可整体搬运；
// - Book 是「书架摘要视图」，不落盘、不手写、不做持久化，每次进书架重新扫描。
import 'dart:convert';

import '../models/book.dart';
import '../models/card_model.dart';
import '../models/editor_models.dart';
import 'io_adapter.dart';
import 'project_storage.dart';
import 'word_count.dart';

/// 一部作品：摘要 + 它在磁盘上的位置。
///
/// 两种形态：
/// - 已升级：`dir` 指向作品文件夹（里面有四个数据文件）；
/// - 未升级：`txtPath` 指向 `作品/` 根目录下的那个 txt，改一次才会升级成文件夹。
class BookEntry {
  final Book book;
  final String dir;
  final String? txtPath;

  const BookEntry({required this.book, required this.dir, this.txtPath});

  bool get isTxt => txtPath != null;
}

/// 回收站里的一条记录。
class TrashEntry {
  final Book? book;

  /// 原始名字（不含路径）。
  final String name;

  /// 相对于数据根的原始路径（用 `/` 分隔）。
  final String relativePath;

  /// 回收站里的绝对路径。
  final String trashPath;

  final bool isDirectory;
  final DateTime deletedAt;

  const TrashEntry({
    this.book,
    required this.name,
    required this.relativePath,
    required this.trashPath,
    required this.isDirectory,
    required this.deletedAt,
  });
}

class BookIndex {
  BookIndex._();

  /// 书架扫描结果缓存，避免每次切界面都重扫磁盘（8MB 的 txt 重扫一次很慢）。
  static List<BookEntry>? _cache;
  static DateTime _cacheAt = DateTime.fromMillisecondsSinceEpoch(0);
  static const _cacheTtl = Duration(seconds: 20);

  /// 上一次扫描的结果（可能为空）。界面切换时先用它占位，避免空白闪一下。
  static List<BookEntry>? get cacheSnapshot => _cache;

  /// 数据变了（新建 / 改名 / 删除 / 保存）之后调用，下次扫描重新读盘。
  /// 字数缓存不清：它按文件大小和修改时间判断，文件没变就不会重算。
  static void invalidate() {
    _cache = null;
  }

  /// 每个 txt 的字数缓存：文件没变就不重算。
  static final Map<String, ({int size, int modified, int words})> _wordCountCache = {};

  // ── 扫描 ──

  /// 扫描全部作品。读不出 / 解析失败的作品会被跳过，不影响其它作品上架。
  ///
  /// 作品有两种：已升级的作品文件夹，和 `作品/` 根目录下还没升级的 txt。
  static Future<List<BookEntry>> scan({bool force = false}) async {
    if (!force &&
        _cache != null &&
        DateTime.now().difference(_cacheAt) < _cacheTtl) {
      return _cache!;
    }
    final root = await ProjectStorage.booksRoot();
    final entries = <BookEntry>[];

    for (final name in await listSubDirectories(root)) {
      if (name == ProjectStorage.trashDirName) continue;
      final dir = joinPath(root, name);
      final book = await _readSummary(dir);
      if (book != null) entries.add(BookEntry(book: book, dir: dir));
    }

    // 还没升级成文件夹的 txt，也算一部作品
    for (final row in await listDirectory(root)) {
      if (row.isDirectory) continue;
      if (!row.name.toLowerCase().endsWith('.txt')) continue;
      final path = joinPath(root, row.name);
      final title = row.name.substring(0, row.name.length - 4);
      // 大文件也照算（8MB 的小说很正常），算不动只是慢一点
      final words = await _countFileWords(path, row.size, row.modifiedAt.millisecondsSinceEpoch);
      entries.add(BookEntry(
        dir: '',
        txtPath: path,
        book: Book(
          id: 'txt:$title',
          title: title,
          wordCount: words,
          group: '未分类',
          createdAt: row.modifiedAt,
          lastEditedAt: row.modifiedAt,
        ),
      ));
    }

    _cache = entries;
    _cacheAt = DateTime.now();
    return entries;
  }

  /// 未升级的 txt 也把字数算出来，书架上才不是 0。
  /// 编码不认识（GBK 等）时先按 0 显示，不阻塞书架。
  static Future<int> _countFileWords(String path, int size, int modified) async {
    final cached = _wordCountCache[path];
    if (cached != null && cached.size == size && cached.modified == modified) {
      return cached.words;
    }
    final raw = await readTextFileLenient(path);
    final words = raw == null ? 0 : countWords(raw);
    _wordCountCache[path] = (size: size, modified: modified, words: words);
    return words;
  }

  /// 扫描回收站。结构：`<数据根>/_回收站/<时间戳>/<编码后的相对路径>`
  static Future<List<TrashEntry>> scanTrash() async {
    final trashRoot = await ProjectStorage.trashRoot();
    final entries = <TrashEntry>[];
    for (final stamp in await listSubDirectories(trashRoot)) {
      final stampDir = joinPath(trashRoot, stamp);
      final deletedAt = _parseStamp(stamp) ?? DateTime.now();
      for (final row in await listDirectory(stampDir)) {
        final relative = Uri.decodeComponent(row.name);
        final path = joinPath(stampDir, row.name);
        final book = row.isDirectory ? await _readSummary(path, deletedAt: deletedAt) : null;
        entries.add(TrashEntry(
          book: book,
          name: relative.split('/').last,
          relativePath: relative,
          trashPath: path,
          isDirectory: row.isDirectory,
          deletedAt: deletedAt,
        ));
      }
    }
    entries.sort((a, b) => b.deletedAt.compareTo(a.deletedAt));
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

  /// 在磁盘上新建一部作品，返回它的书架条目。失败会抛出，由调用方如实提示。
  static Future<BookEntry> create({
    required String title,
    String description = '',
    String group = '未分类',
    BookType type = BookType.book,
  }) async {
    final bookId = await ProjectStorage.nextBookId();
    final root = await ProjectStorage.booksRoot();
    final dir = await ProjectStorage.uniqueDir(
      root,
      ProjectStorage.safeDirName(title),
    );
    final storage = ProjectStorage.forDirectory(dir);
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

    invalidate();
    return BookEntry(
      dir: dir,
      book: Book(
        id: bookId,
        title: title,
        description: description,
        type: type,
        wordCount: 0,
        group: group,
        createdAt: now,
        lastEditedAt: now,
      ),
    );
  }

  /// 改书名：文件夹跟着改名（目录名就是作品名）。
  static Future<BookEntry?> renameTitle(BookEntry entry, String newTitle) async {
    final trimmed = newTitle.trim();
    if (trimmed.isEmpty || trimmed == entry.book.title) return entry;

    final root = await ProjectStorage.booksRoot();
    final want = ProjectStorage.safeDirName(trimmed);
    final currentName = entry.dir.split(RegExp(r'[\\/]')).last;

    var dir = entry.dir;
    if (currentName != want) {
      var dest = joinPath(root, want);
      if (await pathExists(dest)) {
        dest = await ProjectStorage.uniqueDir(root, want);
      }
      final moved = await moveDirectory(entry.dir, dest);
      if (!moved) return null;
      dir = dest;
    }

    final ok = await ProjectStorage.forDirectory(dir).renameTitle(trimmed);
    if (!ok) return null;
    invalidate();
    return BookEntry(book: entry.book.copyWith(title: trimmed), dir: dir);
  }

  // ── 回收站 ──

  /// 把作品移入回收站（记录里存相对数据根的路径，方便原样还原）。
  static Future<String?> moveToTrash(BookEntry entry) async {
    final dataRoot = await ProjectStorage.dataRoot();
    final relative = _relative(dataRoot, entry.dir);
    if (relative.isEmpty) return null;
    return _moveToTrashByRelative(relative, entry.dir);
  }

  static Future<String?> _moveToTrashByRelative(String relative, String src) async {
    final stampDir = joinPath(
      await ProjectStorage.trashRoot(),
      _stamp(DateTime.now()),
    );
    final dest = joinPath(stampDir, Uri.encodeComponent(relative));
    if (await pathExists(dest)) return null;
    final ok = await moveDirectory(src, dest);
    if (ok) invalidate();
    return ok ? dest : null;
  }

  /// 从回收站还原到原位置；原位置已有同名对象时返回 false，不覆盖。
  static Future<bool> restore(TrashEntry entry) async {
    final dataRoot = await ProjectStorage.dataRoot();
    final sep = separatorOf(dataRoot);
    final target = joinPath(dataRoot, entry.relativePath.replaceAll('/', sep));
    if (await pathExists(target)) return false;
    final ok = await moveDirectory(entry.trashPath, target) ||
        await renamePath(entry.trashPath, target);
    if (!ok) return false;
    await _pruneEmptyStampDir(entry.trashPath);
    invalidate();
    return true;
  }

  static Future<bool> deleteForever(TrashEntry entry) async {
    final ok = await deletePath(entry.trashPath);
    await _pruneEmptyStampDir(entry.trashPath);
    invalidate();
    return ok;
  }

  static Future<void> clearTrash() async {
    await deleteDirectory(await ProjectStorage.trashRoot());
  }

  static Future<void> _pruneEmptyStampDir(String path) async {
    final index = path.lastIndexOf(separatorOf(path));
    if (index <= 0) return;
    final parent = path.substring(0, index);
    if ((await listDirectory(parent)).isEmpty) {
      await deleteDirectory(parent);
    }
  }

  // ── 结构迁移（一次性）──

  /// 把旧结构搬到新结构，返回做过的事（用于日志）：
  /// 1. `作品/<bookId>/` 改成 `作品/<作品名>/`；
  /// 2. 旧的 `作品/_回收站` 搬到 `<数据根>/_回收站`。
  /// 反复执行是安全的。
  static Future<List<String>> migrate() async {
    final done = <String>[];
    final booksRoot = await ProjectStorage.booksRoot();
    final dataRoot = await ProjectStorage.dataRoot();

    // 1) 旧回收站
    final legacyTrash = joinPath(booksRoot, ProjectStorage.trashDirName);
    if (await pathExists(legacyTrash)) {
      final newTrash = await ProjectStorage.trashRoot();
      for (final stamp in await listSubDirectories(legacyTrash)) {
        final src = joinPath(legacyTrash, stamp);
        final dest = joinPath(newTrash, stamp);
        await ensureDirectory(dest);
        for (final child in await listSubDirectories(src)) {
          await moveDirectory(joinPath(src, child), joinPath(dest, child));
        }
        await deleteDirectory(src);
      }
      await deleteDirectory(legacyTrash);
      done.add('旧回收站已迁移到数据根目录');
    }

    // 2) 作品目录改名
    for (final name in await listSubDirectories(booksRoot)) {
      final dir = joinPath(booksRoot, name);
      final book = await _readSummary(dir);
      if (book == null) continue; // 不是作品，可能是用户自建文件夹
      final want = ProjectStorage.safeDirName(book.title);
      if (name == want) continue;
      var dest = joinPath(booksRoot, want);
      if (await pathExists(dest)) {
        dest = await ProjectStorage.uniqueDir(booksRoot, want);
      }
      if (await moveDirectory(dir, dest)) {
        done.add('$name → ${dest.split(RegExp(r'[\\/]')).last}');
      }
    }

    // 3) 数据根目录本身可能还没建
    if (await pathExists(dataRoot) == false) {
      await ensureDirectory(dataRoot);
    }
    return done;
  }

  // ── 工具 ──

  static String _relative(String root, String path) {
    final sep = separatorOf(root);
    final r = root.endsWith(sep) ? root.substring(0, root.length - 1) : root;
    if (path.length <= r.length) return '';
    var rel = path.substring(r.length);
    if (rel.startsWith(sep)) rel = rel.substring(sep.length);
    return rel.split(sep).join('/');
  }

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
