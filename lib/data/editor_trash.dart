// 编辑器内部的回收站：章节 / 卷 / 卡片 被删除时先把内容存一份，
// 之后可以在编辑器里恢复。
//
// 和文件回收站是两回事：这里管的是作品内部的结构对象，存在
// `作品/<作品名>/回收站.json`，只对本作品可见；备份包会自动带上。
import 'dart:convert';

import '../models/editor_models.dart';
import 'io_adapter.dart';

class EditorTrashItem {
  final String id;

  /// chapter / volume / card
  final String kind;

  /// 显示用名字（章节名 / 卷名 / 卡片名）
  final String name;

  /// 附加说明（所属卷、卡片类型等）
  final String detail;
  final DateTime deletedAt;

  /// 恢复所需的原始数据
  final Map<String, dynamic> data;

  const EditorTrashItem({
    required this.id,
    required this.kind,
    required this.name,
    required this.detail,
    required this.deletedAt,
    required this.data,
  });

  String get kindLabel => switch (kind) {
        'chapter' => '章节',
        'volume' => '卷',
        'card' => '卡片',
        _ => kind,
      };

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'name': name,
        'detail': detail,
        'deletedAt': deletedAt.toIso8601String(),
        'data': data,
      };

  static EditorTrashItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final at = DateTime.tryParse(raw['deletedAt'] as String? ?? '');
    final data = raw['data'];
    if (at == null || data is! Map) return null;
    return EditorTrashItem(
      id: raw['id'] as String? ?? '',
      kind: raw['kind'] as String? ?? 'chapter',
      name: raw['name'] as String? ?? '',
      detail: raw['detail'] as String? ?? '',
      deletedAt: at,
      data: Map<String, dynamic>.from(data),
    );
  }
}

Map<String, dynamic> chapterToJson(Chapter c) => {
      'id': c.id,
      'title': c.title,
      'body': c.body,
      'dramaOutline': c.dramaOutline,
      'wordCount': c.wordCount,
      'order': c.order,
    };

Chapter chapterFromJson(Map<String, dynamic> json) => Chapter(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      body: json['body'] as String? ?? '',
      dramaOutline: json['dramaOutline'] as String? ?? '',
      wordCount: (json['wordCount'] as num?)?.toInt() ?? 0,
      order: (json['order'] as num?)?.toInt() ?? 0,
    );

Map<String, dynamic> volumeToJson(Volume v) => {
      'id': v.id,
      'title': v.title,
      'dramaOutline': v.dramaOutline,
      'order': v.order,
      'chapters': [for (final c in v.chapters) chapterToJson(c)],
    };

Volume volumeFromJson(Map<String, dynamic> json) => Volume(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      dramaOutline: json['dramaOutline'] as String? ?? '',
      order: (json['order'] as num?)?.toInt() ?? 0,
      chapters: [
        for (final c in (json['chapters'] as List? ?? const []))
          if (c is Map) chapterFromJson(Map<String, dynamic>.from(c)),
      ],
    );

class EditorTrashStore {
  EditorTrashStore._();

  static const fileName = '回收站.json';
  static const maxItems = 200;

  static Future<List<EditorTrashItem>> load(String bookDir) async {
    final raw = await readTextFile(joinPath(bookDir, fileName));
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final json = jsonDecode(raw);
      if (json is! Map) return const [];
      final list = json['items'];
      if (list is! List) return const [];
      final items = [for (final raw in list) EditorTrashItem.fromJson(raw)]
          .whereType<EditorTrashItem>()
          .toList();
      items.sort((a, b) => b.deletedAt.compareTo(a.deletedAt));
      return items;
    } catch (_) {
      return const [];
    }
  }

  static Future<void> add(String bookDir, EditorTrashItem item) async {
    if (bookDir.isEmpty) return;
    final items = await load(bookDir);
    final all = [item, ...items];
    final kept = all.length > maxItems ? all.sublist(0, maxItems) : all;
    await _write(bookDir, kept);
  }

  static Future<void> remove(String bookDir, String id) async {
    final items = await load(bookDir);
    await _write(bookDir, [for (final i in items) if (i.id != id) i]);
  }

  static Future<void> clear(String bookDir) async {
    await _write(bookDir, const []);
  }

  static Future<void> _write(String bookDir, List<EditorTrashItem> items) async {
    await writeTextFile(
      joinPath(bookDir, fileName),
      const JsonEncoder.withIndent('  ').convert({
        'version': 1,
        'items': [for (final i in items) i.toJson()],
      }),
    );
  }
}
