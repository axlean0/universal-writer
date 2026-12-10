// 作品持久化层：负责「作品.json（骨架）/ 正文.json / 剧作.json / 卡片.json」的读写。
// 设计依据：《编辑器数据结构补充说明》——卷章属于公共结构，正文与剧作只引用结构、各自存内容。
import 'dart:async';
import 'dart:convert';

import '../models/drama_card_model.dart';
import '../models/editor_models.dart';
import 'io_adapter.dart';

class ProjectStorage {
  ProjectStorage._();
  static final i = ProjectStorage._();

  // 四个子文件名
  static const _fileSkeleton = '作品.json';
  static const _fileBody = '正文.json';
  static const _fileDrama = '剧作.json';
  static const _fileCards = '卡片.json';

  /// 当前作品目录（首次保存时确定）
  String? _bookDir;
  String? get bookDir => _bookDir;

  Timer? _saveTimer;

  // ── 路径工具 ──

  /// 作品名转安全目录名（去掉 Windows 不允许的字符）
  static String safeDirName(String title) {
    var name = title
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (name.isEmpty) name = '未命名作品';
    if (name.length > 40) name = name.substring(0, 40);
    return name;
  }

  Future<String> _booksRoot() async {
    final base = await resolveWorkspaceRoot();
    return '$base${_sepFor(base)}作品';
  }

  /// 根据根路径推断分隔符（Windows 为反斜杠，其余为正斜杠）
  String _sepFor(String path) => path.contains(r'\') ? r'\' : '/';

  String _sep() => _sepFor(_bookDir ?? '');

  // ── 读取 ──

  /// 读取指定作品；找不到返回 null（由调用方决定是否用内置示例初始化）
  Future<EditorBook?> loadBook(String bookId) async {
    final root = await _booksRoot();
    final sep = _sepFor(root);
    final names = await listSubDirectories(root);
    for (final name in names) {
      final dir = '$root$sep$name';
      final raw = await readTextFile('$dir$sep$_fileSkeleton');
      if (raw == null || raw.trim().isEmpty) continue;
      Map<String, dynamic> json;
      try {
        json = jsonDecode(raw) as Map<String, dynamic>;
      } catch (_) {
        continue; // 坏文件跳过，不影响其它作品
      }
      if (json['id'] != bookId) continue;

      final book = _bookFromSkeleton(json);
      _bookDir = dir;
      await _applyBody(book, dir);
      await _applyDrama(book, dir);
      return book;
    }
    return null;
  }

  Future<List<DramaCard>?> loadCards() async {
    final dir = _bookDir;
    if (dir == null) return null;
    final sep = _sepFor(dir);
    final raw = await readTextFile('$dir$sep$_fileCards');
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final list = (json['cards'] as List?) ?? const [];
      return list
          .map((e) => _cardFromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return null;
    }
  }

  // ── 写入 ──

  /// 防抖保存：连续编辑时只在停止输入 1.2 秒后落盘
  void scheduleSave(EditorBook book, List<DramaCard> cards) {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 1200), () {
      saveNow(book, cards);
    });
  }

  /// 立即保存（切章、退出编辑器等场景调用）
  Future<void> saveNow(EditorBook book, List<DramaCard> cards) async {
    _saveTimer?.cancel();
    final root = await _booksRoot();
    final sep = _sepFor(root);
    _bookDir ??= '$root$sep${safeDirName(book.title)}';
    final dir = _bookDir!;
    await ensureDirectory(dir);

    await writeTextFile(
      '$dir$sep$_fileSkeleton',
      _pretty(_skeletonToJson(book)),
    );
    await writeTextFile('$dir$sep$_fileBody', _pretty(_bodyToJson(book)));
    await writeTextFile('$dir$sep$_fileDrama', _pretty(_dramaToJson(book)));
    await writeTextFile(
      '$dir$sep$_fileCards',
      _pretty({'version': 1, 'cards': cards.map(_cardToJson).toList()}),
    );
  }

  Future<void> flush(EditorBook book, List<DramaCard> cards) async {
    if (_bookDir == null) return; // 从未落过盘则无须补写
    await saveNow(book, cards);
  }

  String _pretty(Object json) =>
      const JsonEncoder.withIndent('  ').convert(json);

  // ── 骨架序列化（公共结构：id / 名称 / 顺序 / 所属卷）──

  Map<String, dynamic> _skeletonToJson(EditorBook book) => {
        'version': 1,
        'id': book.id,
        'title': book.title,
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

  EditorBook _bookFromSkeleton(Map<String, dynamic> json) {
    final volumes = <Volume>[];
    for (final v in (json['volumes'] as List? ?? const [])) {
      final vm = v as Map<String, dynamic>;
      final chapters = <Chapter>[];
      for (final c in (vm['chapters'] as List? ?? const [])) {
        final cm = c as Map<String, dynamic>;
        chapters.add(Chapter(
          id: cm['id'] as String,
          title: cm['title'] as String? ?? '',
          order: (cm['order'] as num?)?.toInt() ?? chapters.length,
        ));
      }
      volumes.add(Volume(
        id: vm['id'] as String,
        title: vm['title'] as String? ?? '',
        order: (vm['order'] as num?)?.toInt() ?? volumes.length,
        chapters: chapters,
      ));
    }
    return EditorBook(
      id: json['id'] as String,
      title: json['title'] as String? ?? '未命名作品',
      volumes: volumes,
    );
  }

  // ── 正文序列化（内容 + 字数）──

  Map<String, dynamic> _bodyToJson(EditorBook book) {
    final map = <String, dynamic>{};
    for (final v in book.volumes) {
      for (final c in v.chapters) {
        map[c.id] = {'text': c.body, 'wordCount': c.wordCount};
      }
    }
    return {'version': 1, 'chapters': map};
  }

  Future<void> _applyBody(EditorBook book, String dir) async {
    final raw = await readTextFile('$dir${_sep()}$_fileBody');
    if (raw == null || raw.trim().isEmpty) return;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final chapters = (json['chapters'] as Map?) ?? const {};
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

  // ── 剧作序列化（总纲 / 卷纲 / 章纲）──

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

  Future<void> _applyDrama(EditorBook book, String dir) async {
    final raw = await readTextFile('$dir${_sep()}$_fileDrama');
    if (raw == null || raw.trim().isEmpty) return;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      book.dramaOutline = json['bookOutline'] as String? ?? '';
      final vol = (json['volumeOutlines'] as Map?) ?? const {};
      final ch = (json['chapterOutlines'] as Map?) ?? const {};
      for (final v in book.volumes) {
        v.dramaOutline = vol[v.id] as String? ?? '';
        for (final c in v.chapters) {
          c.dramaOutline = ch[c.id] as String? ?? '';
        }
      }
    } catch (_) {
      // 剧作文件损坏时保留空内容
    }
  }

  // ── 卡片序列化 ──

  Map<String, dynamic> _cardToJson(DramaCard c) => {
        'id': c.id,
        'title': c.title,
        'description': c.description,
        'type': c.type.name,
        'tags': c.tags,
        'isStarred': c.isStarred,
        'associatedChapters': c.associatedChapters,
        'associatedChapterIds': c.associatedChapterIds,
        'volumeId': c.volumeId,
      };

  DramaCard _cardFromJson(Map<String, dynamic> json) => DramaCard(
        id: json['id'] as String,
        title: json['title'] as String? ?? '',
        description: json['description'] as String? ?? '',
        type: CardType.values.firstWhere(
          (t) => t.name == json['type'],
          orElse: () => CardType.custom,
        ),
        tags: ((json['tags'] as List?) ?? const [])
            .map((e) => e as String)
            .toList(),
        isStarred: json['isStarred'] as bool? ?? false,
        associatedChapters: ((json['associatedChapters'] as List?) ?? const [])
            .map((e) => e as String)
            .toList(),
        associatedChapterIds:
            ((json['associatedChapterIds'] as List?) ?? const [])
                .map((e) => e as String)
                .toList(),
        volumeId: json['volumeId'] as String?,
      );
}
