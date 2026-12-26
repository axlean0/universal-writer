import 'dart:async';

// 作品数据入口（EditorRepository）。
//
// 现在它只是 DocumentStore 的门面：方法签名保持不变，页面调用处几乎不用改。
// 数据只存在 DocumentStore 一份，页面不要自己再存一份。
//
// 结构性改动（新建/重命名/删除卷章）默认**不进撤销栈**——作者决定撤销只作用于
// 文字。命令实现仍在（`document_commands.dart`），把 kUndoStructuralChanges
// 改成 true 就能一起纳入撤销。
import '../models/editor_models.dart';
import 'document_commands.dart';
import 'document_store.dart';
import 'editor_trash.dart';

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
    if (kUndoStructuralChanges) {
      _store.pushCommand(
          AddVolumeCommand(volume: volume, index: book.volumes.length - 1));
    } else {
      _store.markDirty();
    }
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
      if (kUndoStructuralChanges) {
        _store.pushCommand(AddChapterCommand(
          volumeId: volumeId,
          chapter: chapter,
          index: v.chapters.length - 1,
        ));
      } else {
        _store.markDirty();
      }
      return;
    }
  }

  void renameChapter(String chapterId, String newName) {
    final c = chapterById(chapterId);
    if (c == null || c.title == newName) return;
    final before = c.title;
    c.title = newName;
    if (kUndoStructuralChanges) {
      _store.pushCommand(RenameChapterCommand(
        chapterId: chapterId,
        before: before,
        after: newName,
      ));
    } else {
      _store.markDirty();
    }
  }

  void renameVolume(String volumeId, String newName) {
    final v = volumeById(volumeId);
    if (v == null || v.title == newName) return;
    final before = v.title;
    v.title = newName;
    if (kUndoStructuralChanges) {
      _store.pushCommand(RenameVolumeCommand(
        volumeId: volumeId,
        before: before,
        after: newName,
      ));
    } else {
      _store.markDirty();
    }
  }

  void deleteChapter(String chapterId) {
    if (!_store.isOpen) return;
    for (final v in _store.book.volumes) {
      final index = v.chapters.indexWhere((c) => c.id == chapterId);
      if (index < 0) continue;
      final chapter = v.chapters.removeAt(index);
      final dir = _store.bookDir;
      if (dir != null) {
        unawaited(EditorTrashStore.add(
          dir,
          EditorTrashItem(
            id: 'trash_${DateTime.now().microsecondsSinceEpoch}',
            kind: 'chapter',
            name: chapter.title,
            detail: '所属卷「${v.title}」· 第 ${index + 1} 章',
            deletedAt: DateTime.now(),
            data: {
              'chapter': chapterToJson(chapter),
              'volumeId': v.id,
              'volumeTitle': v.title,
              'index': index,
            },
          ),
        ));
      }
      if (kUndoStructuralChanges) {
        _store.pushCommand(DeleteChapterCommand(
          volumeId: v.id,
          chapter: chapter,
          index: index,
        ));
      } else {
        // 结构操作不进撤销栈，但要把栈里针对这一章的文字命令清掉
        _store.dropHistoryFor([chapterId]);
        _store.markDirty();
      }
      return;
    }
  }

  /// 从编辑器回收站恢复一条记录；恢复成功返回 true。
  bool restoreTrashItem(EditorTrashItem item) {
    if (!_store.isOpen) return false;
    final book = _store.book;

    try {
      if (item.kind == 'card') {
        final raw = item.data['card'];
        if (raw is! Map) return false;
        return _store.restoreCardFromJson(Map<String, dynamic>.from(raw)) != null;
      }

      if (item.kind == 'volume') {
        final raw = item.data['volume'];
        if (raw is! Map) return false;
        final volume = volumeFromJson(Map<String, dynamic>.from(raw));
        // ID 已被占用就换新卷
        var target = volume;
        if (book.volumes.any((v) => v.id == volume.id)) {
          target = Volume(id: _store.ids.nextVolumeId(), title: volume.title,
              chapters: volume.chapters, dramaOutline: volume.dramaOutline,
              order: volume.order);
        }
        final index = ((item.data['index'] as num?)?.toInt() ?? book.volumes.length)
            .clamp(0, book.volumes.length);
        book.volumes.insert(index, target);
        _store.markDirty();
        return true;
      }

      if (item.kind == 'chapter') {
        final raw = item.data['chapter'];
        if (raw is! Map) return false;
        var chapter = chapterFromJson(Map<String, dynamic>.from(raw));

        // 找原卷；原卷没了就放进第一卷，再没有就新建一个
        Volume? volume;
        final wantVolume = item.data['volumeId'] as String?;
        for (final v in book.volumes) {
          if (v.id == wantVolume) { volume = v; break; }
        }
        if (volume == null) {
          if (book.volumes.isEmpty) {
            volume = Volume(id: _store.ids.nextVolumeId(),
                title: (item.data['volumeTitle'] as String?) ?? '恢复的卷',
                order: 0, chapters: []);
            book.volumes.add(volume);
          } else {
            volume = book.volumes.first;
          }
        }
        if (volume.chapters.any((c) => c.id == chapter.id)) {
          chapter = Chapter(id: _store.ids.nextChapterId(), title: chapter.title,
              body: chapter.body, dramaOutline: chapter.dramaOutline,
              wordCount: chapter.wordCount, order: chapter.order);
        }
        final index = ((item.data['index'] as num?)?.toInt() ?? volume.chapters.length)
            .clamp(0, volume.chapters.length);
        volume.chapters.insert(index, chapter);
        _store.markDirty();
        return true;
      }
    } catch (_) {
      return false;
    }
    return false;
  }

  void deleteVolume(String volumeId) {
    if (!_store.isOpen) return;
    final book = _store.book;
    final index = book.volumes.indexWhere((v) => v.id == volumeId);
    if (index < 0) return;
    final volume = book.volumes.removeAt(index);
    final dir = _store.bookDir;
    if (dir != null) {
      unawaited(EditorTrashStore.add(
        dir,
        EditorTrashItem(
          id: 'trash_${DateTime.now().microsecondsSinceEpoch}',
          kind: 'volume',
          name: volume.title,
          detail: '含 ${volume.chapters.length} 章',
          deletedAt: DateTime.now(),
          data: {'volume': volumeToJson(volume), 'index': index},
        ),
      ));
    }
    if (kUndoStructuralChanges) {
      _store.pushCommand(DeleteVolumeCommand(volume: volume, index: index));
    } else {
      _store.dropHistoryFor(volume.chapters.map((c) => c.id));
      _store.markDirty();
    }
  }
}
