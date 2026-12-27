// 统计页：四张卡不再重复、作品筛选可用、去掉了重复的「近期活跃度」。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/book_index.dart';
import 'package:universal_writer/data/io_platform.dart' as io;
import 'package:universal_writer/data/project_storage.dart';
import 'package:universal_writer/data/stats_store.dart';
import 'package:universal_writer/pages/stats_page.dart';

Future<void> _writeWork(String id, String title, int words) async {
  final booksRoot = await ProjectStorage.booksRoot();
  final dir = io.joinPath(booksRoot, title);
  await io.ensureDirectory(dir);
  await io.writeTextFile(
    io.joinPath(dir, '作品.json'),
    '{"id":"$id","title":"$title","createdAt":"2026-12-01T00:00:00.000Z","updatedAt":"2026-12-27T00:00:00.000Z"}',
  );
  await io.writeTextFile(
    io.joinPath(dir, '正文.json'),
    '{"chapters":{"c1":{"wordCount":$words}}}',
  );
}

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
      expect(find.text('创作热力图'), findsOneWidget);
      expect(find.text('历史'), findsOneWidget);
      expect(find.text('作品排行榜'), findsOneWidget);

      // 作品选择弹窗（只在宽屏验证一次交互）
      if (size.width == 1280) {
        // 卡片顺序：总字数 → 总作品数 → 今日新增 → 连续 → 累计时长
        final xWords = tester.getTopLeft(find.text('总字数')).dx;
        final xBooks = tester.getTopLeft(find.text('总作品数')).dx;
        final xToday = tester.getTopLeft(find.text('今日新增')).dx;
        expect(xWords < xBooks && xBooks < xToday, isTrue);
        await tester.tap(find.text('全部作品'));
        await tester.pumpAndSettle();
        expect(find.text('选择作品'), findsOneWidget);
        expect(find.text('所有作品合计'), findsOneWidget);
        await tester.tap(find.byIcon(Icons.close));
        await tester.pumpAndSettle();
        expect(find.text('选择作品'), findsNothing);
      }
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
    expect(find.textContaining('500 字'), findsWidgets);

    // 时间范围切换：日 -> 周 -> 月 -> 年 -> 历史 都不报错
    for (final label in ['周', '月', '年', '历史']) {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '切换到 $label 不应报错');
    }
    final now = DateTime.now();
    expect(find.textContaining('${now.year}年${now.month}月 - ${now.year}年${now.month}月'), findsOneWidget);
    expect(find.textContaining('历史'), findsWidgets);
  });

  testWidgets('作品筛选：选择某部作品后统计跟随', (tester) async {
    final tempRoot = Directory.systemTemp.createTempSync('uw_stats_filter_test_');
    io.debugRootOverride =
        '${tempRoot.path}${Platform.pathSeparator}UniversalWriter';
    StatsStore.debugReset();
    BookIndex.invalidate();
    addTearDown(() {
      io.debugRootOverride = null;
      StatsStore.debugReset();
      BookIndex.invalidate();
      if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
    });

    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.runAsync(() async {
      await _writeWork('b1', '作品A', 100);
      await _writeWork('b2', '作品B', 300);
      BookIndex.invalidate();
      await StatsStore.recordTotalWords('b1', 100);
      await StatsStore.recordTotalWords('b2', 300);
      await StatsStore.addMinutes('b1', 20);
      await StatsStore.addMinutes('b2', 40);
      // 先把作品列表读进缓存：widget 测试里真实文件 IO 不会自己完成，
      // 页面拿到缓存后才能在测试的假时钟里继续 _load。
      await BookIndex.scan(force: true);
    });

    await tester.pumpWidget(const MaterialApp(home: StatsPage()));
    await tester.runAsync(() async {
      await Future.delayed(const Duration(milliseconds: 800));
    });
    await tester.pumpAndSettle();

    expect(find.text('作品排行榜'), findsOneWidget);
    expect(find.text('共 2 部'), findsOneWidget);
    // 未筛选时：总字数 400 + 今日新增 400
    expect(find.text('400'), findsNWidgets(2));

    // 打开作品选择弹窗并选「作品A」
    await tester.tap(find.text('全部作品'));
    await tester.pumpAndSettle();
    expect(find.text('选择作品'), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(Dialog), matching: find.text('作品A')));
    await tester.pumpAndSettle();

    expect(find.textContaining('正在查看《作品A》'), findsOneWidget);
    // 选完后下拉按钮显示当前作品
    expect(find.text('作品A'), findsWidgets);
    // 总字数/累计时长不随筛选变化（仍为全部作品）；今日新增变为作品A的 100
    expect(find.text('400'), findsOneWidget);
    expect(find.text('100'), findsWidgets);
    expect(find.text('1.0'), findsOneWidget);

    // 累计时长点击切换成分钟（60 分钟）
    await tester.tap(find.text('累计时长'));
    await tester.pumpAndSettle();
    expect(find.text('60'), findsOneWidget);
    expect(find.text('分钟'), findsOneWidget);
    // 再点回小时
    await tester.tap(find.text('累计时长'));
    await tester.pumpAndSettle();
    expect(find.text('1.0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('排行榜只显示前 5 部，卡片同高不溢出', (tester) async {
    final tempRoot = Directory.systemTemp.createTempSync('uw_stats_top5_test_');
    io.debugRootOverride =
        '${tempRoot.path}${Platform.pathSeparator}UniversalWriter';
    StatsStore.debugReset();
    BookIndex.invalidate();
    addTearDown(() {
      io.debugRootOverride = null;
      StatsStore.debugReset();
      BookIndex.invalidate();
      if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
    });

    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.runAsync(() async {
      for (var i = 1; i <= 6; i++) {
        await _writeWork('b$i', '作品$i', (7 - i) * 100);
      }
      await BookIndex.scan(force: true);
      // 先把统计里的总字数对齐，避免页面加载时再写真文件（测试的假时钟里 IO 会卡住）
      await StatsStore.syncTotals({
        for (var i = 1; i <= 6; i++) 'b$i': (7 - i) * 100,
      });
    });

    await tester.pumpWidget(const MaterialApp(home: StatsPage()));
    await tester.runAsync(() async {
      await Future.delayed(const Duration(milliseconds: 800));
    });
    await tester.pumpAndSettle();

    expect(find.text('共 6 部'), findsOneWidget);
    for (var i = 1; i <= 5; i++) {
      expect(find.text('作品$i'), findsOneWidget, reason: '前 5 部应在排行榜');
    }
    expect(find.text('作品6'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('总字数点击切换精确数字，不加交互动效', (tester) async {
    final tempRoot = Directory.systemTemp.createTempSync('uw_stats_toggle_test_');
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

    await tester.runAsync(() async {
      await StatsStore.recordTotalWords('b1', 12345);
    });

    await tester.pumpWidget(const MaterialApp(home: StatsPage()));
    await tester.runAsync(() async {
      await Future.delayed(const Duration(milliseconds: 80));
    });
    await tester.pumpAndSettle();

    // 默认缩写：总字数 + 今日新增 都是 1.2k
    expect(find.text('1.2k'), findsNWidgets(2));
    expect(find.text('12345'), findsNothing);

    await tester.tap(find.text('总字数'));
    await tester.pumpAndSettle();
    expect(find.text('12345'), findsOneWidget);
    expect(find.text('1.2k'), findsOneWidget);

    // 再点一次切回缩写
    await tester.tap(find.text('总字数'));
    await tester.pumpAndSettle();
    expect(find.text('1.2k'), findsNWidgets(2));
    expect(find.text('12345'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}