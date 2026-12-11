// 作品持久化层：负责「作品.json（骨架）/ 正文.json / 剧作.json / 卡片.json」的读写。
// 设计依据：《编辑器数据结构补充说明》——卷章属于公共结构，正文与剧作只引用结构、各自存内容。
//
// 目录约定（交接文档 5.1 + 作者决定：目录名用作品 ID，不用作品名）：
//   <文档目录>/UniversalWriter/作品/<bookId>/
//
// 每个 ProjectStorage 实例绑定一个作品目录。没有可变全局状态，
// 因此同一进程里先后打开多部作品不会把文件写串目录。
import 'dart:convert';

import '../models/card_model.dart';
import '../models/editor_models.dart';
import 'id_gen.dart';
import 'io_adapter.dart';

class ProjectStorage {
  ProjectStorage(this.bookDir);

  /// 本作品的数据目录（绝对路径）。
  final String bookDir;

  static const fileSkeleton = '作品.json';
  static const fileBody = '正文.json';
  static const fileDrama = '剧作.json';
  static const fileCards = '卡片.json';

  /// 回收站目录名（作品级）。
  static const trashDirName = '_回收站';

  /// 作品.json 里的书架元数据。不属于第 5 章的硬性结构，
  /// 是为书架摘要保留的附加字段；缺失时一律用默认值兜底。
  String description = '';
  String group = '未分类';
  String kind = 'book';
  DateTime? createdAt;

  // ── 路径 ──

  static Future<String> booksRoot() async {
    final base = await resolveWorkspaceRoot();
    return joinPath(base, '作品');
  }

  /// 数据根目录（作品、素材、回收站都在它下面）。
  static Future<String> dataRoot() => resolveWorkspaceRoot();

  /// 回收站统一放在数据根下，作品和素材共用一个。
  static Future<String> trashRoot() async => joinPath(await dataRoot(), trashDirName);

  /// 直接绑定一个已知的作品目录（目录名现在就是作品名）。
  static ProjectStorage forDirectory(String dir) => ProjectStorage(dir);

  /// 按作品 ID 找目录：扫描 作品/ 下每个 作品.json 比对 id。
  /// 找不到时退回旧行为（按 ID 建目录），方便新建作品。
  static Future<ProjectStorage> forBook(String bookId) async {
    final found = await findDirById(bookId);
    if (found != null) return ProjectStorage(found);
    final root = await booksRoot();
    return ProjectStorage(joinPath(root, bookId));
  }

  static Future<String?> findDirById(String bookId) async {
    final root = await booksRoot();
    for (final name in await listSubDirectories(root)) {
      final dir = joinPath(root, name);
      final raw = await readTextFile(joinPath(dir, fileSkeleton));
      if (raw == null || raw.trim().isEmpty) continue;
      try {
        final json = jsonDecode(raw) as Map<String, dynamic>;
        if (json['id'] == bookId) return dir;
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  /// 作品名转安全目录名：去掉 Windows 不允许的字符，过长的截断。
  static String safeDirName(String title) {
    var name = title
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (name.isEmpty) name = '未命名作品';
    if (name.length > 40) name = name.substring(0, 40);
    return name;
  }

  /// 在 [root] 下取一个不冲突的目录名：`名字`、`名字 (1)`、`名字 (2)`…
  static Future<String> uniqueDir(String root, String base) async {
    var candidate = joinPath(root, base);
    var index = 1;
    while (await pathExists(candidate)) {
      candidate = joinPath(root, '$base ($index)');
      index++;
      if (index > 9999) break;
    }
    return candidate;
  }

  String _path(String name) => joinPath(bookDir, name);

  /// 下一个作品 ID：扫描作品目录与回收站，取已有最大序号 + 1。
  ///
  /// 只统计**真正的作品目录**（里面有 作品.json）。文件界面允许用户自建文件夹，
  /// 像 `2224` 这种名字不该参与取号，否则新作品会拿到 `book_160953` 这类怪 ID。
  static Future<String> nextBookId() async {
    var max = 0;

    // 目录名现在是作品名，ID 只能从 作品.json 里读
    Future<void> scan(String dir) async {
      final raw = await readTextFile(joinPath(dir, fileSkeleton));
      if (raw == null || raw.trim().isEmpty) return;
      try {
        final json = jsonDecode(raw) as Map<String, dynamic>;
        final id = json['id'] as String? ?? '';
        final seq = IdGenerator.seqOf(id);
        if (seq > max) max = seq;
      } catch (_) {
        // 坏文件跳过
      }
    }

    final root = await booksRoot();
    for (final name in await listSubDirectories(root)) {
      await scan(joinPath(root, name));
    }

    // 回收站里的作品也算上，删掉的 ID 不该被复用
    final trash = await trashRoot();
    for (final stamp in await listSubDirectories(trash)) {
      final stampDir = joinPath(trash, stamp);
      for (final row in await listDirectory(stampDir)) {
        if (!row.isDirectory) continue;
        await scan(joinPath(stampDir, row.name));
      }
    }

    return IdGenerator.bookId(max + 1);
  }

  // ── 读取 ──

  /// 只改书名，不动目录（目录名是作品 ID，改名不影响路径）。
  Future<bool> renameTitle(String newTitle) async {
    final raw = await readTextFile(_path(fileSkeleton));
    if (raw == null || raw.trim().isEmpty) return false;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      json['title'] = newTitle;
      json['updatedAt'] = DateTime.now().toIso8601String();
      await writeTextFile(
        _path(fileSkeleton),
        const JsonEncoder.withIndent('  ').convert(json),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 读取本作品；不存在或骨架损坏返回 null（由调用方决定如何初始化）。
  Future<EditorBook?> load() async {
    final raw = await readTextFile(_path(fileSkeleton));
    if (raw == null || raw.trim().isEmpty) return null;

    Map<String, dynamic> json;
    try {
      json = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null; // 骨架坏了，当作没有这个作品，不阻塞其它作品
    }

    description = json['description'] as String? ?? '';
    group = json['group'] as String? ?? '未分类';
    kind = json['kind'] as String? ?? 'book';
    createdAt = DateTime.tryParse(json['createdAt'] as String? ?? '');

    final book = _bookFromSkeleton(json);
    await _applyBody(book);
    await _applyDrama(book);
    return book;
  }

  /// 读取卡片库；文件不存在返回 null。
  Future<List<Card>?> loadCards() async {
    final raw = await readTextFile(_path(fileCards));
    if (raw == null || raw.trim().isEmpty) return null;

    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final list = json['cards'];
      if (list is! List) return <Card>[];
      final cards = <Card>[];
      for (final item in list) {
        if (item is Map<String, dynamic>) {
          final card = Card.fromJson(item);
          if (card.id.isNotEmpty) cards.add(card);
        }
      }
      return cards;
    } catch (_) {
      return null; // 卡片库坏了只影响卡片，正文照常打开
    }
  }

  EditorBook _bookFromSkeleton(Map<String, dynamic> json) {
    final volumes = <Volume>[];
    for (final v in (json['volumes'] as List? ?? const [])) {
      if (v is! Map<String, dynamic>) continue;
      final chapters = <Chapter>[];
      for (final c in (v['chapters'] as List? ?? const [])) {
        if (c is! Map<String, dynamic>) continue;
        chapters.add(Chapter(
          id: c['id'] as String? ?? '',
          title: c['title'] as String? ?? '',
          order: (c['order'] as num?)?.toInt() ?? chapters.length,
        ));
      }
      volumes.add(Volume(
        id: v['id'] as String? ?? '',
        title: v['title'] as String? ?? '',
        order: (v['order'] as num?)?.toInt() ?? volumes.length,
        chapters: chapters,
      ));
    }
    return EditorBook(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '未命名作品',
      volumes: volumes,
    );
  }

  Future<void> _applyBody(EditorBook book) async {
    final raw = await readTextFile(_path(fileBody));
    if (raw == null || raw.trim().isEmpty) return;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final chapters = json['chapters'];
      if (chapters is! Map) return;
      for (final v in book.volumes) {
        for (final c in v.chapters) {
          final entry = chapters[c.id];
          if (entry is Map) {
            c.body = entry['text'] as String? ?? '';
            c.wordCount = (entry['wordCount'] as num?)?.toInt() ?? 0;
          }
        }
      }
    } catch (_) {
      // 正文文件损坏时保留空内容，避免整个作品打不开
    }
  }

  Future<void> _applyDrama(EditorBook book) async {
    final raw = await readTextFile(_path(fileDrama));
    if (raw == null || raw.trim().isEmpty) return;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      book.dramaOutline = json['bookOutline'] as String? ?? '';
      final vol = json['volumeOutlines'];
      final ch = json['chapterOutlines'];
      for (final v in book.volumes) {
        v.dramaOutline = (vol is Map ? vol[v.id] as String? : null) ?? '';
        for (final c in v.chapters) {
          c.dramaOutline = (ch is Map ? ch[c.id] as String? : null) ?? '';
        }
      }
    } catch (_) {
      // 剧作文件损坏时保留空内容
    }
  }

  // ── 写入 ──

  /// 立即落盘：四个文件全部原子写入。任何一个失败都会抛出，由调用方如实提示。
  Future<void> save(EditorBook book, List<Card> cards) async {
    await ensureDirectory(bookDir);

    await writeTextFile(_path(fileSkeleton), _pretty(_skeletonToJson(book)));
    await writeTextFile(_path(fileBody), _pretty(_bodyToJson(book)));
    await writeTextFile(_path(fileDrama), _pretty(_dramaToJson(book)));
    await writeTextFile(
      _path(fileCards),
      _pretty({
        'version': 2,
        'cards': cards.map((c) => c.toJson()).toList(),
      }),
    );
  }

  String _pretty(Object json) => const JsonEncoder.withIndent('  ').convert(json);

  Map<String, dynamic> _skeletonToJson(EditorBook book) => {
        'version': 1,
        'id': book.id,
        'title': book.title,
        if (description.isNotEmpty) 'description': description,
        'group': group,
        'kind': kind,
        'createdAt': (createdAt ?? DateTime.now()).toIso8601String(),
        'updatedAt': DateTime.now().toIso8601String(),
        'volumes': book.volumes
            .map((v) => {
                  'id': v.id,
                  'title': v.title,
                  'order': v.order,
                  'chapters': v.chapters
                      .map((c) => {
                            'id': c.id,
                            'title': c.title,
                            'order': c.order,
                          })
                      .toList(),
                })
            .toList(),
      };

  Map<String, dynamic> _bodyToJson(EditorBook book) {
    final map = <String, dynamic>{};
    for (final v in book.volumes) {
      for (final c in v.chapters) {
        map[c.id] = {'text': c.body, 'wordCount': c.wordCount};
      }
    }
    return {'version': 1, 'chapters': map};
  }

  Map<String, dynamic> _dramaToJson(EditorBook book) {
    final volumeOutlines = <String, dynamic>{};
    final chapterOutlines = <String, dynamic>{};
    for (final v in book.volumes) {
      volumeOutlines[v.id] = v.dramaOutline;
      for (final c in v.chapters) {
        chapterOutlines[c.id] = c.dramaOutline;
      }
    }
    return {
      'version': 1,
      'bookOutline': book.dramaOutline,
      'volumeOutlines': volumeOutlines,
      'chapterOutlines': chapterOutlines,
    };
  }
}
