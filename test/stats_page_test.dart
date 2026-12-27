// 统计页：四张卡不再重复、作品筛选可用、去掉了重复的「近期活跃度」。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/io_platform.dart' as io;
import 'package:universal_writer/data/stats_store.dart';
import 'package:universal_writer/pages/stats_page.dart';

void main() {
  for (final size in const [Size(1280, 900), Size(600, 700), Size(480, 700), Size(360, 700)]) {
    testWidgets('统计页结构与去重 @${size.width.toInt()}px', (tester) async {
      final tempRoot = Directory.systemTemp.createTempSync('uw_stats_page_test_');
      io.debugRootOverride =
          '${tempRoot.path}${Platform.pathSeparator}UniversalWriter';
      StatsStore.debugReset();
      addTearDown(() {
        io.debugRootOverride = null;
        StatsStore.debugReset();
        if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
      });

      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: StatsPage()));
      // 等真实的磁盘 IO（扫描作品目录、读统计文件）完成
      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 80));
      });
      await tester.pumpAndSettle();

      // 四张统计卡互不重复
      expect(find.text('总字数'), findsOneWidget);
      expect(find.text('今日新增'), findsOneWidget);
      expect(find.text('总作品数'), findsOneWidget);
      expect(find.text('连续创作天数'), findsOneWidget);
      expect(find.text('累计时长'), findsOneWidget);

      // 作品筛选（之前是死控件）
      expect(find.text('全部作品'), findsOneWidget);
      // 重复的图表已删除
      expect(find.text('近期活跃度'), findsNothing);
      expect(find.text('写作趋势'), findsOneWidget);
      expect(find.text('创作热力图（近 20 周）'), findsOneWidget);
      expect(find.text('作品排行榜'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('统计页显示真实的累计/今日/时长数字', (tester) async {
    final tempRoot = Directory.systemTemp.createTempSync('uw_stats_page_test_');
    io.debugRootOverride =
        '${tempRoot.path}${Platform.pathSeparator}UniversalWriter';
    StatsStore.debugReset();
    addTearDown(() {
      io.debugRootOverride = null;
      StatsStore.debugReset();
      if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
    });

    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // 真实文件 IO 必须放在 runAsync 里，否则 widget 测试的假时钟会卡住
    await tester.runAsync(() async {
      await StatsStore.recordTotalWords('book_001', 500);
      await StatsStore.addMinutes('book_001', 90);
    });

    await tester.pumpWidget(const MaterialApp(home: StatsPage()));
    await tester.runAsync(() async {
      await Future.delayed(const Duration(milliseconds: 80));
    });
    await tester.pumpAndSettle();

    // 总字数和今日新增都是 500（真实写入的统计）
    expect(find.text('500'), findsNWidgets(2));
    // 90 分钟 = 1.5 小时
    expect(find.text('1.5'), findsOneWidget);
    // 连续 1 天
    expect(find.text('1'), findsOneWidget);
    // 趋势图上方给出真实合计
    expect(find.textContaining('峰值 500 字'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}