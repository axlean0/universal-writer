import 'dart:io' show Platform;

import 'package:flutter/material.dart';

import '../data/backup_service.dart';
import '../data/settings_store.dart';
import '../data/book_index.dart' show BookIndex;
import '../data/import_bridge.dart';
import '../data/io_adapter.dart';
import '../data/project_storage.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';
import '../widgets/sidebar.dart';

class SettingsPage extends StatefulWidget {
  final VoidCallback? onNavigateToWriting;
  final VoidCallback? onNavigateToFiles;
  final VoidCallback? onNavigateToMaterials;
  final VoidCallback? onNavigateToStats;

  const SettingsPage({
    super.key,
    this.onNavigateToWriting, this.onNavigateToFiles,
    this.onNavigateToMaterials, this.onNavigateToStats,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  int _tabIndex = 0; // 默认停在「编辑器」
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();
  String _query = '';

  // ── Editor ──
  String _fontFamily = 'Source Serif 4';
  double _fontSize = 18;
  double _lineHeight = 1.6;
  double _pageWidth = 800;

  // ── Storage ──
  bool _autoSave = true;
  bool _exporting = false;
  String _dataRoot = '读取中…';

  Future<void> _loadDataRoot() async {
    final root = await ProjectStorage.dataRoot();
    if (!mounted) return;
    _set(() => _dataRoot = root);
  }

  /// 导出备份：整个数据目录打成一个 zip，放到「备份」文件夹里。
  Future<void> _exportBackup() async {
    _set(() => _exporting = true);
    final path = await BackupService.export();
    if (!mounted) return;
    _set(() => _exporting = false);
    if (path == null) {
      _toast('导出失败：可能是磁盘空间不足或没有写入权限');
      return;
    }
    _toast('已导出备份：${path.split(Platform.pathSeparator).last}');
    await openInSystemFileManager(path);
  }

  /// 从备份恢复：选 zip → 确认 → 解压回数据目录（重名不覆盖）。
  Future<void> _restoreBackup() async {
    final paths = await ImportBridge.pickFiles();
    if (paths.isEmpty || !mounted) return;
    final zip = paths.firstWhere((p) => p.toLowerCase().endsWith('.zip'),
        orElse: () => '');
    if (zip.isEmpty) {
      _toast('请选择 .zip 备份包');
      return;
    }
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('从备份恢复？'),
        content: const Text('备份里的作品会被导入到你的数据目录。\n'
            '现有作品不会被覆盖——重名会自动加「(1)」。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('开始恢复')),
        ],
      ),
    );
    if (sure != true || !mounted) return;

    _set(() => _exporting = true);
    final report = await BackupService.restore(zip);
    BookIndex.invalidate();
    if (!mounted) return;
    _set(() => _exporting = false);
    _toast(report.errors.isEmpty
        ? report.summary
        : '${report.summary}；${report.errors.first}');
  }

  /// 更换数据存放位置：复制过去 + 记住新位置，重启后生效。
  Future<void> _changeDataRoot() async {
    final picked = await ImportBridge.pickFolder();
    if (picked == null || !mounted) return;
    final oldRoot = await ProjectStorage.dataRoot();
    if (picked == oldRoot) {
      _toast('和目标位置相同，不需要更改');
      return;
    }
    if (picked.startsWith(oldRoot)) {
      _toast('新位置不能在当前数据目录里面');
      return;
    }

    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('更改数据存放位置？'),
        content: Text('现有数据会被复制到：\n$picked\n\n'
            '原目录不会删除，确认新位置一切正常后可以自己删掉。\n'
            '更改后需要重启软件才生效。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('复制并切换')),
        ],
      ),
    );
    if (sure != true || !mounted) return;

    setState(() => _exporting = true);
    var copied = 0;
    var success = false;
    try {
      copied = await copyDirectoryTree(oldRoot, picked);
      success = await saveDataRootMarker(picked);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
    if (!mounted) return;
    if (!success) {
      _toast('切换失败：可能没有写入权限');
      return;
    }
    _toast('已复制 $copied 个文件到新位置，重启软件后生效');
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
  String _saveInterval = '30秒';
  bool _idleSave = true;
  bool _showSaveStatus = true;
  bool _autoBackup = true;
  String _backupFreq = '1小时';
  String _backupCount = '10份';
  bool _exitBackup = true;

  // ── Appearance ──
  int _themeIndex = 0; // 0=浅色 1=深色 2=护眼 3=跟随系统

  // ── General ──
  String _language = '简体中文';
  String _startPage = '写作/统筹';
  bool _securityLock = false;
  int _trashDays = 30;
  int _historyCount = 50;
  late final TextEditingController _trashCtrl;
  late final TextEditingController _historyCtrl;

  // ── Tab definitions ──
  static final _tabs = [
    ('编辑器', Icons.edit_note),
    ('存储', Icons.storage),
    ('外观', Icons.palette),
    ('快捷键', Icons.keyboard),
    ('通用', Icons.tune),
    ('关于', Icons.info),
  ];

  // ── Search logic ──
  static const _searchIndex = <String, int>{
    '编辑器': 0, '编辑': 0, '字体': 0, '字号': 0, '行间距': 0, '页面宽度': 0,
    '存储': 1, '备份': 1, '保存': 1, '路径': 1, '云端': 1, '恢复': 1,
    '外观': 2, '主题': 2, '深色': 2, '浅色': 2, '护眼': 2, '缩放': 2,
    '快捷键': 3, 'Ctrl': 3, '组合键': 3,
    '通用': 4, '语言': 4, '启动': 4, '安全锁': 4, '密码': 4, '回收站': 4, '历史记录': 4, '缓存': 4,
    '关于': 5, '版本': 5, '更新': 5,
  };

  List<String> get _searchResults {
    if (_query.isEmpty) return [];
    return _searchIndex.keys.where((k) => k.contains(_query)).take(8).toList();
  }

  void _searchAndGo(String keyword) {
    final idx = _searchIndex[keyword];
    if (idx != null) {
      _set(() { _tabIndex = idx; _query = ''; _searchCtrl.clear(); });
      _searchFocus.unfocus();
      return;
    }
  }

  /// 所有 setState 都走这里：改完界面顺手把设置存起来。
  void _set(VoidCallback fn) {
    setState(fn);
    _syncToStore();
  }

  /// 把界面上的本地状态同步到设置存储（内存立即生效，落盘防抖）。
  void _syncToStore() {
    const saveDelay = {'0.4秒': 400, '1秒': 1000, '2秒': 2000};
    const backupFreq = {'退出时': 'exit', '每小时': 'hourly', '每天': 'daily'};
    const backupKeep = {'5份': 5, '10份': 10, '20份': 20};
    const startPages = {
      '写作': 'writing',
      '文件': 'files',
      '素材': 'materials',
      '统计': 'stats',
    };
    SettingsStore.i.update((s) {
      s.fontFamily = _fontFamily;
      s.fontSize = _fontSize;
      s.lineHeight = _lineHeight;
      s.pageWidth = _pageWidth;
      s.autoSave = _autoSave;
      s.autoSaveDelayMs = saveDelay[_saveInterval] ?? 400;
      s.undoLimit = _historyCount;
      s.autoBackup = _autoBackup;
      s.backupFreq = backupFreq[_backupFreq] ?? 'exit';
      s.backupKeep = backupKeep[_backupCount] ?? 10;
      s.trashDays = _trashDays;
      s.theme = AppThemeMode
          .values[_themeIndex.clamp(0, AppThemeMode.values.length - 1)];
      s.startPage = startPages[_startPage] ?? 'writing';
    });
  }

  @override
  void initState() {
    super.initState();
    _loadDataRoot();
    // 用已保存的设置初始化界面
    final saved = SettingsStore.i.value;
    _fontFamily = saved.fontFamily;
    _fontSize = saved.fontSize;
    _lineHeight = saved.lineHeight;
    _pageWidth = saved.pageWidth;
    _autoSave = saved.autoSave;
    _autoBackup = saved.autoBackup;
    _trashDays = saved.trashDays;
    _historyCount = saved.undoLimit;
    _themeIndex = saved.theme.index;
    _startPage = const {
          'writing': '写作',
          'files': '文件',
          'materials': '素材',
          'stats': '统计',
        }[saved.startPage] ??
        '写作';
    _saveInterval = const {400: '0.4秒', 1000: '1秒', 2000: '2秒'}[saved.autoSaveDelayMs] ??
        '0.4秒';
    _backupFreq =
        const {'exit': '退出时', 'hourly': '每小时', 'daily': '每天'}[saved.backupFreq] ??
            '退出时';
    _backupCount = '${saved.backupKeep}份';
    _trashCtrl = TextEditingController(text: '$_trashDays');
    _historyCtrl = TextEditingController(text: '$_historyCount');
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchFocus.dispose();
    _trashCtrl.dispose();
    _historyCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= 768;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Row(children: [
        if (isDesktop) AppSidebar(
          currentRoute: 'settings',
          onNavigateToWriting: widget.onNavigateToWriting,
          onNavigateToFiles: widget.onNavigateToFiles,
          onNavigateToMaterials: widget.onNavigateToMaterials,
          onNavigateToStats: widget.onNavigateToStats,
        ),
        Expanded(child: Column(children: [
          _buildTopBar(),
          Expanded(child: _buildBody(isDesktop)),
        ])),
        if (!isDesktop) _buildMobileNav(),
      ]),
    );
  }

  // ──────────── Top bar with working search ────────────
  Widget _buildTopBar() {
    return Container(
      decoration: BoxDecoration(color: AppColors.background.withAlpha(204),
        border: const Border(bottom: BorderSide(color: AppColors.outlineVariant, width: 0.5))),
      child: SafeArea(bottom: false, child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(children: [
          Expanded(child: TapRegion(
            onTapOutside: (_) { _searchFocus.unfocus(); _set(() => _query = ''); },
            child: Shortcuts(
              shortcuts: const {SingleActivator(LogicalKeyboardKey.escape): DismissIntent()},
              child: Actions(actions: {DismissIntent: CallbackAction<DismissIntent>(
                onInvoke: (_) { _searchFocus.unfocus(); _set(() => _query = ''); })},
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(height: 38, child: Container(
                    constraints: const BoxConstraints(maxWidth: 672),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.pill),
                      border: Border.all(color: _searchFocus.hasFocus ? AppColors.primary : AppColors.outline, width: 1.5),
                      boxShadow: [BoxShadow(color: Colors.black.withAlpha(8), blurRadius: 4, offset: const Offset(0, 1))]),
                    child: Row(children: [
                      const Padding(padding: EdgeInsets.only(left: 16, right: 8),
                        child: Icon(Icons.search, size: 20, color: AppColors.outline)),
                      Expanded(child: TextField(
                        controller: _searchCtrl, focusNode: _searchFocus,
                        onChanged: (v) => _set(() => _query = v),
                        style: const TextStyle(fontSize: 15, color: AppColors.onSurface),
                        decoration: const InputDecoration(
                          hintText: '搜索设置',
                          hintStyle: TextStyle(fontSize: 15, color: AppColors.outline),
                          border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none,
                          filled: false, isDense: true, contentPadding: EdgeInsets.symmetric(vertical: 8),
                        ),
                      )),
                    ]),
                  )),
                  if (_query.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 672),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.xl),
                          border: Border.all(color: AppColors.outlineVariant),
                          boxShadow: [BoxShadow(color: Colors.black.withAlpha(12), blurRadius: 40, offset: const Offset(0, 10))]),
                        child: _searchResults.isEmpty
                            ? const Padding(padding: EdgeInsets.all(24), child: Text('未找到匹配设置', style: TextStyle(fontSize: 14, color: AppColors.outline)))
                            : Column(mainAxisSize: MainAxisSize.min,
                                children: _searchResults.map((k) => InkWell(
                                  onTap: () => _searchAndGo(k),
                                  child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                    child: Row(children: [
                                      const Icon(Icons.settings, size: 18, color: AppColors.primary),
                                      const SizedBox(width: 12),
                                      Expanded(child: Text(k, style: const TextStyle(fontSize: 14, color: AppColors.onSurface))),
                                      const Icon(Icons.near_me, size: 18, color: AppColors.secondary),
                                    ])),
                                )).toList()),
                      ),
                    ),
                ]),
              ),
            ),
          )),
        ]),
      )),
    );
  }

  // ──────────── Body ────────────
  Widget _buildBody(bool showSidebar) {
    if (!showSidebar) return _buildContent();

    return Row(children: [
      // Settings sidebar
      Container(
        width: 256,
        color: AppColors.surfaceContainerLow,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(padding: EdgeInsets.all(24),
            child: Text('设置', style: TextStyle(fontSize: 22,
                fontWeight: FontWeight.w700, color: AppColors.onSurface))),
          Expanded(
            child: ListView(padding: const EdgeInsets.symmetric(horizontal: 8),
              children: List.generate(_tabs.length, (i) {
                final sel = i == _tabIndex;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Material(
                    color: sel ? AppColors.surfaceContainer : Colors.transparent,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                      onTap: () => _set(() => _tabIndex = i),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                          border: sel ? const Border(left: BorderSide(color: AppColors.secondary, width: 4)) : null,
                        ),
                        child: Row(children: [
                          Icon(_tabs[i].$2, size: 20, color: sel ? AppColors.primary : AppColors.onSurfaceVariant),
                          const SizedBox(width: 12),
                          Text(_tabs[i].$1, style: TextStyle(fontSize: 15,
                              fontWeight: sel ? FontWeight.w700 : FontWeight.w400,
                              color: sel ? AppColors.primary : AppColors.onSurfaceVariant)),
                        ]),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ]),
      ),
      const VerticalDivider(width: 1, color: AppColors.outlineVariant),
      Expanded(child: _buildContent()),
    ]);
  }

  Widget _buildContent() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(40, 8, 40, 40),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720),
        child: _buildCurrentTab(),
      ),
    );
  }

  Widget _buildCurrentTab() {
    switch (_tabIndex) {
      case 0: return _buildEditorTab();
      case 1: return _buildStorageTab();
      case 2: return _buildAppearanceTab();
      case 3: return _buildShortcutsTab();
      case 4: return _buildGeneralTab();
      default: return _buildAboutTab();
    }
  }

  // ════════════ EDITOR TAB ════════════
  Widget _buildEditorTab() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('编辑器设置', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
      const SizedBox(height: 32),
      LayoutBuilder(builder: (_, c) {
        final wide = c.maxWidth > 500;
        final controls = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('字体', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: AppColors.outlineVariant)),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(isExpanded: true, value: _fontFamily,
                items: FontOption.options
                    .map((o) => DropdownMenuItem<String>(value: o.family, child: Text(o.label, style: const TextStyle(fontSize: 15)))).toList(),
                onChanged: (v) => _set(() => _fontFamily = v ?? 'SimHei')),
            ),
          ),
          const SizedBox(height: 24),
          _slider('字号', _fontSize, 12, 32, 1, 'px', (v) => _set(() => _fontSize = v)),
          const SizedBox(height: 24),
          _slider('行间距', _lineHeight, 1.0, 2.5, 0.1, 'x', (v) => _set(() => _lineHeight = v)),
        ]);
        final preview = Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.xl),
            border: Border.all(color: AppColors.outlineVariant)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('实时预览', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(color: AppColors.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(AppRadius.lg), border: Border.all(color: AppColors.outlineVariant)),
              constraints: BoxConstraints(maxWidth: _pageWidth),
              child: Text(
                '避风港是一个专为创作者设计的宁静空间。在这里，您可以远离尘世的喧嚣……',
                style: TextStyle(fontFamily: _fontFamily, fontSize: _fontSize, height: _lineHeight, color: AppColors.onSurface)),
            ),
          ]),
        );
        if (wide) {
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 3, child: controls),
            const SizedBox(width: 40),
            Expanded(flex: 4, child: preview),
          ]);
        }
        return Column(children: [controls, const SizedBox(height: 24), preview]);
      }),
    ]);
  }

  // ════════════ STORAGE TAB ════════════
  Widget _buildStorageTab() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('存储与备份', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
      const SizedBox(height: 32),
      _sec('本地存储路径', [
        Row(children: [
          Expanded(child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: AppColors.surfaceContainerLow, borderRadius: BorderRadius.circular(AppRadius.lg)),
            child: Text(_dataRoot,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
          )),
          const SizedBox(width: 12),
          FilledButton(onPressed: _exporting ? null : _changeDataRoot, style: _btnStyle(),
            child: const Text('更改', style: TextStyle(fontSize: 14))),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: () => openInSystemFileManager(_dataRoot),
            style: _outlineStyle(),
            icon: const Icon(Icons.folder_open, size: 18), label: const Text('打开文件夹', style: TextStyle(fontSize: 13))),
        ]),
      ]),
      const SizedBox(height: 32),
      _sec('备份与恢复', [
        const Text(
          '导出的备份是一个标准 zip，资源管理器里能直接打开看。恢复时不会覆盖现有作品，重名会自动加「(1)」。',
          style: TextStyle(fontSize: 13, height: 1.6, color: AppColors.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        Row(children: [
          FilledButton.icon(
            onPressed: _exporting ? null : _exportBackup,
            style: _btnStyle(),
            icon: const Icon(Icons.archive_outlined, size: 18),
            label: Text(_exporting ? '正在处理…' : '导出备份'),
          ),
          const SizedBox(width: 12),
          OutlinedButton.icon(
            onPressed: _exporting ? null : _restoreBackup,
            style: _outlineStyle(),
            icon: const Icon(Icons.unarchive_outlined, size: 18),
            label: const Text('从备份恢复'),
          ),
        ]),
      ]),
      const SizedBox(height: 32),
      _sec('自动保存', [
        _toggle('自动保存您的所有修改', _autoSave, (v) => _set(() => _autoSave = v)),
        if (_autoSave) ...[
          const SizedBox(height: 16),
          Container(padding: const EdgeInsets.only(left: 20),
            decoration: const BoxDecoration(border: Border(left: BorderSide(color: AppColors.outlineVariant, width: 2))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _dropdown('保存间隔', ['0.4秒', '1秒', '2秒'], _saveInterval, (v) => _set(() => _saveInterval = v)),
              const SizedBox(height: 14),
              _check('空闲时自动保存', _idleSave, (v) => _set(() => _idleSave = v)),
              const SizedBox(height: 8),
              _check('显示保存状态', _showSaveStatus, (v) => _set(() => _showSaveStatus = v)),
            ])),
        ],
      ]),
      const SizedBox(height: 32),
      _sec('自动备份', [
        _toggle('定期在后台创建完整的数据库备份', _autoBackup, (v) => _set(() => _autoBackup = v)),
        if (_autoBackup) ...[
          const SizedBox(height: 16),
          Container(padding: const EdgeInsets.only(left: 20),
            decoration: const BoxDecoration(border: Border(left: BorderSide(color: AppColors.outlineVariant, width: 2))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _dropdown('备份频率', ['退出时', '每小时', '每天'], _backupFreq, (v) => _set(() => _backupFreq = v)),
              const SizedBox(height: 14),
              _dropdown('备份保留数量', ['5份', '10份', '20份'], _backupCount, (v) => _set(() => _backupCount = v)),
              const SizedBox(height: 14),
              _check('退出软件时备份', _exitBackup, (v) => _set(() => _exitBackup = v)),
              const SizedBox(height: 16),
              OutlinedButton.icon(onPressed: null, style: _outlineStyle(),
                icon: const Icon(Icons.history, size: 18), label: const Text('历史备份管理（暂未开放）', style: TextStyle(fontSize: 13))),
            ])),
        ],
      ]),
      const SizedBox(height: 32),
      _sec('云端与恢复', [
        Row(children: [
          SizedBox(width: 180, child: FilledButton.icon(
            onPressed: null, style: _btnStyle(),
            icon: const Icon(Icons.cloud_upload, size: 20), label: const Text('上传云端（暂未开放）', style: TextStyle(fontSize: 15)),
          )),
          const SizedBox(width: 16),
          OutlinedButton.icon(onPressed: null, style: _outlineStyle(),
            icon: const Icon(Icons.medical_services, size: 18), label: const Text('崩溃恢复（暂未开放）', style: TextStyle(fontSize: 13))),
          const SizedBox(width: 12),
          OutlinedButton.icon(onPressed: null, style: _outlineStyle(),
            icon: const Icon(Icons.restore, size: 18), label: const Text('恢复历史版本（暂未开放）', style: TextStyle(fontSize: 13))),
        ]),
      ]),
    ]);
  }

  // ════════════ APPEARANCE TAB ════════════
  Widget _buildAppearanceTab() {
    final themes = [
      ('浅色', AppColors.background),
      ('护眼', const Color(0xFFf2e6d9)),
      ('跟随系统', AppColors.background),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('外观设置', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
      const SizedBox(height: 32),
      const Text('主题模式', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
      const SizedBox(height: 12),
      // Manual row of 4 theme cards — avoids GridView gesture conflicts
      LayoutBuilder(builder: (_, c) {
        final w = (c.maxWidth - 24) / 3; // 2 gaps of 12px
        return Row(children: List.generate(3, (i) {
          final (label, color) = themes[i];
          final sel = i == _themeIndex;
          return Padding(
            padding: EdgeInsets.only(right: i < 2 ? 12 : 0),
            child: SizedBox(width: w,
              child: GestureDetector(
                onTap: () => _set(() => _themeIndex = i),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.xl),
                    border: Border.all(color: sel ? AppColors.primary : AppColors.outlineVariant, width: sel ? 2 : 1)),
                  child: AspectRatio(aspectRatio: 1, child: Column(children: [
                    Expanded(child: Container(decoration: BoxDecoration(
                      color: color, borderRadius: BorderRadius.circular(AppRadius.normal),
                      border: Border.all(color: AppColors.outlineVariant)))),
                    const SizedBox(height: 8),
                    Text(label, style: TextStyle(fontSize: 12, fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                        color: sel ? AppColors.primary : AppColors.onSurfaceVariant)),
                  ])),
                ),
              ),
            ),
          );
        }));
      }),
      const SizedBox(height: 32),
      const Text('界面缩放：暂未开放',
          style: TextStyle(fontSize: 13, color: AppColors.outline)),
      const SizedBox(height: 4),
      Text('调整系统图标、文字和间距的整体大小。', style: TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant.withAlpha(180))),
    ]);
  }

  // ════════════ SHORTCUTS TAB ════════════
  Widget _buildShortcutsTab() {
    const items = [
      ('保存文档', 'Ctrl + S'), ('新建文档', 'Ctrl + N'), ('全屏聚焦模式', 'F11'),
      ('查找替换', 'Ctrl + F'), ('插入图片', 'Ctrl + Shift + I'),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('快捷键', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
      const SizedBox(height: 32),
      Container(
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.xl),
          border: Border.all(color: AppColors.outlineVariant)),
        clipBehavior: Clip.antiAlias,
        child: Table(columnWidths: const {0: FlexColumnWidth(2), 1: FlexColumnWidth(1)}, children: [
          TableRow(decoration: BoxDecoration(color: AppColors.surfaceContainerHigh), children: [
            _td('操作命令', bold: true), _td('组合键', bold: true),
          ]),
          ...items.map((s) => TableRow(
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.outlineVariant, width: 0.3))),
            children: [
              _td(s.$1),
              Padding(padding: const EdgeInsets.all(16), child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: AppColors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(AppRadius.normal), border: Border.all(color: AppColors.outlineVariant)),
                child: Text(s.$2, style: const TextStyle(fontSize: 12, color: AppColors.onSurface)),
              )),
            ],
          )),
        ]),
      ),
    ]);
  }

  static Widget _td(String t, {bool bold = false}) => Padding(
    padding: const EdgeInsets.all(16),
    child: Text(t, style: TextStyle(fontSize: 12, fontWeight: bold ? FontWeight.w700 : FontWeight.w400)));

  // ════════════ GENERAL TAB ════════════
  Widget _buildGeneralTab() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('通用设置', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 26)),
      const SizedBox(height: 32),
      // Language + Startup page
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: _dropdown('软件语言', ['简体中文'], _language, (v) => _set(() => _language = v))),
        const SizedBox(width: 24),
        Expanded(child: _dropdown('默认启动页', ['写作', '文件', '素材', '统计'], _startPage, (v) => _set(() => _startPage = v))),
      ]),
      const SizedBox(height: 48),
      // Security lock
      const Text('安全锁', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.onSurface)),
      const SizedBox(height: 6),
      Text('启动软件时需要输入密码', style: TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
      const SizedBox(height: 12),
      Row(children: [
        TextButton(
          onPressed: null,
          child: const Text('设置密码（暂未开放）', style: TextStyle(fontWeight: FontWeight.w600, decoration: TextDecoration.underline, fontSize: 14)),
        ),
        const Spacer(),
        _toggleSmall(_securityLock, () => _set(() => _securityLock = !_securityLock)),
      ]),
      const SizedBox(height: 48),
      // Trash settings
      const Text('回收站设置', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.onSurface)),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        const Text('文件保留时间', style: TextStyle(fontSize: 15)),
        Row(children: [
          SizedBox(width: 80, child: TextField(
            controller: _trashCtrl,
            keyboardType: TextInputType.number, style: const TextStyle(fontSize: 15),
            decoration: const InputDecoration(contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8), isDense: true),
            onChanged: (v) => _set(() => _trashDays = int.tryParse(v) ?? _trashDays),
          )),
          const SizedBox(width: 8),
          const Text('天', style: TextStyle(fontSize: 15, color: AppColors.onSurfaceVariant)),
        ]),
      ]),
      const SizedBox(height: 4),
      Text('自动永久删除超过指定天数的文件。', style: TextStyle(fontSize: 12, color: AppColors.outline)),
      const SizedBox(height: 40),
      // History settings
      const Text('历史设置', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.onSurface)),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        const Text('历史记录保留条数', style: TextStyle(fontSize: 15)),
        Row(children: [
          SizedBox(width: 80, child: TextField(
            controller: _historyCtrl,
            keyboardType: TextInputType.number, style: const TextStyle(fontSize: 15),
            decoration: const InputDecoration(contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8), isDense: true),
            onChanged: (v) => _set(() => _historyCount = int.tryParse(v) ?? _historyCount),
          )),
          const SizedBox(width: 8),
          const Text('条', style: TextStyle(fontSize: 15, color: AppColors.onSurfaceVariant)),
        ]),
      ]),
      const SizedBox(height: 4),
      Text('每篇文档保留的历史编辑版本上限。', style: TextStyle(fontSize: 12, color: AppColors.outline)),
      const SizedBox(height: 48),
      OutlinedButton.icon(
        onPressed: null,
        style: OutlinedButton.styleFrom(
          side: const BorderSide(color: AppColors.outline),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        ),
        icon: const Icon(Icons.delete_sweep, size: 20),
        label: const Text('清理缓存', style: TextStyle(fontSize: 14, color: AppColors.onSurfaceVariant)),
      ),
    ]);
  }

  // ════════════ ABOUT TAB ════════════
  Widget _buildAboutTab() {
    return Column(children: [
      const SizedBox(height: 40),
      Container(width: 96, height: 96,
        decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(24),
          boxShadow: [BoxShadow(color: AppColors.primary.withAlpha(30), blurRadius: 20, offset: const Offset(0, 8))]),
        child: const Icon(Icons.auto_stories, size: 48, color: Colors.white)),
      const SizedBox(height: 24),
      const Text('universal writer', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      Text('版本 v1.3.0 · 开发版', style: TextStyle(fontSize: 15, color: AppColors.onSurfaceVariant.withAlpha(200))),
      const SizedBox(height: 40),
      _aboutLink('关于软件'),
      const SizedBox(height: 12),
      _aboutLink('检查更新'),
      const SizedBox(height: 48),
      Text('© 2026 universal writer Team. 保留所有权利。\n用爱心与代码为全球创作者打造的宁静之所。',
          style: TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant.withAlpha(120)), textAlign: TextAlign.center),
    ]);
  }

  Widget _aboutLink(String label) => SizedBox(width: 400, child: Material(
    color: AppColors.surfaceContainerLow, borderRadius: BorderRadius.circular(AppRadius.xl),
    child: InkWell(borderRadius: BorderRadius.circular(AppRadius.xl), onTap: () {},
      child: Container(padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(AppRadius.xl), border: Border.all(color: AppColors.outlineVariant)),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          const Icon(Icons.chevron_right, color: AppColors.outline),
        ])),
    ),
  ));

  // ──────────── Shared widgets ────────────
  Widget _sec(String title, List<Widget> children) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
      const SizedBox(height: 12), ...children,
    ]);
  }

  Widget _slider(String label, double val, double min, double max, double step, String unit, ValueChanged<double> onChange) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        Text('${step < 1 ? val.toStringAsFixed(1) : val.toInt()}$unit', style: const TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
      ]),
      SliderTheme(data: SliderThemeData(trackHeight: 4, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8)),
        child: Slider(value: val, min: min, max: max, divisions: ((max - min) / step).round(),
          activeColor: AppColors.primary, inactiveColor: AppColors.surfaceContainerHigh, onChanged: onChange)),
    ]);
  }

  Widget _toggle(String label, bool value, ValueChanged<bool> onChange) {
    return Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
      Expanded(child: Text(label, style: const TextStyle(fontSize: 15))),
      GestureDetector(
        onTap: () => onChange(!value),
        child: AnimatedContainer(duration: const Duration(milliseconds: 200),
          width: 44, height: 24,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(12),
            color: value ? AppColors.secondary : AppColors.surfaceContainerHighest),
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          padding: const EdgeInsets.all(2),
          child: Container(width: 20, height: 20, decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white)),
        ),
      ),
    ]);
  }

  Widget _toggleSmall(bool value, VoidCallback? onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(duration: const Duration(milliseconds: 200),
        width: 44, height: 24,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(12),
          color: value ? AppColors.secondary : AppColors.surfaceContainerHighest),
        alignment: value ? Alignment.centerRight : Alignment.centerLeft,
        padding: const EdgeInsets.all(2),
        child: Container(width: 20, height: 20, decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white)),
      ),
    );
  }

  Widget _check(String label, bool value, ValueChanged<bool> onChange) {
    return GestureDetector(
      onTap: () => onChange(!value),
      child: Row(children: [
        Icon(value ? Icons.check_box : Icons.check_box_outline_blank, size: 20, color: AppColors.primary),
        const SizedBox(width: 8),
        Text(label, style: const TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
      ]),
    );
  }

  Widget _dropdown(String label, List<String> options, String value, ValueChanged<String> onChange) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.onSurfaceVariant)),
      const SizedBox(height: 6),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.lg), border: Border.all(color: AppColors.outlineVariant)),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(isExpanded: true, value: value,
            items: options.map((o) => DropdownMenuItem<String>(value: o, child: Text(o, style: const TextStyle(fontSize: 14)))).toList(),
            onChanged: (v) { if (v != null) onChange(v); }),
        ),
      ),
    ]);
  }

  ButtonStyle _btnStyle() => FilledButton.styleFrom(
    backgroundColor: AppColors.primary, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)));
  ButtonStyle _outlineStyle() => OutlinedButton.styleFrom(
    side: const BorderSide(color: AppColors.outline), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)));

  // ── Mobile nav ──
  Widget _buildMobileNav() {
    return Container(height: 64,
      decoration: BoxDecoration(color: AppColors.background,
        border: const Border(top: BorderSide(color: AppColors.outlineVariant)),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
        boxShadow: [BoxShadow(color: Colors.black.withAlpha(8), blurRadius: 16, offset: const Offset(0, -2))]),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
        _mob(Icons.edit, '写作', false, widget.onNavigateToWriting),
        _mob(Icons.folder, '文件', false, widget.onNavigateToFiles),
        _mob(Icons.inventory_2, '素材', false, widget.onNavigateToMaterials),
        _mob(Icons.insights, '统计', false, widget.onNavigateToStats),
        _mob(Icons.settings, '设置', true, null),
      ]));
  }

  Widget _mob(IconData i, String l, bool a, VoidCallback? t) => InkWell(onTap: t,
    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      Icon(i, size: 22, color: a ? AppColors.primary : AppColors.onSurfaceVariant),
      const SizedBox(height: 4),
      Text(l, style: TextStyle(fontSize: 10, fontWeight: a ? FontWeight.w600 : FontWeight.w400, color: a ? AppColors.primary : AppColors.onSurfaceVariant)),
    ]));
}
