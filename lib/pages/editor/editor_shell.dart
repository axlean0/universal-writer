import 'dart:async';
// 自研的 Card 模型与 Flutter 的 Card 组件同名，这里隐掉组件那个（本文件不用它）
import 'package:flutter/material.dart' hide Card;
import 'package:flutter/services.dart';
import '../../models/card_filter.dart';
import '../../models/card_model.dart';
import '../../models/editor_models.dart';
import '../../data/card_repository.dart';
import '../../data/document_commands.dart';
import '../../data/history_store.dart';
import '../../data/import_bridge.dart';
import '../../data/text_search.dart';
import '../../widgets/editor/editor_history_dialog.dart';
import '../../widgets/editor/editor_edge_handle.dart';
import '../../widgets/editor/editor_trash_dialog.dart';
import '../../data/document_store.dart';
import '../../data/stats_store.dart';
import '../../data/editor_repository.dart';
import '../../data/settings_store.dart';
import '../../theme/app_theme.dart';
import '../../widgets/editor/card_edit_dialog.dart';
import '../../widgets/editor/chapter_tree.dart';
import '../../widgets/editor/editor_top_bar.dart';
import '../../widgets/editor/editor_right_panel.dart';
import 'body_outline_page.dart';
import 'drama_outline_page.dart';
import 'drama_card_page.dart';
import 'editor_controller.dart';

class EditorShell extends StatefulWidget {
  final String bookId;

  /// 打开时停在哪个模式（从文件界面双击 剧作.json / 卡片.json 进来时用）。
  final EditorPaneMode initialMode;

  /// 从书架搜索进来时的定位参数：
  /// 正文命中定位章节/选词，大纲命中定位总纲/卷/章，卡片命中直接打开卡片。
  final String? initialChapterId;
  final String? initialChapterTitle;
  final String? initialVolumeId;
  final bool initialNoSelection;
  final int? initialBodyStart;
  final int? initialMatchLength;
  final String? initialCardId;

  const EditorShell({
    super.key,
    required this.bookId,
    this.initialMode = EditorPaneMode.bodyOutline,
    this.initialChapterId,
    this.initialChapterTitle,
    this.initialVolumeId,
    this.initialNoSelection = false,
    this.initialBodyStart,
    this.initialMatchLength,
    this.initialCardId,
  });

  @override
  State<EditorShell> createState() => _EditorShellState();
}

class _EditorShellState extends State<EditorShell> with WidgetsBindingObserver {
  final EditorController _c = EditorController();
  final GlobalKey<BodyOutlinePageState> _editorKey = GlobalKey();
  final GlobalKey<EditorTopBarState> _topBarKey = GlobalKey();
  final _searchCtrl = TextEditingController();
  final _replaceCtrl = TextEditingController();
  List<SearchHit> _searchHits = [];
  int _searchTruncated = 0;
  SearchScope _searchScope = SearchScope.work;
  final Set<String> _checked = {};

  /// 快速查看里手动选中的大纲/章节（null = 跟随当前章）
  QuickViewTarget? _quickViewTarget;

  /// 用来判断当前章节/卷/正文剧作是否切换，切换后自动回到跟随当前章
  String? _quickViewAnchor;

  /// 是否处于全屏（右侧栏图标跟着变）
  bool _isFullscreen = false;

  /// 悬停检测：左 / 右 / 顶部隐藏条（24px 宽，约一个字）的鼠标是否在条内
  bool _leftEdgeHover = false;
  bool _rightEdgeHover = false;
  bool _topEdgeHover = false;

  /// 卷/章范围下拉选中的目标（null = 当前）
  String? _scopeVolumeId;
  String? _scopeChapterId;
  String? _chapterFilterVolumeId;

  /// 卡片筛选条件：正文-卡片的「筛选」与剧作-卡片的「卡片统计」共用一份。
  CardFilter _cardFilter = CardFilter.all;

  /// 剧作-卡片的批量管理模式（由右侧功能格的「管理」按钮控制）。
  bool _cardManageMode = false;

  /// 右侧面板卡片区展示的卡片。
  /// 正文模式只看当前章关联的卡；剧作模式是中侧卡片管理区，右侧只做统计，这里给全集。
  List<Card> get _panelCards {
    var list = CardRepository.i.all;
    if (_c.mode.isBody) {
      final chapterId = _c.activeChapterId;
      if (chapterId != null) {
        list = list.where((c) => c.chapterRefs.contains(chapterId)).toList();
      }
    }
    return list.where(_cardFilter.matches).toList();
  }

  void _createCard() {
    showDialog(context: context, builder: (_) => CardEditDialog(
      onSave: (card) {
        CardRepository.i.add(card);
        setState(() {});
      },
    ));
  }

  // ── 中侧工作区：按显式模式枚举渲染 ──

  Widget _buildCenterEditor() {
    switch (_c.mode) {
      case EditorPaneMode.bodyOutline:
      case EditorPaneMode.bodyCard:
        // 正文-卡片：按《正文-卡片结构书》，中间依旧是正文编辑器，只有右侧变
        return _bodyEditor();
      case EditorPaneMode.bodyGraph:
      case EditorPaneMode.dramaGraph:
        return _graphPlaceholder();
      case EditorPaneMode.dramaOutline:
        return DramaOutlinePage(
          expandWidth: _c.isFocus,
          chapter: _c.activeChapter,
          volume: _c.activeVolume,
          readOnly: _c.readOnly,
          onEdited: () => DocumentStore.i.markDirty(),
          onWordCountChanged: (count) => _c.setWordCount(count),
        );
      case EditorPaneMode.dramaCard:
        return DramaCardPage(
          filter: _cardFilter,
          onFilterChanged: (f) => setState(() => _cardFilter = f),
          manageMode: _cardManageMode,
          onManageModeChanged: (v) => setState(() => _cardManageMode = v),
        );
    }
  }

  Widget _bodyEditor() {
    final chapter = _c.activeChapter;
    if (chapter == null) {
      return const Center(
        child: Text('请选择一个章节开始写作',
            style: TextStyle(color: AppColors.outline, fontSize: 15)),
      );
    }
    return BodyOutlinePage(
      key: _editorKey,
      chapter: chapter,
      readOnly: _c.readOnly,
      expandWidth: _c.isFocus,
      onWordCountChanged: (count) => _c.setWordCount(count),
      onEdited: () => DocumentStore.i.markDirty(),
      onTextCommitted: (beforeTitle, beforeBody, afterTitle, afterBody) {
        DocumentStore.i.pushCommand(TextEditCommand(
          chapterId: chapter.id,
          beforeTitle: beforeTitle,
          beforeBody: beforeBody,
          afterTitle: afterTitle,
          afterBody: afterBody,
        ));
      },
    );
  }

  // ── 撤销 / 重做 ──

  void _undo() {
    // 先把还没进栈的输入提交掉，否则刚打的这段撤不掉
    _editorKey.currentState?.commitPending();
    if (!DocumentStore.i.undo()) return;
    _afterHistoryChange();
  }

  void _redo() {
    if (!DocumentStore.i.redo()) return;
    _afterHistoryChange();
  }

  void _afterHistoryChange() {
    // 撤销可能改动正文，把模型里的内容灌回输入框
    _editorKey.currentState?.reloadFromModel();
    // 结构类撤销可能让当前选中章不再存在
    final id = _c.activeChapterId;
    if (id != null && EditorRepository.i.chapterById(id) == null) {
      _c.selectBook();
    }
    setState(() {});
  }

  /// 图谱两种模式：给一个明确的「未开发」占位，不再落到大纲页。
  Widget _graphPlaceholder() {
    return Center(
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(Icons.hub, size: 48, color: AppColors.outline.withAlpha(60)),
        const SizedBox(height: 8),
        Text('图谱功能开发中',
            style: TextStyle(fontSize: 13, color: AppColors.outline)),
      ]),
    );
  }

  // ── 快速查看内容 ──

  /// 当前快速查看实际显示的目标：手动选中的优先，否则跟随当前章节/卷。
  QuickViewTarget? get _quickViewSelection {
    final manual = _quickViewTarget;
    if (manual != null) return manual;
    final chapter = _c.activeChapter;
    if (chapter != null) return QuickViewTarget.chapter(chapter.id);
    if (!_c.mode.isDrama) {
      final volume = _c.activeVolume;
      if (volume != null) return QuickViewTarget.volume(volume.id);
      return const QuickViewTarget.book();
    }
    return null;
  }

  /// 右侧「快速查看」的内容：
  /// - 正文-大纲：显示剧作大纲（总纲 / 卷纲 / 章纲）；
  /// - 剧作-大纲：显示整章正文。
  ///
  /// 手动选了别的章节/卷只影响这里，不会切当前章节；当前章节一变就自动回到跟随当前章。
  String get _quickViewContent {
    final selection = _quickViewSelection;
    if (_c.mode.isDrama) {
      if (selection == null || selection.scope != QuickViewScope.chapter) {
        return '选择章节后显示正文';
      }
      final chapter = EditorRepository.i.chapterById(selection.chapterId ?? '');
      if (chapter == null) return '选择章节后显示正文';
      final text = chapter.body.trim();
      return text.isEmpty ? '本章正文还是空的' : text;
    }

    final scope = selection?.scope;
    if (scope == null || scope == QuickViewScope.book) {
      final text = _c.book.dramaOutline.trim();
      return text.isEmpty ? '还没有作品总纲' : text;
    }
    if (scope == QuickViewScope.volume) {
      final volume = EditorRepository.i.volumeById(selection!.volumeId ?? '');
      final text = volume?.dramaOutline.trim() ?? '';
      return text.isEmpty ? '这一卷还没有卷纲' : text;
    }
    final chapter = EditorRepository.i.chapterById(selection!.chapterId ?? '');
    final text = chapter?.dramaOutline.trim() ?? '';
    return text.isEmpty ? '本章还没有章纲' : text;
  }

  String? get _quickViewAnchorKey {
    if (!DocumentStore.i.isOpen) return null;
    return '${_c.mode.isDrama ? 'd' : 'b'}|${_c.book.id}|'
        '${_c.activeChapterId ?? ''}|${_c.activeVolumeId ?? ''}';
  }

  // ── 搜索 ──

  /// 当前章所在卷的 ID（不依赖 activeVolumeId，那个可能是空的）。
  String? get _currentVolumeId {
    final chapterId = _c.activeChapterId;
    if (chapterId == null) return _c.activeVolumeId;
    for (final v in _c.book.volumes) {
      for (final c in v.chapters) {
        if (c.id == chapterId) return v.id;
      }
    }
    return _c.activeVolumeId;
  }

  String get _currentVolumeTitle {
    final id = _currentVolumeId;
    for (final v in _c.book.volumes) {
      if (v.id == id) return v.title;
    }
    return '当前卷';
  }

  void _search(String q) {
    final result = searchBook(
      _c.book,
      SearchQuery(
        text: q,
        scope: _searchScope,
        volumeId: _searchScope == SearchScope.volume
            ? (_scopeVolumeId ?? _currentVolumeId)
            : _currentVolumeId,
        chapterId: _searchScope == SearchScope.chapter
            ? (_scopeChapterId ?? _c.activeChapterId)
            : _c.activeChapterId,
      ),
    );
    setState(() {
      _searchHits = result.hits;
      _searchTruncated = result.truncated;
      _checked.clear(); // 结果变了，之前的勾选作废
    });
  }

  void _setScope(SearchScope scope) {
    setState(() {
      _searchScope = scope;
      // 换范围时回到「当前卷 / 当前章」
      _scopeVolumeId = null;
      _scopeChapterId = null;
      _chapterFilterVolumeId = null;
    });
    _search(_searchCtrl.text);
  }

  /// 点结果：跳到那一章，并把光标定位到命中的词。
  void _jumpToHit(SearchHit hit) {
    _editorKey.currentState?.commitPending();
    unawaited(DocumentStore.i.saveNow());
    _c.selectChapter(hit.chapterId);
    if (hit.isTitleMatch) return;
    // 等这一章被渲染出来再定位
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _editorKey.currentState?.selectRange(hit.bodyStart, hit.matchLength);
    });
  }

  void _toggleChecked(SearchHit hit) {
    final key = hitKey(hit);
    setState(() {
      if (!_checked.remove(key)) _checked.add(key);
    });
  }

  /// 替换所有勾选的命中。
  void _replaceChecked() {
    final targets = _searchHits
        .where((h) => _checked.contains(hitKey(h)))
        .toList();
    if (targets.isEmpty) {
      _toast('先勾选要替换的条目');
      return;
    }
    // 记下每章替换前的正文，便于撤销
    final before = <String, String>{};
    for (final hit in targets) {
      final chapter = _c.chapterById(hit.chapterId);
      if (chapter != null) before[chapter.id] = chapter.body;
    }

    final count = replaceHits(_c.book, targets, _searchCtrl.text, _replaceCtrl.text);
    if (count == 0) {
      _toast('这些位置已经变了，重新搜索一下');
      return;
    }

    _editorKey.currentState?.reloadFromModel();
    for (final entry in before.entries) {
      final chapter = _c.chapterById(entry.key);
      if (chapter != null) {
        DocumentStore.i.recordChapterBodyEdit(chapter, previousBody: entry.value);
      }
    }
    unawaited(DocumentStore.i.saveNow());
    _search(_searchCtrl.text);
    _toast('已替换 $count 处');
  }

  /// 当前章全部替换。
  void _replaceAllInChapter() {
    final chapter = _c.chapterById(_c.activeChapterId ?? '');
    if (chapter == null) {
      _toast('先在左侧选中一章');
      return;
    }
    final before = chapter.body;
    final count =
        replaceAllInChapter(chapter, _searchCtrl.text, _replaceCtrl.text);
    if (count == 0) {
      _toast('当前章没有可替换的内容');
      return;
    }
    _commitEdit(chapter, previousBody: before);
    _search(_searchCtrl.text);
    _toast('已替换 $count 处');
  }

  /// 替换后：刷新编辑器内容、进撤销栈、落盘。
  void _commitEdit(Chapter chapter, {String? previousBody}) {
    _editorKey.currentState?.reloadFromModel();
    DocumentStore.i.recordChapterBodyEdit(chapter, previousBody: previousBody);
    unawaited(DocumentStore.i.saveNow());
    setState(() {});
  }

  /// 原生全屏（去边框铺满）；不支持时给个提示，不假装成功。
  Future<void> _toggleFullscreen() async {
    final fullscreen = await ImportBridge.toggleFullscreen();
    if (fullscreen == null) {
      if (mounted) _toast('当前环境不支持全屏');
      return;
    }
    // 记住状态：右侧栏按钮要显示成「全屏」还是「退出全屏」
    if (mounted) setState(() => _isFullscreen = fullscreen);
  }

  /// 切换左侧：先清掉悬停状态，避免收起后把手直接出现。
  void _toggleLeft() {
    setState(() {
      _leftEdgeHover = false;
      _rightEdgeHover = false;
      _topEdgeHover = false;
    });
    _c.toggleLeft();
  }

  void _toggleRight() {
    setState(() {
      _leftEdgeHover = false;
      _rightEdgeHover = false;
      _topEdgeHover = false;
    });
    _c.toggleRight();
  }

  void _toggleTop() {
    setState(() {
      _leftEdgeHover = false;
      _rightEdgeHover = false;
      _topEdgeHover = false;
    });
    _c.toggleTop();
  }

  /// 专注模式：收起三区；再点一次恢复。
  void _toggleFocus() {
    if (_c.isFocus) {
      _c.exitFocus();
    } else {
      _c.enterFocus();
    }
  }

  /// Esc：在专注模式里按一下退出。
  void _onEscape() {
    if (_c.isFocus) _c.exitFocus();
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  /// 编辑历史：只读列表（作者定的：不做搜索、不做回滚）。
  Future<void> _openHistory() async {
    final dir = DocumentStore.i.bookDir;
    if (dir == null) {
      _toast('这部作品还没保存到磁盘，暂时没有历史');
      return;
    }
    final entries = await HistoryStore.load(dir);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => EditorHistoryDialog(entries: entries),
    );
  }

  /// 编辑器回收站：本作品内删掉的章节 / 卷 / 卡片。
  Future<void> _openTrash() async {
    final dir = DocumentStore.i.bookDir;
    if (dir == null) {
      _toast('这部作品还没保存到磁盘，暂时没有回收站');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (_) => EditorTrashDialog(
        bookDir: dir,
        onChanged: () {
          _editorKey.currentState?.reloadFromModel();
          if (mounted) setState(() {});
        },
      ),
    );
    if (mounted) setState(() {});
  }

  // ── 选中 ──

  void _selectChapter(Chapter c) {
    if (c.id == _c.activeChapterId) return;
    // 切章前先落盘并提交这段输入，保证刚写的字立刻进文件、进撤销栈
    _editorKey.currentState?.commitPending();
    unawaited(DocumentStore.i.saveNow());
    _c.selectChapter(c.id);
  }

  // ── 生命周期 ──

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _c.addListener(_onControllerChanged);
    DocumentStore.i.addListener(_onStoreChanged);

    if (DocumentStore.i.isOpen) {
      final repo = EditorRepository.i;
      Chapter? chapter;
      if (!widget.initialNoSelection) {
        final id = widget.initialChapterId;
        if (id != null) chapter = repo.chapterById(id);
        final title = widget.initialChapterTitle;
        if (chapter == null && title != null && title.isNotEmpty) {
          for (final v in repo.current.volumes) {
            for (final c in v.chapters) {
              if (c.title == title) {
                chapter = c;
                break;
              }
            }
            if (chapter != null) break;
          }
        }
      }
      if (widget.initialNoSelection) {
        _c.activeChapterId = null;
        _c.activeVolumeId = null;
      } else if (chapter != null) {
        _c.activeChapterId = chapter.id;
      } else if (widget.initialVolumeId != null &&
          repo.volumeById(widget.initialVolumeId!) != null) {
        _c.activeChapterId = null;
        _c.activeVolumeId = widget.initialVolumeId;
      } else {
        final first =
            repo.current.volumes.firstOrNull?.chapters.firstOrNull;
        if (first != null) _c.activeChapterId = first.id;
      }
      _c.setMode(widget.initialMode);
    }
    _c.syncWordCountFromCurrentContent();
    _quickViewAnchor = _quickViewAnchorKey;
    _c.startClock();
    SettingsStore.i.addListener(_onSettingsChanged);
    if (widget.initialCardId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openInitialCard());
    }
    if (widget.initialBodyStart != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final start = widget.initialBodyStart;
        if (start == null) return;
        _editorKey.currentState?.selectRange(
            start, widget.initialMatchLength ?? 0);
      });
    }
  }

  /// 搜索卡片命中：进编辑器后把那张卡打开，用户能直接看到内容。
  void _openInitialCard() {
    if (!mounted) return;
    final id = widget.initialCardId;
    if (id == null) return;
    Card? card;
    for (final c in CardRepository.i.all) {
      if (c.id == id) {
        card = c;
        break;
      }
    }
    if (card == null) return;
    final target = card;
    showDialog<void>(
      context: context,
      builder: (_) => CardEditDialog(
        card: target,
        onSave: (edited) => setState(() => CardRepository.i.replace(edited)),
      ),
    );
  }

  void _onStoreChanged() {
    if (!mounted) return;
    // 撤销/重做、正文替换等可能改动当前文本；这里同步一次
    _c.syncWordCountFromCurrentContent();
    setState(() {});
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final anchor = _quickViewAnchorKey;
    final quickViewSelectionChanged = anchor != _quickViewAnchor;
    _quickViewAnchor = anchor;
    setState(() {
      // 当前章节/卷/正文剧作切换后，快速查看回到跟随当前章
      if (quickViewSelectionChanged) _quickViewTarget = null;
      // 离开剧作-卡片就退出管理模式，避免回来时底部管理栏还在
      if (_c.mode != EditorPaneMode.dramaCard) _cardManageMode = false;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 窗口被切走 / 关闭前立即落盘，防抖中的字不丢
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      unawaited(DocumentStore.i.saveNow());
    }
  }

  void _onSettingsChanged() {
    if (mounted) setState(() {}); // 改了字号/行高/页宽，编辑器立刻跟着变
  }

  @override
  void dispose() {
    SettingsStore.i.removeListener(_onSettingsChanged);
    WidgetsBinding.instance.removeObserver(this);
    _c.removeListener(_onControllerChanged);
    DocumentStore.i.removeListener(_onStoreChanged);
    // 记一笔本次编辑时长（统计界面的「累计时长」靠它）
    final minutes = _c.elapsedSeconds ~/ 60;
    if (minutes > 0) {
      unawaited(StatsStore.addMinutes(widget.bookId, minutes));
    }
    _c.dispose();
    _searchCtrl.dispose();
    // 退出编辑器立即落盘
    unawaited(DocumentStore.i.saveNow());
    super.dispose();
  }

  // ── 构建 ──

  @override
  Widget build(BuildContext context) {
    if (!DocumentStore.i.isOpen) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: const Center(
          child: Text('作品未打开',
              style: TextStyle(color: AppColors.outline, fontSize: 15)),
        ),
      );
    }

    return CallbackShortcuts(
      bindings: {
        // 只放真正实现了的快捷键，别摆样子
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _saveNow,
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true): () => _undo(),
        const SingleActivator(LogicalKeyboardKey.keyY, control: true): () => _redo(),
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
            _topBarKey.currentState?.focusSearch(),
        const SingleActivator(LogicalKeyboardKey.f11): _toggleFullscreen,
        const SingleActivator(LogicalKeyboardKey.escape): _onEscape,
      },
      child: Focus(autofocus: true, child: _buildScaffold()),
    );
  }

  Future<void> _saveNow() async {
    final ok = await DocumentStore.i.saveNow();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(ok ? '已保存' : '保存失败')),
    );
  }


  Widget _buildScaffold() {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(children: [
        // ── Main Row (bottom layer) ──
        Row(children: [
          if (_c.leftVisible)
            SizedBox(
              width: AppSpacing.sidebarWidth,
              child: ChapterTree(
                activeChapterId: _c.activeChapterId,
                activeVolumeId: _c.activeVolumeId,
                initialMode: _c.editorMode,
                showOutlineSuffix: _c.mode == EditorPaneMode.dramaOutline,
                onSelectChapter: _selectChapter,
                onSelectVolume: (v) => _c.selectVolume(v.id),
                onBack: () => Navigator.of(context).pop(),
                onChanged: () => setState(() {}),
                onModeChanged: (mode) => _c.setBodyMode(mode == EditorMode.body),
              ),
            ),
          if (!_c.leftVisible) const SizedBox(width: 8),

          Expanded(
            child: Column(children: [
              if (_c.topVisible)
                EditorTopBar(
                  key: _topBarKey,
                  searchCtrl: _searchCtrl,
                  replaceCtrl: _replaceCtrl,
                  searchHits: _searchHits,
                  searchTruncated: _searchTruncated,
                  searchScope: _searchScope,
                  volumes: _c.book.volumes,
                  scopeVolumeId: _scopeVolumeId,
                  scopeChapterId: _scopeChapterId,
                  chapterFilterVolumeId: _chapterFilterVolumeId,
                  currentVolumeTitle: _currentVolumeTitle,
                  onScopeVolumeChanged: (id) {
                    setState(() => _scopeVolumeId = id);
                    _search(_searchCtrl.text);
                  },
                  onScopeChapterChanged: (id) {
                    setState(() => _scopeChapterId = id);
                    _search(_searchCtrl.text);
                  },
                  onChapterFilterVolumeChanged: (id) {
                    setState(() {
                      _chapterFilterVolumeId = id;
                      _scopeChapterId = null;
                    });
                    _search(_searchCtrl.text);
                  },
                  currentChapterTitle: _c.activeChapter?.title,
                  onSearch: _search,
                  onScopeChanged: _setScope,
                  onJumpToHit: _jumpToHit,
                  checkedKeys: _checked,
                  onToggleChecked: _toggleChecked,
                  onReplaceChecked: _replaceChecked,
                  onReplaceAllInChapter: _replaceAllInChapter,
                  onOpenTrash: _openTrash,
                  onOpenHistory: _openHistory,
                  onToggleCollapse: _toggleTop,
                ),
              if (!_c.topVisible)
                const SizedBox(height: 0), // 顶部收起后的展开按钮改为悬停显示（见 Stack 层）

              Expanded(
                child: Row(
                  // 从顶部开始排：正文短时标题也不会被垂直居中到中间，而是贴顶
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                  Expanded(child: _buildCenterEditor()),
                  if (_c.rightVisible)
                    SizedBox(
                      width: AppSpacing.sidebarWidth,
                      child: EditorRightPanel(
                        isReadOnly: _c.readOnly,
                        quickViewExpanded: _c.quickViewExpanded,
                        wordCount: _c.wordCount,
                        elapsedSeconds: _c.elapsedSeconds,
                        canUndo: DocumentStore.i.canUndo,
                        canRedo: DocumentStore.i.canRedo,
                        editorMode: _c.editorMode,
                        tabIndex: _c.mode.tabIndex,
                        outlineContent: _quickViewContent,
                        volumes: _c.book.volumes,
                        currentChapterId: _c.activeChapterId,
                        currentVolumeId: _currentVolumeId,
                        quickViewTarget: _quickViewTarget,
                        quickViewSelection: _quickViewSelection,
                        onQuickViewTargetChanged: (target) =>
                            setState(() => _quickViewTarget = target),
                        cards: _panelCards,
                        allCards: CardRepository.i.all,
                        cardFilter: _cardFilter,
                        onCardFilterChanged: (f) => setState(() => _cardFilter = f),
                        onCreateCard: _createCard,
                        isManagingCards: _cardManageMode,
                        onToggleCardManage: () =>
                            setState(() => _cardManageMode = !_cardManageMode),
                        onSelectBookOutline: _c.selectBook,
                        onTabChanged: _c.setTab,
                        onUndo: _undo,
                        onRedo: _redo,
                        onToggleReadOnly: _c.toggleReadOnly,
                        onToggleFullscreen: _toggleFullscreen,
                  isFullscreen: _isFullscreen,
                        onToggleFocus: _toggleFocus,
                        onSave: _save,
                        onToggleQuickView: _c.toggleQuickView,
                      ),
                    ),
                ]),
              ),
            ]),
          ),
        ]),
        // ── 面板收起/展开把手（最上层）──
        // 展开时：分界线中间是一个小圆角长方形，里面是箭头，一直显示
        if (_c.leftVisible)
          Positioned(
            left: AppSpacing.sidebarWidth - 16, top: 0, bottom: 0, width: 32,
            child: EditorEdgeHandle(
              axis: Axis.vertical,
              positive: false, // 向左：收起时面板往左走
              fullLine: true,
              hitWidth: 32,
              hitHeight: 48,
              onTap: _toggleLeft,
            ),
          ),
        if (_c.rightVisible)
          Positioned(
            right: AppSpacing.sidebarWidth - 16, top: 0, bottom: 0, width: 32,
            child: EditorEdgeHandle(
              axis: Axis.vertical,
              positive: true, // 向右：收起时面板往右走
              fullLine: true,
              hitWidth: 32,
              hitHeight: 48,
              onTap: _toggleRight,
            ),
          ),
        // 收起后：边缘 32px 检测条里悬停才出现
        if (!_c.leftVisible)
          Positioned(
            left: 0, top: 0, bottom: 0, width: 32,
            child: MouseRegion(
              opaque: true,
              onEnter: (_) => setState(() => _leftEdgeHover = true),
              onExit: (_) => setState(() => _leftEdgeHover = false),
              child: _leftEdgeHover
                  ? EditorEdgeHandle(
                      axis: Axis.vertical,
                      positive: true, // 向右：展开时面板往右走
                      fullLine: false,
                      hitWidth: 32,
                      hitHeight: 48,
                      onTap: _toggleLeft,
                    )
                  : const SizedBox.expand(),
            ),
          ),
        if (!_c.rightVisible)
          Positioned(
            right: 0, top: 0, bottom: 0, width: 32,
            child: MouseRegion(
              opaque: true,
              onEnter: (_) => setState(() => _rightEdgeHover = true),
              onExit: (_) => setState(() => _rightEdgeHover = false),
              child: _rightEdgeHover
                  ? EditorEdgeHandle(
                      axis: Axis.vertical,
                      positive: false, // 向左：展开时面板往左走
                      fullLine: false,
                      hitWidth: 32,
                      hitHeight: 48,
                      onTap: _toggleRight,
                    )
                  : const SizedBox.expand(),
            ),
          ),
        if (!_c.topVisible)
          Positioned(
            top: 0, left: 0, right: 0, height: 32,
            child: MouseRegion(
              opaque: true,
              onEnter: (_) => setState(() => _topEdgeHover = true),
              onExit: (_) => setState(() => _topEdgeHover = false),
              child: _topEdgeHover
                  ? EditorEdgeHandle(
                      axis: Axis.horizontal,
                      positive: true, // 向下：展开时顶栏往下走
                      fullLine: false,
                      hitWidth: 64,
                      hitHeight: 28,
                      onTap: _toggleTop,
                    )
                  : const SizedBox.expand(),
            ),
          ),
      ]),
    );
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await DocumentStore.i.saveNow();
    if (!mounted) return;
    final msg = ok ? '已保存' : (DocumentStore.i.lastError ?? '保存失败');
    messenger.showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

}
