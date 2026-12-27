// 素材的数据源：素材也归文件系统管。
//
// 存放位置（作者确认）：
// - 属于某部作品的素材 → `作品/<作品名>/素材/`
// - 其余上传的素材     → `<数据根>/素材/`
//
// 素材界面只是「过滤视图」：把两处里像素材的文件（图片/视频/音频/PDF/文档）
// 汇总起来展示，并标出来源。它不自建数据库，所以永远不会和文件界面不一致。
import 'dart:io' show Platform;

import '../models/material_item.dart';
import 'file_system_service.dart';
import 'import_bridge.dart';
import 'io_adapter.dart';
import 'material_usage_store.dart';
import 'project_storage.dart';

class MaterialEntry {
  final String name;
  final String path;

  /// 来源：作品名，或「未归属」（全局素材）。
  final String source;
  final int size;
  final DateTime modifiedAt;
  final MaterialType type;

  /// 最近真实打开时间（没有记录时为空）。
  final DateTime? lastUsedAt;

  MaterialEntry({
    required this.name,
    required this.path,
    required this.source,
    required this.size,
    required this.modifiedAt,
    required this.type,
    this.lastUsedAt,
  });

  MaterialItem toItem() => MaterialItem(
        id: path,
        name: name,
        type: type,
        group: source,
        size: size,
        uploadedAt: modifiedAt,
        lastOpenedAt: lastUsedAt ?? modifiedAt,
      );
}

class MaterialIndex {
  MaterialIndex._();

  /// 素材子目录名（作品内的那个）。
  static const folderName = '素材';

  static const _imageExt = {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'svg'};
  static const _videoExt = {'mp4', 'mov', 'avi', 'mkv', 'webm'};
  static const _audioExt = {'mp3', 'wav', 'flac', 'm4a', 'ogg', 'aac'};
  static const _docExt = {'txt', 'md', 'doc', 'docx', 'rtf', 'odt'};

  static MaterialType typeOf(String name) {
    final dot = name.lastIndexOf('.');
    final ext = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
    if (_imageExt.contains(ext)) return MaterialType.image;
    if (_videoExt.contains(ext)) return MaterialType.video;
    if (_audioExt.contains(ext)) return MaterialType.audio;
    if (ext == 'pdf') return MaterialType.pdf;
    if (_docExt.contains(ext)) return MaterialType.document;
    return MaterialType.other;
  }

  /// 全局素材目录。
  static Future<String> globalDir() async =>
      joinPath(await ProjectStorage.dataRoot(), folderName);

  /// 某部作品的素材目录。
  static Future<String> workDir(String workDir) =>
      Future.value(joinPath(workDir, folderName));

  /// 扫全部素材：作品内 + 全局。
  static Future<List<MaterialEntry>> scan() async {
    final entries = <MaterialEntry>[];
    final usage = await MaterialUsageStore.load();

    // 作品内素材
    final booksRoot = await ProjectStorage.booksRoot();
    for (final name in await listSubDirectories(booksRoot)) {
      final dir = joinPath(booksRoot, name);
      final matDir = joinPath(dir, folderName);
      if (!await pathExists(matDir)) continue;
      for (final row in await listDirectory(matDir)) {
        if (row.isDirectory) continue;
        final path = joinPath(matDir, row.name);
        entries.add(MaterialEntry(
          name: row.name,
          path: path,
          source: name,
          size: row.size,
          modifiedAt: row.modifiedAt,
          type: typeOf(row.name),
          lastUsedAt: usage[path],
        ));
      }
    }

    // 全局素材
    final global = await globalDir();
    if (await pathExists(global)) {
      for (final row in await listDirectory(global)) {
        if (row.isDirectory) continue;
        final path = joinPath(global, row.name);
        entries.add(MaterialEntry(
          name: row.name,
          path: path,
          source: '未归属',
          size: row.size,
          modifiedAt: row.modifiedAt,
          type: typeOf(row.name),
          lastUsedAt: usage[path],
        ));
      }
    }

    entries.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
    return entries;
  }

  /// 上传：把文件复制进目标素材目录。[workTitle] 为空表示放到全局。
  /// 返回成功复制的文件数。
  static Future<int> upload(List<String> paths, {String? workTitle}) async {
    String target;
    if (workTitle == null) {
      target = await globalDir();
    } else {
      final booksRoot = await ProjectStorage.booksRoot();
      target = joinPath(joinPath(booksRoot, workTitle), folderName);
    }
    await ensureDirectory(target);

    var ok = 0;
    for (final path in paths) {
      final copied = await FileSystemService.importFile(path, target);
      if (copied != null) ok++;
    }
    return ok;
  }

  /// 删除：进统一回收站。
  static Future<bool> delete(MaterialEntry entry) async {
    final node = FileNode(
      name: entry.name,
      path: entry.path,
      relativePath: entry.name,
      isDirectory: false,
      size: entry.size,
      modifiedAt: entry.modifiedAt,
    );
    return await FileSystemService.moveToTrash(node) != null;
  }

  /// 回收站里的素材（只列素材类文件）。
  static Future<List<TrashEntry>> trash() async {
    final all = await FileSystemService.listTrash();
    return all.where((t) => !t.isDirectory).toList();
  }

  static Future<bool> restore(TrashEntry entry) =>
      FileSystemService.restore(entry);

  static Future<void> deleteForever(TrashEntry entry) =>
      FileSystemService.deleteForever(entry);

  /// 用系统默认程序打开素材（走原生 ShellExecute，最可靠）。
  static Future<bool> open(MaterialEntry entry) async {
    var ok = await ImportBridge.openPath(entry.path);
    if (!ok) {
      // 原生通道不可用时退回旧方式
      ok = await openInSystemFileManager(entry.path);
    }
    if (ok) {
      // 记录真实打开时间，供「最近」使用
      await MaterialUsageStore.recordOpened(entry.path);
    }
    return ok;
  }

  /// 当前可上传到的作品名列表（用于上传时选择归属）。
  static Future<List<String>> workNames() async {
    final booksRoot = await ProjectStorage.booksRoot();
    return listSubDirectories(booksRoot);
  }

  static String separator = Platform.pathSeparator;
}
