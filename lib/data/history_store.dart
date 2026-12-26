// 编辑历史：作者要的简单版——只记「改过哪一章、什么时候、多少字」，
// 不做回滚、不做搜索、不做版本对比。
//
// 记录方式：保存时拿当前作品和上一次保存的快照做差分，自动得出三类事件：
//   改正文 / 改章名 / 增删结构（章节、卷、卡片）。
// 存在 `作品/<作品名>/历史.json`，只留最近 200 条；备份包会自动带上。
import 'dart:convert';

import '../models/card_model.dart';
import '../models/editor_models.dart';
import 'io_adapter.dart';

class HistoryEntry {
  /// body / title / structure
  final String type;
  final String chapterTitle;
  final String detail;
  final int wordCount;
  final DateTime at;

  const HistoryEntry({
    required this.type,
    required this.chapterTitle,
    required this.detail,
    required this.wordCount,
    required this.at,
  });

  String get typeLabel => switch (type) {
        'body' => '改正文',
        'title' => '改章名',
        _ => '结构改动',
      };

  Map<String, dynamic> toJson() => {
        'type': type,
        'chapter': chapterTitle,
        'detail': detail,
        'words': wordCount,
        'at': at.toIso8601String(),
      };

  static HistoryEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final at = DateTime.tryParse(raw['at'] as String? ?? '');
    if (at == null) return null;
    return HistoryEntry(
      type: raw['type'] as String? ?? 'body',
      chapterTitle: raw['chapter'] as String? ?? '',
      detail: raw['detail'] as String? ?? '',
      wordCount: (raw['words'] as num?)?.toInt() ?? 0,
      at: at,
    );
  }
}

/// 一次保存时的作品快照，只留差分需要的字段。
class BookSnapshot {
  final Map<String, String> chapterTitles;
  final Map<String, String> chapterBodies;
  final Map<String, int> chapterWords;
  final Map<String, String> volumeTitles;
  final Map<String, String> cardNames;

  const BookSnapshot({
    required this.chapterTitles,
    required this.chapterBodies,
    required this.chapterWords,
    required this.volumeTitles,
    required this.cardNames,
  });

  factory BookSnapshot.of(EditorBook book, List<Card> cards) {
    final titles = <String, String>{};
    final bodies = <String, String>{};
    final words = <String, int>{};
    final volumes = <String, String>{};
    for (final v in book.volumes) {
      volumes[v.id] = v.title;
      for (final c in v.chapters) {
        titles[c.id] = c.title;
        bodies[c.id] = c.body;
        words[c.id] = c.wordCount;
      }
    }
    return BookSnapshot(
      chapterTitles: titles,
      chapterBodies: bodies,
      chapterWords: words,
      volumeTitles: volumes,
      cardNames: {for (final c in cards) c.id: c.title},
    );
  }

  /// 和下一份快照比较，生成历史条目（按时间顺序）。
  List<HistoryEntry> diffTo(BookSnapshot next, DateTime at) {
    final entries = <HistoryEntry>[];

    // 卡片增删
    for (final id in next.cardNames.keys) {
      if (!cardNames.containsKey(id)) {
        entries.add(HistoryEntry(
          type: 'structure',
          chapterTitle: next.cardNames[id]!,
          detail: '新增卡片「${next.cardNames[id]}」',
          wordCount: 0,
          at: at,
        ));
      }
    }
    for (final id in cardNames.keys) {
      if (!next.cardNames.containsKey(id)) {
        entries.add(HistoryEntry(
          type: 'structure',
          chapterTitle: cardNames[id]!,
          detail: '删除卡片「${cardNames[id]}」',
          wordCount: 0,
          at: at,
        ));
      }
    }

    // 卷增删
    for (final id in next.volumeTitles.keys) {
      if (!volumeTitles.containsKey(id)) {
        entries.add(HistoryEntry(
          type: 'structure',
          chapterTitle: next.volumeTitles[id]!,
          detail: '新增卷「${next.volumeTitles[id]}」',
          wordCount: 0,
          at: at,
        ));
      }
    }
    for (final id in volumeTitles.keys) {
      if (!next.volumeTitles.containsKey(id)) {
        entries.add(HistoryEntry(
          type: 'structure',
          chapterTitle: volumeTitles[id]!,
          detail: '删除卷「${volumeTitles[id]}」',
          wordCount: 0,
          at: at,
        ));
      }
    }

    // 章节增删
    for (final id in next.chapterTitles.keys) {
      if (!chapterTitles.containsKey(id)) {
        entries.add(HistoryEntry(
          type: 'structure',
          chapterTitle: next.chapterTitles[id]!,
          detail: '新增章节「${next.chapterTitles[id]}」',
          wordCount: next.chapterWords[id] ?? 0,
          at: at,
        ));
      }
    }
    for (final id in chapterTitles.keys) {
      if (!next.chapterTitles.containsKey(id)) {
        entries.add(HistoryEntry(
          type: 'structure',
          chapterTitle: chapterTitles[id]!,
          detail: '删除章节「${chapterTitles[id]}」',
          wordCount: 0,
          at: at,
        ));
      }
    }

    // 改章名 / 改正文
    for (final id in next.chapterTitles.keys) {
      if (!chapterTitles.containsKey(id)) continue;
      final oldTitle = chapterTitles[id]!;
      final newTitle = next.chapterTitles[id]!;
      if (oldTitle != newTitle) {
        entries.add(HistoryEntry(
          type: 'title',
          chapterTitle: newTitle,
          detail: '「$oldTitle」→「$newTitle」',
          wordCount: next.chapterWords[id] ?? 0,
          at: at,
        ));
      }
      if ((chapterBodies[id] ?? '') != (next.chapterBodies[id] ?? '')) {
        entries.add(HistoryEntry(
          type: 'body',
          chapterTitle: newTitle,
          detail: '',
          wordCount: next.chapterWords[id] ?? 0,
          at: at,
        ));
      }
    }

    return entries;
  }
}

class HistoryStore {
  HistoryStore._();

  static const fileName = '历史.json';
  static const maxEntries = 200;

  static Future<List<HistoryEntry>> load(String bookDir) async {
    final raw = await readTextFile(joinPath(bookDir, fileName));
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final json = jsonDecode(raw);
      if (json is! Map) return const [];
      final list = json['entries'];
      if (list is! List) return const [];
      final entries = [for (final item in list) HistoryEntry.fromJson(item)]
          .whereType<HistoryEntry>()
          .toList();
      // 文件里按时间正序存，界面按时间倒序看
      return entries.reversed.toList();
    } catch (_) {
      return const [];
    }
  }

  /// 追加若干条，只保留最近 200 条。
  static Future<void> append(String bookDir, List<HistoryEntry> entries) async {
    if (entries.isEmpty) return;
    final existing = await load(bookDir);
    // load 返回倒序，这里统一按正序拼接
    final all = [...existing.reversed, ...entries];
    final kept = all.length > maxEntries ? all.sublist(all.length - maxEntries) : all;
    await writeTextFile(
      joinPath(bookDir, fileName),
      const JsonEncoder.withIndent('  ').convert({
        'version': 1,
        'entries': [for (final e in kept) e.toJson()],
      }),
    );
  }

  static Future<void> clear(String bookDir) async {
    await writeTextFile(
      joinPath(bookDir, fileName),
      const JsonEncoder.withIndent('  ').convert({'version': 1, 'entries': []}),
    );
  }
}
