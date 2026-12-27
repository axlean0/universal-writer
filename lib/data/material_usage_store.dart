// 素材「最近使用」记录：真正记录打开过素材的时间。
// 存在 <数据根>/素材使用.json，结构：{ "<相对数据根的路径>": "<ISO 时间>" }。
import 'dart:convert';
import 'dart:io' show Platform;

import 'io_adapter.dart';
import 'project_storage.dart';
import 'trash_store.dart';

class MaterialUsageStore {
  MaterialUsageStore._();

  static const fileName = '素材使用.json';

  static Future<String> _file() async =>
      joinPath(await ProjectStorage.dataRoot(), fileName);

  /// 读取 {绝对路径: 打开时间}。
  static Future<Map<String, DateTime>> load() async {
    final raw = await readTextFile(await _file());
    if (raw == null || raw.trim().isEmpty) return {};
    try {
      final root = await ProjectStorage.dataRoot();
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final out = <String, DateTime>{};
      for (final entry in json.entries) {
        final t = DateTime.tryParse(entry.value as String? ?? '');
        if (t == null) continue;
        final rel = entry.key.replaceAll('\\', '/');
        final abs = joinPath(root, rel.replaceAll('/', Platform.pathSeparator));
        out[abs] = t;
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  /// 记录某个文件「刚被打开」。
  static Future<void> recordOpened(String absPath) async {
    final root = await ProjectStorage.dataRoot();
    final map = await load();
    map[absPath] = DateTime.now();
    final json = <String, String>{};
    for (final e in map.entries) {
      json[TrashStore.relativeOf(root, e.key)] = e.value.toIso8601String();
    }
    await writeTextFile(
      await _file(),
      const JsonEncoder.withIndent('  ').convert(json),
    );
  }
}
