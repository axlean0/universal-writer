// 全局设置：一处读写，落盘到 `<数据根>/设置.json`。
//
// 之前设置界面上的开关全是本地 state，退出去就没了。现在所有设置都以这里为准，
// 改一下立刻生效、几秒内落盘，重启后还在。
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'io_adapter.dart';
import 'project_storage.dart';

/// 可选字体（作者定的三种）。
class FontOption {
  final String label;
  final String family;
  const FontOption(this.label, this.family);

  static const options = [
    FontOption('黑体', 'SimHei'),
    FontOption('宋体', 'SimSun'),
    FontOption('楷体', 'KaiTi'),
  ];
}

/// 主题（深色暂不做）。
enum AppThemeMode { light, eyeCare, system }

class AppSettings {
  /// 字体族名，见 [FontOption]。
  String fontFamily;
  double fontSize;
  double lineHeight;
  double pageWidth;

  bool autoSave;
  int autoSaveDelayMs;
  int undoLimit;

  bool autoBackup;
  String backupFreq; // exit / hourly / daily
  int backupKeep;

  int trashDays;
  AppThemeMode theme;
  String startPage; // writing / files / materials / stats

  AppSettings({
    this.fontFamily = 'SimHei',
    this.fontSize = 18,
    this.lineHeight = 1.6,
    this.pageWidth = 800,
    this.autoSave = true,
    this.autoSaveDelayMs = 400,
    this.undoLimit = 50,
    this.autoBackup = true,
    this.backupFreq = 'exit',
    this.backupKeep = 10,
    this.trashDays = 30,
    this.theme = AppThemeMode.light,
    this.startPage = 'writing',
  });

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    double numOf(String key, double fallback) {
      final v = json[key];
      return v is num ? v.toDouble() : fallback;
    }

    int intOf(String key, int fallback) {
      final v = json[key];
      return v is num ? v.toInt() : fallback;
    }

    return AppSettings(
      fontFamily: json['fontFamily'] as String? ?? 'SimHei',
      fontSize: numOf('fontSize', 18),
      lineHeight: numOf('lineHeight', 1.6),
      pageWidth: numOf('pageWidth', 800),
      autoSave: json['autoSave'] as bool? ?? true,
      autoSaveDelayMs: intOf('autoSaveDelayMs', 400),
      undoLimit: intOf('undoLimit', 50),
      autoBackup: json['autoBackup'] as bool? ?? true,
      backupFreq: json['backupFreq'] as String? ?? 'exit',
      backupKeep: intOf('backupKeep', 10),
      trashDays: intOf('trashDays', 30),
      theme: AppThemeMode.values.firstWhere(
        (t) => t.name == json['theme'],
        orElse: () => AppThemeMode.light,
      ),
      startPage: json['startPage'] as String? ?? 'writing',
    );
  }

  Map<String, dynamic> toJson() => {
        'fontFamily': fontFamily,
        'fontSize': fontSize,
        'lineHeight': lineHeight,
        'pageWidth': pageWidth,
        'autoSave': autoSave,
        'autoSaveDelayMs': autoSaveDelayMs,
        'undoLimit': undoLimit,
        'autoBackup': autoBackup,
        'backupFreq': backupFreq,
        'backupKeep': backupKeep,
        'trashDays': trashDays,
        'theme': theme.name,
        'startPage': startPage,
      };
}

class SettingsStore extends ChangeNotifier {
  SettingsStore._();

  static final SettingsStore i = SettingsStore._();

  AppSettings value = AppSettings();
  Timer? _saveTimer;
  bool _loaded = false;

  bool get loaded => _loaded;

  Future<String> get _path async =>
      joinPath(await ProjectStorage.dataRoot(), '设置.json');

  /// 启动时调用一次。
  Future<void> load() async {
    try {
      final raw = await readTextFile(await _path);
      if (raw != null && raw.trim().isNotEmpty) {
        final json = jsonDecode(raw);
        if (json is Map<String, dynamic>) value = AppSettings.fromJson(json);
      }
    } catch (_) {
      // 读坏了就用默认值，不阻塞启动
      value = AppSettings();
    }
    _loaded = true;
    notifyListeners();
  }

  /// 改设置：立即生效 + 防抖落盘。
  void update(void Function(AppSettings s) change) {
    change(value);
    notifyListeners();
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 300), () => _save());
  }

  Future<void> _save() async {
    try {
      final text = const JsonEncoder.withIndent('  ').convert(value.toJson());
      await writeTextFile(await _path, text);
    } catch (_) {
      // 存不下就算了，不影响正在用的设置
    }
  }

  /// 立即落盘（退出前调用）。
  Future<void> flush() async {
    _saveTimer?.cancel();
    await _save();
  }
}
