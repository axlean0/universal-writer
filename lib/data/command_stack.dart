// 文档级撤销/重做命令栈。
//
// 原来的撤销只是「当前编辑器的文本快照 + 3 秒节流」：不覆盖卷章结构操作、
// 节流期内的输入撤不掉、长文本还吃内存（缺陷 6.8）。
// 这里改成记录「改了什么 + 怎么反做」，撤销范围覆盖正文、卷章结构。
//
// 约定：命令是「事后记录」——数据已经改好了，栈只负责记下如何反做，
// 因此 push 不再重复执行命令。

import '../models/editor_models.dart';

abstract class DocumentCommand {
  /// 给界面/日志看的名字。
  String get label;

  /// 重做：把改动再做一遍。撤销后调用。
  void apply(EditorBook book);

  /// 撤销：把改动还原。
  void revert(EditorBook book);

  /// 与上一条命令合并（同一段连续输入不必每次敲键都进栈）。
  /// 返回 true 表示已并入，本条不再入栈。
  bool mergeWith(DocumentCommand previous) => false;
}

class CommandStack {
  CommandStack({this.maxDepth = 200});

  final int maxDepth;
  final List<DocumentCommand> _undo = <DocumentCommand>[];
  final List<DocumentCommand> _redo = <DocumentCommand>[];

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  int get undoDepth => _undo.length;

  /// 记录一条已经发生的改动。
  void push(DocumentCommand command) {
    if (_undo.isNotEmpty && _undo.last.mergeWith(command)) {
      _redo.clear();
      return;
    }
    _undo.add(command);
    if (_undo.length > maxDepth) _undo.removeAt(0);
    _redo.clear();
  }

  bool undo(EditorBook book) {
    if (_undo.isEmpty) return false;
    final command = _undo.removeLast();
    command.revert(book);
    _redo.add(command);
    return true;
  }

  bool redo(EditorBook book) {
    if (_redo.isEmpty) return false;
    final command = _redo.removeLast();
    command.apply(book);
    _undo.add(command);
    return true;
  }

  /// 切换作品时清空，避免把上一部作品的命令用在新作品上。
  void clear() {
    _undo.clear();
    _redo.clear();
  }
}
