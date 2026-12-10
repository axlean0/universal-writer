// 具体的文档命令：正文文本、卷章结构。
//
// 命令里保存的是「改动前后的值」和必要的定位信息（卷 ID、章对象、插入位置），
// 撤销/重做都通过 ID 重新定位，不依赖对象是否还挂在树上。
import '../models/editor_models.dart';
import 'command_stack.dart';
import 'word_count.dart';

/// 正文/标题改动。
///
/// 连续输入会合并成一条：编辑器按「停手 0.6 秒」提交一次，
/// 合并时保留最早的 before、更新最新的 after。
class TextEditCommand extends DocumentCommand {
  final String chapterId;
  final String beforeTitle;
  final String beforeBody;
  String afterTitle;
  String afterBody;

  TextEditCommand({
    required this.chapterId,
    required this.beforeTitle,
    required this.beforeBody,
    required this.afterTitle,
    required this.afterBody,
  });

  @override
  String get label => '正文改动';

  @override
  void apply(EditorBook book) {
    final chapter = _find(book, chapterId);
    if (chapter == null) return;
    chapter.title = afterTitle;
    chapter.body = afterBody;
    chapter.wordCount = countWords(afterBody);
  }

  @override
  void revert(EditorBook book) {
    final chapter = _find(book, chapterId);
    if (chapter == null) return;
    chapter.title = beforeTitle;
    chapter.body = beforeBody;
    chapter.wordCount = countWords(beforeBody);
  }

  @override
  bool mergeWith(DocumentCommand previous) {
    if (previous is! TextEditCommand) return false;
    if (previous.chapterId != chapterId) return false;
    previous.afterTitle = afterTitle;
    previous.afterBody = afterBody;
    return true;
  }
}

class RenameChapterCommand extends DocumentCommand {
  final String chapterId;
  final String before;
  final String after;

  RenameChapterCommand({required this.chapterId, required this.before, required this.after});

  @override
  String get label => '重命名章节';

  @override
  void apply(EditorBook book) => _find(book, chapterId)?.title = after;

  @override
  void revert(EditorBook book) => _find(book, chapterId)?.title = before;
}

class AddChapterCommand extends DocumentCommand {
  final String volumeId;
  final Chapter chapter;
  final int index;

  AddChapterCommand({
    required this.volumeId,
    required this.chapter,
    required this.index,
  });

  @override
  String get label => '新建章节';

  @override
  void apply(EditorBook book) {
    final volume = _volume(book, volumeId);
    if (volume == null) return;
    if (volume.chapters.any((c) => c.id == chapter.id)) return;
    volume.chapters.insert(index.clamp(0, volume.chapters.length), chapter);
  }

  @override
  void revert(EditorBook book) {
    final volume = _volume(book, volumeId);
    volume?.chapters.removeWhere((c) => c.id == chapter.id);
  }
}

class DeleteChapterCommand extends DocumentCommand {
  final String volumeId;
  final Chapter chapter;
  final int index;

  DeleteChapterCommand({required this.volumeId, required this.chapter, required this.index});

  @override
  String get label => '删除章节';

  @override
  void apply(EditorBook book) {
    _volume(book, volumeId)?.chapters.removeWhere((c) => c.id == chapter.id);
  }

  @override
  void revert(EditorBook book) {
    final volume = _volume(book, volumeId);
    if (volume == null) return;
    if (volume.chapters.any((c) => c.id == chapter.id)) return;
    volume.chapters.insert(index.clamp(0, volume.chapters.length), chapter);
  }
}

class RenameVolumeCommand extends DocumentCommand {
  final String volumeId;
  final String before;
  final String after;

  RenameVolumeCommand({required this.volumeId, required this.before, required this.after});

  @override
  String get label => '重命名卷';

  @override
  void apply(EditorBook book) => _volume(book, volumeId)?.title = after;

  @override
  void revert(EditorBook book) => _volume(book, volumeId)?.title = before;
}

class AddVolumeCommand extends DocumentCommand {
  final Volume volume;
  final int index;

  AddVolumeCommand({required this.volume, required this.index});

  @override
  String get label => '新建卷';

  @override
  void apply(EditorBook book) {
    if (book.volumes.any((v) => v.id == volume.id)) return;
    book.volumes.insert(index.clamp(0, book.volumes.length), volume);
  }

  @override
  void revert(EditorBook book) =>
      book.volumes.removeWhere((v) => v.id == volume.id);
}

class DeleteVolumeCommand extends DocumentCommand {
  final Volume volume;
  final int index;

  DeleteVolumeCommand({required this.volume, required this.index});

  @override
  String get label => '删除卷';

  @override
  void apply(EditorBook book) => book.volumes.removeWhere((v) => v.id == volume.id);

  @override
  void revert(EditorBook book) {
    if (book.volumes.any((v) => v.id == volume.id)) return;
    book.volumes.insert(index.clamp(0, book.volumes.length), volume);
  }
}

Chapter? _find(EditorBook book, String chapterId) {
  for (final v in book.volumes) {
    for (final c in v.chapters) {
      if (c.id == chapterId) return c;
    }
  }
  return null;
}

Volume? _volume(EditorBook book, String volumeId) {
  for (final v in book.volumes) {
    if (v.id == volumeId) return v;
  }
  return null;
}
