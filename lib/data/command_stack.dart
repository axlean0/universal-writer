// 文档级撤销/重做命令栈。
//
// 原来的撤销只是「当前编辑器的文本快照 + 3 秒节流」：不覆盖卷章结构操作、
// 节流期内的输入撤不掉、长文本还吃内存（缺陷 6.8）。
// 这里改成记录「改了什么 + 怎么反做」，撤销范围覆盖正文、卷章结构。
//
// 约定：命令是「事后记录」——数据已经改好了，栈只负责记下如何反做，
// 因此 push 不再重复执行命令。

import '../models/editor_models.dart';
import 'settings_store.dart';

abstract class DocumentCommand {
  /// 给界面/日志看的名字。
  String get label;

  /// 重做：把改动再做一遍。撤销后调用。
  void apply(EditorBook book);

  /// 撤销：把改动还原。
  void revert(EditorBook book);
}

class CommandStack {
  CommandStack({int? maxDepth}) : _maxDepth = maxDepth; // ignore: prefer_initializing_formals

  final int? _maxDepth;

  /// 撤销步数上限：没显式指定时跟着「设置 → 历史记录保留条数」走。
  int get maxDepth =>
      _maxDepth ?? SettingsStore.i.value.undoLimit.clamp(10, 500);


  final List<DocumentCommand> _undo = <DocumentCommand>[];
  final List<DocumentCommand> _redo = <DocumentCommand>[];

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  int get undoDepth => _undo.length;

  /// 记录一条已经发生的改动。
  ///
  /// 不做合并：编辑器已经按「停手 0.4 秒」把输入切成一段一段，
  /// 一段就是一步撤销。合并会让一次撤销吃掉整场输入，而且合并方向一旦写反，
  /// 栈里留下的是旧的 after（redo 只能回到半截）——这是踩过的坑，别再合。
  void push(DocumentCommand command) {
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

  /// 丢弃满足条件的命令（两个栈都清）。
  ///
  /// 用在一个章/卷被删掉之后：栈里针对它的文字命令已经无处可撤，
  /// 留着只会让「撤销」按下去没反应。
  void purgeWhere(bool Function(DocumentCommand command) test) {
    _undo.removeWhere(test);
    _redo.removeWhere(test);
  }
}
