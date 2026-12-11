// 文件界面的数据源：把磁盘上 `作品/` 目录读成文件树。
//
// 约定：
// - 根目录是 `<文档>/UniversalWriter/作品/`；
// - 每个作品是一个目录（目录名 = 作品 ID），目录里有 作品.json 时标记为「作品」；
// - 作品.json / 正文.json / 剧作.json / 卡片.json 是系统文件，界面里只读、不提供编辑；
// - 删除一律进 `作品/_回收站/<时间戳>/<URL 编码后的原始相对路径>`，可还原；
//   用编码而不是照搬目录层级，是为了让「回收站里的一条」始终是一个可整体移动的对象。
import '../models/file_item.dart';
import 'io_adapter.dart';
import 'project_storage.dart';

/// 磁盘上的一项。
class FileNode {
  final String name;

  /// 绝对路径。
  final String path;

  /// 相对 `作品/` 的路径（用 `/` 分隔），用于回收站还原。
  final String relativePath;

  final bool isDirectory;

  /// 目录里有 作品.json → 是一个作品。
  final bool isBook;

  /// 作品.json / 正文.json / 剧作.json / 卡片.json。
  final bool isSystem;

  final int size;
  final DateTime modifiedAt;

  const FileNode({
    required this.name,
    required this.path,
    required this.relativePath,
    required this.isDirectory,
    this.isBook = false,
    this.isSystem = false,
    this.size = 0,
    required this.modifiedAt,
  });

  bool get isFolder => isDirectory;

  FileType get fileType {
    if (isBook) return FileType.book;
    return isDirectory ? FileType.folder : FileType.text;
  }

  /// 转成界面用的 [FileItem]（children 由树视图另行填充）。
  FileItem toItem({List<FileItem> children = const []}) => FileItem(
        id: relativePath,
        name: name,
        type: fileType,
        size: size,
        createdAt: modifiedAt,
        lastModifiedAt: modifiedAt,
        description: isSystem ? '系统文件' : '',
        children: children,
      );
}

/// 回收站里的一条。
class TrashEntry {
  /// 原始名字（不含路径）。
  final String name;

  /// 原始相对路径（相对 `作品/`）。
  final String relativePath;

  /// 回收站里的绝对路径。
  final String trashPath;

  final bool isDirectory;
  final DateTime deletedAt;

  const TrashEntry({
    required this.name,
    required this.relativePath,
    required this.trashPath,
    required this.isDirectory,
    required this.deletedAt,
  });
}

class FileSystemService {
  FileSystemService._();

  /// 四个系统数据文件，界面上不允许改名/删除（除非二次确认），也不允许编辑。
  static const systemFiles = {
    ProjectStorage.fileSkeleton,
    ProjectStorage.fileBody,
    ProjectStorage.fileDrama,
    ProjectStorage.fileCards,
  };

  static bool isSystemFile(String name) => systemFiles.contains(name);

  // ── 读取 ──

  static Future<String> rootDir() => ProjectStorage.booksRoot();

  /// 列出某个目录下的直接子项：目录在前，同类型按名称排序。
  /// [baseDir] 是计算相对路径的基准（通常是作品根目录）。
  static Future<List<FileNode>> list(String dir, {String? baseDir}) async {
    final root = baseDir ?? await rootDir();
    final entries = await listDirectory(dir);
    final nodes = <FileNode>[];

    for (final e in entries) {
      if (e.name == ProjectStorage.trashDirName && dir == root) continue; // 回收站不上架
      final path = joinPath(dir, e.name);
      final relative = _relative(root, path);
      var isBook = false;
      if (e.isDirectory) {
        isBook = await pathExists(joinPath(path, ProjectStorage.fileSkeleton));
      }
      nodes.add(FileNode(
        name: e.name,
        path: path,
        relativePath: relative,
        isDirectory: e.isDirectory,
        isBook: isBook,
        isSystem: !e.isDirectory && isSystemFile(e.name),
        size: e.isDirectory ? await _sizeOf(path) : e.size,
        modifiedAt: e.modifiedAt,
      ));
    }

    nodes.sort((a, b) {
      if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return nodes;
  }

  /// 整棵树（树视图用），递归到系统文件为止。
  static Future<List<FileItem>> tree() async {
    final root = await rootDir();
    Future<List<FileItem>> walk(String dir, int depth) async {
      final nodes = await list(dir, baseDir: root);
      final items = <FileItem>[];
      for (final node in nodes) {
        // 进到作品内部就够了：素材/图谱等子目录同样递归，系统文件是叶子
        final children = node.isDirectory && !node.isSystem
            ? await walk(node.path, depth + 1)
            : const <FileItem>[];
        items.add(node.toItem(children: children));
      }
      return items;
    }

    return walk(root, 0);
  }

  static Future<int> _sizeOf(String dir) async {
    final entries = await listDirectory(dir);
    var total = 0;
    for (final e in entries) {
      total += e.isDirectory
          ? await _sizeOf(joinPath(dir, e.name))
          : e.size;
    }
    return total;
  }

  static String _relative(String root, String path) {
    final sep = separatorOf(root);
    final r = root.endsWith(sep) ? root.substring(0, root.length - 1) : root;
    if (path.length <= r.length) return '';
    var rel = path.substring(r.length);
    if (rel.startsWith(sep)) rel = rel.substring(sep.length);
    return rel.split(sep).join('/');
  }

  // ── 新建 ──

  /// 在当前目录新建文件夹。名字非法或已存在时返回 false。
  static Future<bool> createFolder(String parentDir, String name) async {
    final target = joinPath(parentDir, name);
    if (await pathExists(target)) return false;
    await ensureDirectory(target);
    return true;
  }

  /// 在当前目录新建文本文档。
  static Future<bool> createText(String parentDir, String name) async {
    final fileName = name.toLowerCase().endsWith('.txt') ? name : '$name.txt';
    return createTextFile(joinPath(parentDir, fileName), '');
  }

  // ── 导入 ──

  /// 把外部文件复制进目标目录。重名时自动加 (1)(2)，返回最终路径或 null。
  static Future<String?> importFile(String sourcePath, String targetDir) async {
    final name = sourcePath.split(RegExp(r'[\\/]')).last;
    if (name.isEmpty) return null;

    var candidate = joinPath(targetDir, name);
    var index = 1;
    while (await pathExists(candidate)) {
      final dot = name.lastIndexOf('.');
      final base = dot <= 0 ? name : name.substring(0, dot);
      final ext = dot <= 0 ? '' : name.substring(dot);
      candidate = joinPath(targetDir, '$base ($index)$ext');
      index++;
      if (index > 999) return null;
    }

    final ok = await copyFile(sourcePath, candidate);
    return ok ? candidate : null;
  }

  // ── 改名 ──

  static Future<bool> rename(FileNode node, String newName) async {
    final parent = _parentOf(node.path);
    final target = joinPath(parent, newName);
    if (target == node.path) return true;
    return renamePath(node.path, target);
  }

  static String _parentOf(String path) {
    final sep = separatorOf(path);
    final index = path.lastIndexOf(sep);
    return index <= 0 ? path : path.substring(0, index);
  }

  // ── 删除（进回收站）──

  static String _stamp(DateTime t) {
    String p(int v, [int n = 2]) => v.toString().padLeft(n, '0');
    return '${p(t.year, 4)}${p(t.month)}${p(t.day)}-${p(t.hour)}${p(t.minute)}${p(t.second)}';
  }

  /// 移入回收站，返回回收站里的路径；失败返回 null。
  static Future<String?> moveToTrash(FileNode node) async {
    final stampDir = joinPath(await ProjectStorage.trashRoot(), _stamp(DateTime.now()));
    // 用 URL 编码把相对路径压成一个文件名，整条记录始终是一个可整体移动的对象
    final dataRoot = await ProjectStorage.dataRoot();
    final encoded = Uri.encodeComponent(_relative(dataRoot, node.path));
    final dest = joinPath(stampDir, encoded);
    if (await pathExists(dest)) return null;
    final ok = await moveDirectory(node.path, dest) ||
        await renamePath(node.path, dest);
    return ok ? dest : null;
  }

  /// 列出回收站。
  static Future<List<TrashEntry>> listTrash() async {
    final trashRoot = await ProjectStorage.trashRoot();
    final entries = <TrashEntry>[];
    for (final stamp in await listSubDirectories(trashRoot)) {
      final deletedAt = _parseStamp(stamp) ?? DateTime.now();
      final stampDir = joinPath(trashRoot, stamp);
      for (final row in await listDirectory(stampDir)) {
        final relative = Uri.decodeComponent(row.name);
        final parts = relative.split('/');
        entries.add(TrashEntry(
          name: parts.last,
          relativePath: relative,
          trashPath: joinPath(stampDir, row.name),
          isDirectory: row.isDirectory,
          deletedAt: deletedAt,
        ));
      }
    }
    entries.sort((a, b) => b.deletedAt.compareTo(a.deletedAt));
    return entries;
  }

  /// 恢复到原位置；原位置已有同名对象时返回 false，不覆盖。
  static Future<bool> restore(TrashEntry entry) async {
    final root = await ProjectStorage.dataRoot();
    final target = joinPath(root, entry.relativePath.replaceAll('/', separatorOf(root)));
    if (await pathExists(target)) return false;
    final ok = await moveDirectory(entry.trashPath, target) ||
        await renamePath(entry.trashPath, target);
    if (!ok) return false;
    await _pruneEmptyStampDir(entry.trashPath);
    return true;
  }

  static Future<void> deleteForever(TrashEntry entry) async {
    await deletePath(entry.trashPath);
    await _pruneEmptyStampDir(entry.trashPath);
  }

  static Future<void> clearTrash() async {
    await deleteDirectory(await ProjectStorage.trashRoot());
  }

  /// 时间戳目录空了就删掉，回收站里不堆空壳。
  static Future<void> _pruneEmptyStampDir(String path) async {
    final parent = _parentOf(path);
    if ((await listDirectory(parent)).isEmpty) {
      await deleteDirectory(parent);
    }
  }

  static DateTime? _parseStamp(String stamp) {
    final match = RegExp(r'^(\d{4})(\d{2})(\d{2})-(\d{2})(\d{2})(\d{2})$').firstMatch(stamp);
    if (match == null) return null;
    int at(int i) => int.tryParse(match.group(i) ?? '') ?? 0;
    return DateTime(at(1), at(2), at(3), at(4), at(5), at(6));
  }

  // ── 其他 ──

  static Future<bool> openInExplorer(FileNode node) =>
      openInSystemFileManager(node.path);
}
