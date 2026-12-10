// 编辑器数据内核：整个作品在运行期的唯一数据源。
//
// 职责：
// - 持有当前 EditorBook 与卡片库（真源）；
// - 负责打开 / 关闭作品、防抖保存、立即保存；
// - 提供给 EditorRepository / CardRepository 的底层能力。
//
// 页面只读它、只通过它写。任何页面都不要再自己维护一份数据副本。
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/card_model.dart';
import '../models/drama_card_model.dart';
import '../models/editor_models.dart';
import 'command_stack.dart';
import 'demo_seed.dart';
import 'document_commands.dart';
import 'id_gen.dart';
import 'project_storage.dart';
import 'word_count.dart';

class DocumentStore extends ChangeNotifier {
  DocumentStore._();
  static final DocumentStore i = DocumentStore._();

  /// 停止输入后多久落盘。
  static const saveDebounce = Duration(milliseconds: 1200);

  EditorBook? _book;
  List<Card> _cards = <Card>[];
  List<DramaCard> _cardViews = <DramaCard>[];
  ProjectStorage? _storage;

  bool _dirty = false;
  bool _saving = false;
  bool _pendingSave = false;
  String? _lastError;
  Timer? _debounce;

  /// 本作品的 ID 生成器（卷 / 章 / 卡片）。
  final IdGenerator ids = IdGenerator();

  /// 文档级撤销/重做栈（覆盖正文文本与卷章结构）。
  final CommandStack commands = CommandStack();

  // ── 状态查询 ──

  bool get isOpen => _book != null;
  EditorBook? get bookOrNull => _book;
  EditorBook get book => _book!;

  /// 卡片库真源（v2 结构）。
  List<Card> get cards => _cards;

  /// 卡片界面视图（与 [cards] 一一对应，界面直接改这里，保存时同步回真源）。
  List<DramaCard> get cardViews => _cardViews;

  ProjectStorage? get storage => _storage;
  String? get bookDir => _storage?.bookDir;
  bool get isDirty => _dirty;
  bool get isSaving => _saving;

  /// 最近一次保存失败的原因；成功时为 null。
  String? get lastError => _lastError;

  /// 章节 ID → 章节标题，用于卡片上的关联展示（关联本身存 ID）。
  Map<String, String> get chapterTitles {
    final map = <String, String>{};
    final book = _book;
    if (book == null) return map;
    for (final v in book.volumes) {
      for (final c in v.chapters) {
        map[c.id] = c.title;
      }
    }
    return map;
  }

  // ── 打开 / 关闭 ──

  /// 打开一部作品。磁盘上没有时用内存示例兜底，不会立刻建目录，
  /// 只有真正发生写入才落盘（避免「点一下就在磁盘上留下空作品」）。
  Future<void> openBook(String bookId, {String? fallbackTitle}) async {
    await closeBook();

    final storage = await ProjectStorage.forBook(bookId);
    EditorBook? loaded;
    List<Card> cards = <Card>[];

    try {
      loaded = await storage.load();
      if (loaded != null) {
        cards = await storage.loadCards() ?? <Card>[];
      }
    } catch (e) {
      // 读盘失败不允许静默吞掉：记下来，由界面如实提示
      _lastError = '读取作品失败：$e';
    }

    _storage = storage;
    if (loaded != null) {
      _book = loaded;
      _cards = cards;
    } else {
      _book = DemoSeed.emptyBook(
        id: bookId,
        title: (fallbackTitle?.trim().isNotEmpty ?? false)
            ? fallbackTitle!.trim()
            : bookId,
      );
      _cards = <Card>[];
    }

    _syncIds();
    _rebuildCardViews();
    _dirty = false;
    notifyListeners();
  }

  /// 新建一部空白作品并立即落盘，返回新作品 ID。
  Future<EditorBook> createBook({
    required String title,
    String description = '',
    String group = '未分类',
    String kind = 'book',
  }) async {
    await closeBook();

    final bookId = await ProjectStorage.nextBookId();
    final storage = await ProjectStorage.forBook(bookId);
    storage
      ..description = description
      ..group = group
      ..kind = kind
      ..createdAt = DateTime.now();

    final book = EditorBook(id: bookId, title: title, volumes: <Volume>[]);
    _storage = storage;
    _book = book;
    _cards = <Card>[];
    _cardViews = <DramaCard>[];
    _syncIds();
    _dirty = true;
    notifyListeners();

    await saveNow();
    return book;
  }

  /// 关闭当前作品：有未保存改动就先落盘。
  Future<void> closeBook() async {
    _debounce?.cancel();
    _debounce = null;
    if (_book != null && _dirty) {
      await saveNow();
    }
    _book = null;
    _cards = <Card>[];
    _cardViews = <DramaCard>[];
    _storage = null;
    _dirty = false;
    _lastError = null;
    ids.reset();
    commands.clear(); // 换作品不能沿用上一部的撤销历史
  }

  // ── 保存 ──

  /// 标记「有改动」，防抖落盘。
  void markDirty() {
    _dirty = true;
    _debounce?.cancel();
    _debounce = Timer(saveDebounce, () {
      // 防抖保存失败不弹窗打断输入，但会记在 lastError 里
      unawaited(saveNow());
    });
  }

  /// 立即落盘。切章、退出编辑器、点保存按钮、窗口关闭时调用。
  /// 返回是否成功；失败原因见 [lastError]。
  Future<bool> saveNow() async {
    final book = _book;
    final storage = _storage;
    if (book == null || storage == null) return true;

    if (_saving) {
      _pendingSave = true; // 正在写，写完后补一次
      return true;
    }

    _debounce?.cancel();
    _debounce = null;
    _saving = true;
    try {
      _syncCardsFromViews();
      // 字数按全项目统一口径重算，保证正文.json 与界面显示一致
      for (final v in book.volumes) {
        for (final c in v.chapters) {
          c.wordCount = countWords(c.body);
        }
      }
      await storage.save(book, _cards);
      _dirty = false;
      _lastError = null;
      notifyListeners();
      return true;
    } catch (e) {
      _dirty = true;
      _lastError = '保存失败：$e';
      notifyListeners();
      return false;
    } finally {
      _saving = false;
      if (_pendingSave) {
        _pendingSave = false;
        unawaited(saveNow());
      }
    }
  }

  // ── 撤销 / 重做 ──

  bool get canUndo => commands.canUndo;
  bool get canRedo => commands.canRedo;

  /// 记录一条已发生的改动（数据已改好，命令只负责如何反做）。
  void pushCommand(DocumentCommand command) {
    commands.push(command);
    markDirty();
    notifyListeners();
  }

  /// 撤销一步。返回是否有东西被撤销。
  bool undo() {
    final book = _book;
    if (book == null || !commands.canUndo) return false;
    commands.undo(book);
    markDirty();
    notifyListeners();
    return true;
  }

  /// 重做一步。
  bool redo() {
    final book = _book;
    if (book == null || !commands.canRedo) return false;
    commands.redo(book);
    markDirty();
    notifyListeners();
    return true;
  }

  /// 章节被删除后，丢掉栈里针对这些章节的文字命令，
  /// 免得「撤销」按下去没反应（结构操作本身不进栈）。
  void dropHistoryFor(Iterable<String> chapterIds) {
    final ids = chapterIds.toSet();
    if (ids.isEmpty) return;
    commands.purgeWhere((c) => c is TextEditCommand && ids.contains(c.chapterId));
    notifyListeners();
  }

  // ── 卡片 ──

  /// 新增卡片：补全 ID、把关联章节名解析成章节 ID 后入库。
  Card addCard(DramaCard view) {
    final id = view.id.isEmpty ? ids.nextCardId() : view.id;
    final card = view.toCard(id);
    card.chapterRefs = resolveChapterRefs(view.associatedChapters);
    _cards.add(card);
    _cardViews.add(card.toDramaCard(chapterTitles: chapterTitles));
    markDirty();
    return card;
  }

  void removeCard(String id) {
    _cards.removeWhere((c) => c.id == id);
    _cardViews.removeWhere((c) => c.id == id);
    markDirty();
  }

  /// 把「第一章」这类章节名解析成章节 ID；已经是 ID 的原样保留。
  /// 找不到对应章节的条目会被丢弃（P2 会改成选章节而不是填名字）。
  List<String> resolveChapterRefs(List<String> namesOrIds) {
    final book = _book;
    if (book == null) return <String>[];
    final byId = <String>{};
    final byTitle = <String, String>{};
    for (final v in book.volumes) {
      for (final c in v.chapters) {
        byId.add(c.id);
        byTitle[c.title] = c.id;
      }
    }

    final refs = <String>[];
    for (final raw in namesOrIds) {
      final key = raw.trim();
      if (key.isEmpty) continue;
      if (byId.contains(key)) {
        refs.add(key);
        continue;
      }
      final exact = byTitle[key];
      if (exact != null) {
        refs.add(exact);
        continue;
      }
      String? fuzzy;
      for (final entry in byTitle.entries) {
        if (entry.key.startsWith(key) || entry.key.contains(key)) {
          fuzzy = entry.value;
          break;
        }
      }
      if (fuzzy != null) refs.add(fuzzy);
    }
    return refs;
  }

  // ── 内部 ──

  void _syncIds() {
    final book = _book;
    if (book == null) return;
    final volumes = <String>[];
    final chapters = <String>[];
    for (final v in book.volumes) {
      volumes.add(v.id);
      for (final c in v.chapters) {
        chapters.add(c.id);
      }
    }
    ids.reset();
    ids.sync(
      volumes: volumes,
      chapters: chapters,
      cards: _cards.map((c) => c.id),
    );
  }

  void _rebuildCardViews() {
    final titles = chapterTitles;
    _cardViews = _cards
        .map((c) => c.toDramaCard(chapterTitles: titles))
        .toList(growable: true);
  }

  /// 卡片界面上改动过的字段（标题 / 收藏 / 简介）写回 v2 真源。
  void _syncCardsFromViews() {
    final byId = <String, Card>{for (final c in _cards) c.id: c};
    for (final view in _cardViews) {
      final base = byId[view.id];
      if (base == null) continue;
      base.title = view.title;
      base.kind = view.type;
      base.starred = view.isStarred;
      base.chapterRefs = List<String>.from(view.associatedChapterIds);

      final current = base.currentVersion;
      if (current == null) {
        final tag = view.tags.isNotEmpty ? view.tags.first : '初版';
        base.versions = [
          CardVersion(tag: tag, fields: {'描述': view.description}),
        ];
        base.currentTag = tag;
      } else {
        current.fields['描述'] = view.description;
      }
    }
  }
}
