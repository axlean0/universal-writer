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
import '../models/editor_models.dart';
import 'book_index.dart';
import 'editor_trash.dart';
import 'history_store.dart';
import 'settings_store.dart';
import 'command_stack.dart';
import 'demo_seed.dart';
import 'document_commands.dart';
import 'id_gen.dart';
import 'io_adapter.dart';
import 'project_storage.dart';
import 'txt_work.dart';
import 'stats_store.dart';
import 'word_count.dart';

class DocumentStore extends ChangeNotifier {
  DocumentStore._();
  static final DocumentStore i = DocumentStore._();

  /// 停止输入后多久落盘。
  /// 自动保存的防抖延迟，跟随「设置 → 编辑器」里的保存间隔。
  static Duration get saveDebounce => Duration(
      milliseconds: SettingsStore.i.value.autoSaveDelayMs.clamp(200, 10000));

  EditorBook? _book;
  List<Card> _cards = <Card>[];
  ProjectStorage? _storage;

  /// 未升级作品对应的 txt 路径；非空时下一次保存会先把作品落成文件夹。
  String? _txtSourcePath;

  bool _dirty = false;

  /// 上一次保存时的快照（历史记录靠差分）
  BookSnapshot? _snapshot;

  bool _saving = false;
  bool _pendingSave = false;
  String? _lastError;
  Timer? _debounce;

  /// 本作品的 ID 生成器（卷 / 章 / 卡片）。
  final IdGenerator ids = IdGenerator();

  /// 文档级撤销/重做栈（覆盖正文文本与卷章结构）。
  final CommandStack commands = CommandStack(); // 上限跟随设置，改完立即生效

  // ── 状态查询 ──

  bool get isOpen => _book != null;
  EditorBook? get bookOrNull => _book;
  EditorBook get book => _book!;

  /// 卡片库（v2 结构）——整个作品唯一一份，界面直接读写它。
  List<Card> get cards => _cards;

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

  /// 打开一部「还没升级成文件夹」的 txt：解析成卷章结构放在内存里。
  /// 只有真正发生修改（saveNow）时才会建成作品文件夹。
  Future<void> openTxtWork(String path, String title,
      {bool forceSingleChapter = false}) async {
    await closeBook();

    // 这里必须用宽容读取：中文 txt 大多是 GBK，严格 UTF-8 会直接抛异常
    final raw = await readTextFileLenient(path);
    if (raw == null) {
      _lastError = '读取文件失败：$title';
      notifyListeners();
      return;
    }

    final parsed = parseTxtWork(raw, title, forceSingleChapter: forceSingleChapter);
    final bookId = await ProjectStorage.nextBookId();

    ids.reset();
    final volumes = <Volume>[];
    for (final v in parsed.volumes) {
      final chapters = <Chapter>[];
      for (final c in v.chapters) {
        chapters.add(Chapter(
          id: ids.nextChapterId(),
          title: c.title,
          body: c.body,
          wordCount: countWords(c.body),
          order: c.order,
        ));
      }
      volumes.add(Volume(
        id: ids.nextVolumeId(),
        title: v.title,
        order: v.order,
        chapters: chapters,
      ));
    }

    _book = EditorBook(id: bookId, title: title, volumes: volumes);
    _cards = <Card>[];
    _storage = null;
    _txtSourcePath = path;
    _dirty = false;
    _lastError = null;
    notifyListeners();
  }

  /// 打开一部作品。磁盘上没有时用内存示例兜底，不会立刻建目录，
  /// 只有真正发生写入才落盘（避免「点一下就在磁盘上留下空作品」）。
  Future<void> openBook(String bookId, {String? dir, String? fallbackTitle}) async {
    await closeBook();

    final storage = dir != null
        ? ProjectStorage.forDirectory(dir)
        : await ProjectStorage.forBook(bookId);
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
    _snapshot = BookSnapshot.of(_book!, _cards);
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
    final booksRoot = await ProjectStorage.booksRoot();
    final dir = await ProjectStorage.uniqueDir(
      booksRoot,
      ProjectStorage.safeDirName(title),
    );
    final storage = ProjectStorage.forDirectory(dir);
    storage
      ..description = description
      ..group = group
      ..kind = kind
      ..createdAt = DateTime.now();

    final book = EditorBook(id: bookId, title: title, volumes: <Volume>[]);
    _storage = storage;
    _book = book;
    _cards = <Card>[];
    _syncIds();
    _snapshot = BookSnapshot.of(book, _cards);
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
    _storage = null;
    _dirty = false;
    _lastError = null;
    ids.reset();
    _txtSourcePath = null;
    commands.clear(); // 换作品不能沿用上一部的撤销历史
  }

  // ── 保存 ──

  /// 标记「有改动」，防抖落盘。
  void markDirty() {
    _dirty = true;
    _debounce?.cancel();
    if (!SettingsStore.i.value.autoSave) return; // 关了自动保存就只在切章/退出时落盘
    _debounce = Timer(saveDebounce, () {
      // 防抖保存失败不弹窗打断输入，但会记在 lastError 里
      unawaited(saveNow());
    });
  }

  /// 立即落盘。切章、退出编辑器、点保存按钮、窗口关闭时调用。
  /// 返回是否成功；失败原因见 [lastError]。
  Future<bool> saveNow() async {
    final book = _book;
    if (book == null) return true;

    // 还没升级的 txt 作品：第一次保存时把它升级成作品文件夹
    if (_storage == null && _txtSourcePath != null) {
      if (!await _materializeTxt(book)) return false;
    }

    final storage = _storage;
    if (storage == null) return true;

    if (_saving) {
      _pendingSave = true; // 正在写，写完后补一次
      return true;
    }

    _debounce?.cancel();
    _debounce = null;
    _saving = true;
    try {
      // 字数按全项目统一口径重算，保证正文.json 与界面显示一致
      for (final v in book.volumes) {
        for (final c in v.chapters) {
          c.wordCount = countWords(c.body);
        }
      }
      await storage.save(book, _cards);

      // 历史记录：和上一次保存对比，得出改正文 / 改章名 / 增删结构
      final next = BookSnapshot.of(book, _cards);
      final previous = _snapshot;
      _snapshot = next;
      if (previous != null) {
        final entries = previous.diffTo(next, DateTime.now());
        if (entries.isNotEmpty) {
          unawaited(HistoryStore.append(storage.bookDir, entries));
        }
      }

      _dirty = false;
      _lastError = null;
      // 书架缓存作废：回到书架时字数、修改时间要重新读
      BookIndex.invalidate();
      notifyListeners();
      // 记一笔当日产出，统计界面靠它算趋势（失败不影响保存）
      final totalWords = book.volumes.fold<int>(
          0, (sum, v) => sum + v.chapters.fold<int>(0, (s, c) => s + c.wordCount));
      unawaited(StatsStore.recordTotalWords(book.id, totalWords));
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

  /// 把内存里的 txt 作品落成 `作品/<作品名>/` 四个文件，并删掉原 txt。
  Future<bool> _materializeTxt(EditorBook book) async {
    final source = _txtSourcePath;
    try {
      final root = await ProjectStorage.booksRoot();
      final dir = await ProjectStorage.uniqueDir(
        root,
        ProjectStorage.safeDirName(book.title),
      );
      final storage = ProjectStorage.forDirectory(dir)
        ..description = ''
        ..group = '未分类'
        ..kind = 'book'
        ..createdAt = DateTime.now();
      await storage.save(book, _cards);
      if (source != null) await deletePath(source);
      _storage = storage;
      _txtSourcePath = null;
      notifyListeners();
      return true;
    } catch (e) {
      _lastError = '保存失败：$e';
      notifyListeners();
      return false;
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

  /// 外部改动（如批量替换）之后登记一笔，保证能撤销、能落盘。
  /// 调用方已经改好 [chapter].body，这里只记录如何反做。
  void recordChapterBodyEdit(Chapter chapter, {String? previousBody}) {
    final before = previousBody;
    if (before != null && before != chapter.body) {
      commands.push(TextEditCommand(
        chapterId: chapter.id,
        beforeTitle: chapter.title,
        afterTitle: chapter.title,
        beforeBody: before,
        afterBody: chapter.body,
      ));
    }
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

  /// 新增卡片：补全 ID 后入库。
  /// 关联章节由界面先解析成 ID（[resolveChapterRefs]），这里不再猜名字。
  Card addCard(Card card) {
    if (card.id.isEmpty) {
      _cards.add(Card(
        id: ids.nextCardId(),
        title: card.title,
        kind: card.kind,
        currentTag: card.currentTag,
        starred: card.starred,
        volumeId: card.volumeId,
        versions: card.versions,
        chapterRefs: card.chapterRefs,
      ));
    } else {
      _cards.add(card);
    }
    markDirty();
    notifyListeners();
    return _cards.last;
  }

  void removeCard(String id) {
    final index = _cards.indexWhere((c) => c.id == id);
    if (index >= 0) {
      final card = _cards[index];
      final dir = bookDir;
      if (dir != null) {
        // 删除留底：编辑器回收站里可以恢复
        unawaited(EditorTrashStore.add(
          dir,
          EditorTrashItem(
            id: 'trash_${DateTime.now().microsecondsSinceEpoch}',
            kind: 'card',
            name: card.title,
            detail: '卡片 · 位置 $index',
            deletedAt: DateTime.now(),
            data: {'card': card.toJson(), 'index': index},
          ),
        ));
      }
      _cards.removeAt(index);
    }
    markDirty();
    notifyListeners();
  }

  /// 从编辑器回收站恢复一张卡片（ID 冲突时换新 ID）。
  Card? restoreCardFromJson(Map<String, dynamic> json) {
    final card = Card.fromJson(json);
    if (_cards.any((c) => c.id == card.id)) return null;
    _cards.add(card);
    markDirty();
    notifyListeners();
    return card;
  }

  /// 用编辑后的卡片替换原卡片（ID 不变）。
  void replaceCard(Card card) {
    final index = _cards.indexWhere((c) => c.id == card.id);
    if (index >= 0) {
      _cards[index] = card;
    } else {
      _cards.add(card);
    }
    markDirty();
    notifyListeners();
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
}