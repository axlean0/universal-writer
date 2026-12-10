// 作品数据入口（EditorRepository）。
//
// 现在它只是 DocumentStore 的门面：方法签名保持不变，页面调用处几乎不用改。
// 数据只存在 DocumentStore 一份，页面不要自己再存一份。
import '../models/editor_models.dart';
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
    book.volumes.add(Volume(
      id: _store.ids.nextVolumeId(),
      title: name,
      chapters: <Chapter>[],
      order: book.volumes.length,
    ));
    _store.markDirty();
  }

  void addChapter(String volumeId, String name) {
    final book = _store.book;
    for (final v in book.volumes) {
      if (v.id != volumeId) continue;
      v.chapters.add(Chapter(
        id: _store.ids.nextChapterId(),
        title: name,
        order: v.chapters.length,
      ));
      _store.markDirty();
      return;
    }
  }

  void renameChapter(String chapterId, String newName) {
    final c = chapterById(chapterId);
    if (c == null) return;
    c.title = newName;
    _store.markDirty();
  }

  void renameVolume(String volumeId, String newName) {
    final v = volumeById(volumeId);
    if (v == null) return;
    v.title = newName;
    _store.markDirty();
  }

  void deleteChapter(String chapterId) {
    if (!_store.isOpen) return;
    for (final v in _store.book.volumes) {
      v.chapters.removeWhere((c) => c.id == chapterId);
    }
    _store.markDirty();
  }

  void deleteVolume(String volumeId) {
    if (!_store.isOpen) return;
    _store.book.volumes.removeWhere((v) => v.id == volumeId);
    _store.markDirty();
  }
}
