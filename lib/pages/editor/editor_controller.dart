// 编辑器状态内核：六种模式、当前选中、三区展开状态、字数、计时、只读。
//
// 引入它的目的：原来「当前模式」是靠「右侧面板标签 == 卡片」这类隐式规则拼出来的，
// 两处状态各存一份（shell 和 right_panel 各有一个 tabIndex）。现在统一由这里持有，
// 界面只读它、只通过它改。
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/editor_repository.dart';
import '../../data/word_count.dart';
import '../../models/editor_models.dart';

/// 编辑器六种模式：正文/剧作 × 大纲/卡片/图谱。
enum EditorPaneMode {
  bodyOutline,
  bodyCard,
  bodyGraph,
  dramaOutline,
  dramaCard,
  dramaGraph;

  bool get isBody => index < 3;

  bool get isDrama => !isBody;

  /// 对应右侧面板的标签序号：0=大纲 1=卡片 2=图谱。
  int get tabIndex => index % 3;

  /// 由「正文/剧作 + 右栏标签」组合出模式。
  static EditorPaneMode of({required bool body, required int tab}) {
    final safeTab = tab < 0 || tab > 2 ? 0 : tab;
    return values[(body ? 0 : 3) + safeTab];
  }
}

/// 右侧面板标签序号常量，避免各处写魔法数字。
class EditorTab {
  static const outline = 0;
  static const card = 1;
  static const graph = 2;
}

class EditorController extends ChangeNotifier {
  // ── 模式与选中 ──

  EditorPaneMode _mode = EditorPaneMode.bodyOutline;
  EditorPaneMode get mode => _mode;

  bool get isBodyMode => _mode.isBody;

  /// 对应 [EditorMode]，左侧树顶部的正文/剧作开关用。
  EditorMode get editorMode => _mode.isBody ? EditorMode.body : EditorMode.drama;

  String? activeChapterId;
  String? activeVolumeId;

  // ── 三区与显示状态 ──

  bool topVisible = true;
  bool leftVisible = true;
  bool rightVisible = true;
  bool readOnly = false;
  bool quickViewExpanded = false;

  // ── 统计 ──

  int wordCount = 0;
  int elapsedSeconds = 0;

  Timer? _clock;

  // ── 数据 ──

  EditorBook get book => EditorRepository.i.current;

  /// 按 ID 找章节（搜索跳转、替换用）。
  Chapter? chapterById(String id) {
    for (final v in book.volumes) {
      for (final c in v.chapters) {
        if (c.id == id) return c;
      }
    }
    return null;
  }

  Chapter? get activeChapter {
    final id = activeChapterId;
    if (id == null) return null;
    return EditorRepository.i.chapterById(id);
  }

  Volume? get activeVolume {
    final id = activeVolumeId;
    if (id != null) return EditorRepository.i.volumeById(id);
    final chapterId = activeChapterId;
    if (chapterId == null) return null;
    for (final v in book.volumes) {
      if (v.chapters.any((c) => c.id == chapterId)) return v;
    }
    return null;
  }

  // ── 模式切换 ──

  void setMode(EditorPaneMode next) {
    if (next == _mode) return;
    _mode = next;
    // 正文看正文、剧作看大纲，切模式后字数口径跟着换
    syncWordCountFromCurrentContent();
    notifyListeners();
  }

  /// 左侧树顶部的正文/剧作开关。
  void setBodyMode(bool body) => setMode(EditorPaneMode.of(body: body, tab: _mode.tabIndex));

  /// 右侧面板标签。
  void setTab(int tab) => setMode(EditorPaneMode.of(body: _mode.isBody, tab: tab));

  // ── 选中 ──

  /// 右侧功能栏的字数：
  /// - 正文模式：当前章正文总字数；
  /// - 剧作模式：当前编辑的总纲 / 卷纲 / 章纲字数。
  void syncWordCountFromCurrentContent() {
    if (_mode.isDrama) {
      final chapter = activeChapter;
      if (chapter != null) {
        wordCount = countWords(chapter.dramaOutline);
      } else {
        final volume = activeVolume;
        if (volume != null) {
          wordCount = countWords(volume.dramaOutline);
        } else {
          wordCount = countWords(book.dramaOutline);
        }
      }
      return;
    }
    final chapter = activeChapter;
    wordCount = chapter == null ? 0 : countWords(chapter.body);
  }

  void selectChapter(String chapterId) {
    activeChapterId = chapterId;
    // 顺手记住这一章属于哪一卷：搜索「当前卷」和剧作模式都要用
    for (final v in book.volumes) {
      if (v.chapters.any((c) => c.id == chapterId)) {
        activeVolumeId = v.id;
        break;
      }
    }
    syncWordCountFromCurrentContent();
    notifyListeners();
  }

  /// 选中整卷。只有剧作模式需要「卷」这个层级；正文模式下点卷名只做展开/收起。
  void selectVolume(String volumeId) {
    if (!_mode.isDrama) return;
    activeVolumeId = volumeId;
    activeChapterId = null;
    syncWordCountFromCurrentContent();
    notifyListeners();
  }

  void selectBook() {
    activeChapterId = null;
    activeVolumeId = null;
    syncWordCountFromCurrentContent();
    notifyListeners();
  }

  // ── 三区与显示 ──

  void toggleTop() {
    topVisible = !topVisible;
    notifyListeners();
  }

  void toggleLeft() {
    leftVisible = !leftVisible;
    notifyListeners();
  }

  void toggleRight() {
    rightVisible = !rightVisible;
    notifyListeners();
  }

  void toggleReadOnly() {
    readOnly = !readOnly;
    notifyListeners();
  }

  void toggleQuickView() {
    quickViewExpanded = !quickViewExpanded;
    notifyListeners();
  }

  /// 是否处于专注模式（上下左右都收起了）。
  bool get isFocus => !topVisible && !leftVisible && !rightVisible;

  /// 专注模式：三区全收起，只留中间工作区。
  void enterFocus() {
    topVisible = false;
    leftVisible = false;
    rightVisible = false;
    notifyListeners();
  }

  /// 退出专注：三区恢复显示。
  void exitFocus() {
    topVisible = true;
    leftVisible = true;
    rightVisible = true;
    notifyListeners();
  }

  // ── 统计 ──

  void setWordCount(int value) {
    if (wordCount == value) return;
    wordCount = value;
    notifyListeners();
  }

  /// 进入编辑器即开始计时，切章不重置。
  void startClock() {
    _clock?.cancel();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      elapsedSeconds++;
      notifyListeners();
    });
  }

  void stopClock() {
    _clock?.cancel();
    _clock = null;
  }

  @override
  void dispose() {
    stopClock();
    super.dispose();
  }
}
