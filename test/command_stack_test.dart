// 文档级撤销/重做命令栈的单元测试（缺陷 6.8 的验收）。
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/command_stack.dart';
import 'package:universal_writer/data/document_commands.dart';
import 'package:universal_writer/models/editor_models.dart';

EditorBook _book() => EditorBook(
      id: 'book_001',
      title: '测试',
      volumes: [
        Volume(id: 'v1', title: '第一卷', order: 0, chapters: [
          Chapter(id: 'c1', title: '第一章', order: 0, body: '原来的字'),
        ]),
        Volume(id: 'v2', title: '第二卷', order: 1, chapters: []),
      ],
    );

Chapter _c1(EditorBook book) => book.volumes.first.chapters.first;

void main() {
  test('正文改动：撤销回到改动前，重做回到改动后', () {
    final book = _book();
    final stack = CommandStack();

    _c1(book).body = '改后的字';
    stack.push(TextEditCommand(
      chapterId: 'c1',
      beforeTitle: '第一章',
      beforeBody: '原来的字',
      afterTitle: '第一章',
      afterBody: '改后的字',
    ));

    expect(stack.canUndo, isTrue);
    stack.undo(book);
    expect(_c1(book).body, '原来的字');
    expect(_c1(book).wordCount, 4); // 字数跟着重算

    stack.redo(book);
    expect(_c1(book).body, '改后的字');
  });

  test('连续输入合并成一条命令', () {
    final book = _book();
    final stack = CommandStack();

    stack.push(TextEditCommand(
        chapterId: 'c1', beforeTitle: '第一章', beforeBody: 'a',
        afterTitle: '第一章', afterBody: 'ab'));
    stack.push(TextEditCommand(
        chapterId: 'c1', beforeTitle: '第一章', beforeBody: 'ab',
        afterTitle: '第一章', afterBody: 'abc'));

    expect(stack.undoDepth, 1);
    _c1(book).body = 'abc';
    stack.undo(book);
    // 一次撤销直接回到合并前的起点
    expect(_c1(book).body, 'a');
  });

  test('不同章节的改动不会合并', () {
    final stack = CommandStack();
    stack.push(TextEditCommand(
        chapterId: 'c1', beforeTitle: '', beforeBody: '', afterTitle: '', afterBody: 'x'));
    stack.push(TextEditCommand(
        chapterId: 'c2', beforeTitle: '', beforeBody: '', afterTitle: '', afterBody: 'y'));
    expect(stack.undoDepth, 2);
  });

  test('新建章节：撤销后消失，重做后回到原位置', () {
    final book = _book();
    final stack = CommandStack();
    final chapter = Chapter(id: 'c9', title: '第九章', order: 1);
    book.volumes.first.chapters.add(chapter);
    stack.push(AddChapterCommand(volumeId: 'v1', chapter: chapter, index: 1));

    stack.undo(book);
    expect(book.volumes.first.chapters.any((c) => c.id == 'c9'), isFalse);

    stack.redo(book);
    expect(book.volumes.first.chapters.map((c) => c.id).toList(), ['c1', 'c9']);
  });

  test('删除章节：撤销后按原位置插回，正文不丢', () {
    final book = _book();
    final stack = CommandStack();
    final removed = book.volumes.first.chapters.removeAt(0);
    stack.push(DeleteChapterCommand(volumeId: 'v1', chapter: removed, index: 0));

    stack.undo(book);
    expect(book.volumes.first.chapters.single.id, 'c1');
    expect(_c1(book).body, '原来的字');
  });

  test('重命名卷 / 章节可撤销', () {
    final book = _book();
    final stack = CommandStack();

    book.volumes.first.title = '新卷名';
    stack.push(RenameVolumeCommand(volumeId: 'v1', before: '第一卷', after: '新卷名'));
    stack.undo(book);
    expect(book.volumes.first.title, '第一卷');

    _c1(book).title = '新章名';
    stack.push(RenameChapterCommand(chapterId: 'c1', before: '第一章', after: '新章名'));
    stack.undo(book);
    expect(_c1(book).title, '第一章');
  });

  test('新建卷 / 删除卷可撤销重做', () {
    final book = _book();
    final stack = CommandStack();

    final volume = Volume(id: 'v9', title: '第九卷', order: 2);
    book.volumes.add(volume);
    stack.push(AddVolumeCommand(volume: volume, index: 2));
    stack.undo(book);
    expect(book.volumes.any((v) => v.id == 'v9'), isFalse);
    stack.redo(book);
    expect(book.volumes.last.id, 'v9');

    final removed = book.volumes.removeLast();
    stack.push(DeleteVolumeCommand(volume: removed, index: 2));
    stack.undo(book);
    expect(book.volumes.last.id, 'v9');
  });

  test('撤销后再改动会清空重做栈', () {
    final book = _book();
    final stack = CommandStack();
    stack.push(RenameChapterCommand(chapterId: 'c1', before: '第一章', after: 'A'));
    stack.undo(book);
    expect(stack.canRedo, isTrue);

    stack.push(RenameChapterCommand(chapterId: 'c1', before: '第一章', after: 'B'));
    expect(stack.canRedo, isFalse);
  });

  test('命令栈有深度上限，旧的先丢', () {
    final stack = CommandStack(maxDepth: 3);
    for (var i = 0; i < 10; i++) {
      stack.push(RenameChapterCommand(chapterId: 'c1', before: 'x$i', after: 'y$i'));
    }
    expect(stack.undoDepth, 3);
  });

  test('空栈撤销/重做返回 false，不抛异常', () {
    final stack = CommandStack();
    expect(stack.undo(_book()), isFalse);
    expect(stack.redo(_book()), isFalse);
  });
}
