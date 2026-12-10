// 作品数据入口（EditorRepository）。
//
// 现在它只是 DocumentStore 的门面：方法签名保持不变，页面调用处几乎不用改。
// 数据只存在 DocumentStore 一份，页面不要自己再存一份。
//
// 结构性改动（新建/重命名/删除卷章）在这里顺手记一条命令，
// 这样撤销/重做就能覆盖卷章结构，而不只是正文文本。
import '../models/editor_models.dart';
import 'document_commands.dart';
import 'document_store.dart';

class EditorRepository {
  EditorRepository._();
  static final EditorRepository i = EditorRepository._();

  DocumentStore get _store => DocumentStore.i;

  /// 当前作品。只有在编辑器里（作品已打开）才允许调用。
  EditorBook get current => _store.book;

  Chapter? chapterById(String id) {
    if (!_store.isOpen) return null;
    for (final v in _store.book.volumes) {
      for (final c in v.chapters) {
        if (c.id == id) return c;
      }
    }
    return null;
  }

  Volume? volumeById(String id) {
    if (!_store.isOpen) return null;
    for (final v in _store.book.volumes) {
      if (v.id == id) return v;
    }
    return null;
  }

  void addVolume(String name) {
    final book = _store.book;
    final volume = Volume(
      id: _store.ids.nextVolumeId(),
      title: name,
      chapters: <Chapter>[],
      order: book.volumes.length,
    );
    book.volumes.add(volume);
    _store.pushCommand(AddVolumeCommand(volume: volume, index: book.volumes.length - 1));
  }

  void addChapter(String volumeId, String name) {
    final book = _store.book;
    for (final v in book.volumes) {
      if (v.id != volumeId) continue;
      final chapter = Chapter(
        id: _store.ids.nextChapterId(),
        title: name,
        order: v.chapters.length,
      );
      v.chapters.add(chapter);
      _store.pushCommand(AddChapterCommand(
        volumeId: volumeId,
        chapter: chapter,
        index: v.chapters.length - 1,
      ));
      return;
    }
  }

  void renameChapter(String chapterId, String newName) {
    final c = chapterById(chapterId);
    if (c == null || c.title == newName) return;
    final before = c.title;
    c.title = newName;
    _store.pushCommand(RenameChapterCommand(
      chapterId: chapterId,
      before: before,
      after: newName,
    ));
  }

  void renameVolume(String volumeId, String newName) {
    final v = volumeById(volumeId);
    if (v == null || v.title == newName) return;
    final before = v.title;
    v.title = newName;
    _store.pushCommand(RenameVolumeCommand(
      volumeId: volumeId,
      before: before,
      after: newName,
    ));
  }

  void deleteChapter(String chapterId) {
    if (!_store.isOpen) return;
    for (final v in _store.book.volumes) {
      final index = v.chapters.indexWhere((c) => c.id == chapterId);
      if (index < 0) continue;
      final chapter = v.chapters.removeAt(index);
      _store.pushCommand(DeleteChapterCommand(
        volumeId: v.id,
        chapter: chapter,
        index: index,
      ));
      return;
    }
  }

  void deleteVolume(String volumeId) {
    if (!_store.isOpen) return;
    final book = _store.book;
    final index = book.volumes.indexWhere((v) => v.id == volumeId);
    if (index < 0) return;
    final volume = book.volumes.removeAt(index);
    _store.pushCommand(DeleteVolumeCommand(volume: volume, index: index));
  }
}
