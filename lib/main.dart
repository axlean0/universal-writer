import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data/backup_service.dart';
import 'data/housekeeping.dart';
import 'data/settings_store.dart';
import 'pages/bookshelf_page.dart';
import 'pages/files_page.dart';
import 'pages/materials_page.dart';
import 'pages/settings_page.dart';
import 'pages/stats_page.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 先把设置读出来，界面一出来就是对的字体和页面
  await SettingsStore.i.load();
  runApp(const UniversalWriterApp());
  // 启动后在后台清理回收站、按需自动备份（不挡启动）
  unawaited(Housekeeping.runStartup());
}

class UniversalWriterApp extends StatefulWidget {
  const UniversalWriterApp({super.key});

  @override
  State<UniversalWriterApp> createState() => _UniversalWriterAppState();
}

class _UniversalWriterAppState extends State<UniversalWriterApp>
    with WidgetsBindingObserver {
  late String _currentPage;

  @override
  void initState() {
    super.initState();
    _currentPage = SettingsStore.i.value.startPage;
    SettingsStore.i.addListener(_onSettingsChanged);
    WidgetsBinding.instance.addObserver(this);
  }

  /// 关窗时：按设置决定要不要备份一次，再放行退出。
  @override
  Future<ui.AppExitResponse> didRequestAppExit() async {
    final settings = SettingsStore.i.value;
    try {
      await SettingsStore.i.flush();
      if (settings.autoBackup && settings.backupFreq == 'exit') {
        final path = await BackupService.export();
        if (path != null) await Housekeeping.pruneBackups(settings.backupKeep);
      }
    } catch (_) {
      // 备份失败也不能拦着用户关软件
    }
    return ui.AppExitResponse.exit;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SettingsStore.i.removeListener(_onSettingsChanged);
    super.dispose();
  }

  void _onSettingsChanged() {
    if (mounted) setState(() {});
  }

  void _navigateTo(String page) {
    setState(() => _currentPage = page);
  }

  @override
  Widget build(BuildContext context) {
    final settings = SettingsStore.i.value;
    // 护眼模式：整体压一层暖色，比逐个改颜色可靠
    Widget app = MaterialApp(
      title: 'Universal Writer — 通用写作',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(fontFamily: settings.fontFamily),
      home: _buildPage(),
    );
    if (settings.theme == AppThemeMode.eyeCare) {
      app = ColorFiltered(colorFilter: eyeCareFilter, child: app);
    }
    return app;
  }

  Widget _buildPage() {
    switch (_currentPage) {
      case 'writing':
        return BookshelfPage(
          onNavigateToFiles: () => _navigateTo('files'),
          onNavigateToMaterials: () => _navigateTo('materials'),
          onNavigateToStats: () => _navigateTo('stats'),
          onNavigateToSettings: () => _navigateTo('settings'),
        );
      case 'files':
        return FilesPage(
          onNavigateToWriting: () => _navigateTo('writing'),
          onNavigateToMaterials: () => _navigateTo('materials'),
          onNavigateToStats: () => _navigateTo('stats'),
          onNavigateToSettings: () => _navigateTo('settings'),
        );
      case 'materials':
        return MaterialsPage(
          onNavigateToWriting: () => _navigateTo('writing'),
          onNavigateToFiles: () => _navigateTo('files'),
          onNavigateToStats: () => _navigateTo('stats'),
          onNavigateToSettings: () => _navigateTo('settings'),
        );
      case 'stats':
        return StatsPage(
          onNavigateToWriting: () => _navigateTo('writing'),
          onNavigateToFiles: () => _navigateTo('files'),
          onNavigateToMaterials: () => _navigateTo('materials'),
          onNavigateToSettings: () => _navigateTo('settings'),
        );
      case 'settings':
        return SettingsPage(
          onNavigateToWriting: () => _navigateTo('writing'),
          onNavigateToFiles: () => _navigateTo('files'),
          onNavigateToMaterials: () => _navigateTo('materials'),
          onNavigateToStats: () => _navigateTo('stats'),
        );
      default:
        return const Scaffold(
          body: Center(child: Text('页面开发中...', style: TextStyle(fontSize: 18))),
        );
    }
  }
}
