// 真实编辑器里的搜索回归：切换查找/替换、选卷/章范围、点命中跳章。
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/document_store.dart';
import 'package:universal_writer/data/io_platform.dart' as io;
import 'package:universal_writer/data/project_storage.dart';
import 'package:universal_writer/pages/editor/body_outline_page.dart';
import 'package:universal_writer/pages/editor/editor_shell.dart';
import 'package:universal_writer/widgets/editor/editor_top_bar.dart';

void main() {
  testWidgets('编辑器搜索：切换查找/替换、选卷/章范围、点命中跳章', (tester) async {
    final tempRoot = Directory.systemTemp.createTempSync('uw_editor_search_test_');
    io.debugRootOverride =
        '${tempRoot.path}${Platform.pathSeparator}UniversalWriter';
    addTearDown(() {
      io.debugRootOverride = null;
      if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
    });

    await tester.runAsync(() async {
      final booksRoot = await ProjectStorage.booksRoot();
      final dir = io.joinPath(booksRoot, '测试书');
      await io.ensureDirectory(dir);
      await io.writeTextFile(
        io.joinPath(dir, '作品.json'),
        jsonEncode({
          'version': 1,
          'id': 'b1',
          'title': '测试书',
          'volumes': [
            {
              'id': 'v1',
              'title': '第一卷',
              'order': 0,
              'chapters': [
                {'id': 'c1', 'title': '第一章', 'order': 0},
                {'id': 'c2', 'title': '第二章', 'order': 1},
              ],
            },
            {
              'id': 'v2',
              'title': '第二卷',
              'order': 1,
              'chapters': [
                {'id': 'c3', 'title': '第三章', 'order': 0},
              ],
            },
          ],
        }),
      );
      await io.writeTextFile(
        io.joinPath(dir, '正文.json'),
        jsonEncode({
          'version': 1,
          'chapters': {
            'c1': {'text': 'apple 第一章正文', 'wordCount': 8},
            'c2': {'text': 'apple 第二章正文', 'wordCount': 8},
            'c3': {'text': 'apple 第三章正文', 'wordCount': 8},
          },
        }),
      );
      await DocumentStore.i.openBook('b1', dir: dir);
    });

    await tester.pumpWidget(const MaterialApp(home: EditorShell(bookId: 'b1')));
    await tester.runAsync(() async {
      await Future.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final topBar = find.byType(EditorTopBar);
    expect(topBar, findsOneWidget);
    final field = find
        .descendant(of: topBar, matching: find.byType(TextField))
        .first;

    await tester.tap(field);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(field, 'apple');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('范围'), findsOneWidget);
    expect(find.text('3 条'), findsOneWidget);

    // 切替换再切回查找
    await tester.tap(find.text('替换'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('替换选中（0）'), findsOneWidget);
    await tester.tap(find.text('查找'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('替换选中（0）'), findsNothing);
    expect(find.text('范围'), findsOneWidget);

    // 当前卷下拉：选第二卷
    await tester.tap(find.byKey(const ValueKey('scope-volume-dropdown')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final menu = find.byKey(const ValueKey('scope-dropdown-menu'));
    expect(menu, findsOneWidget);
    await tester.tap(find.descendant(of: menu, matching: find.text('第二卷')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // 面板保持打开，且当前卷按钮显示第二卷
    expect(find.text('范围'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('scope-volume-label'))).data,
      '第二卷',
    );
    // 范围切到第二卷后，命中数应变成 1 条
    expect(find.text('1 条'), findsOneWidget);
    // 当前章下拉：选第一章
    await tester.tap(find.byKey(const ValueKey('scope-chapter-dropdown')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final menu2 = find.byKey(const ValueKey('scope-dropdown-menu'));
    expect(menu2, findsOneWidget);
    await tester.tap(find.descendant(of: menu2, matching: find.text('第一章')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('scope-chapter-label'))).data,
      '第一章',
    );
    expect(find.text('1 条'), findsOneWidget);

    // 切回整部作品：命中数回到 3 条，卷/章按钮回到「当前卷/当前章」
    await tester.tap(find.text('整部作品'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('3 条'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('scope-volume-label'))).data,
      '当前卷',
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('scope-chapter-label'))).data,
      '当前章',
    );

    // 再切到当前卷第二卷，点命中结果：跳到第三章并关闭面板
    await tester.tap(find.byKey(const ValueKey('scope-volume-dropdown')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final menu3 = find.byKey(const ValueKey('scope-dropdown-menu'));
    await tester.tap(find.descendant(of: menu3, matching: find.text('第二卷')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.descendant(
      of: find.byKey(const ValueKey('editor-search-panel')),
      matching: find.text('第三章'),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('范围'), findsNothing);
    final bodyFields = find.descendant(
      of: find.byType(BodyOutlinePage),
      matching: find.byType(TextField),
    );
    expect(
      tester.widget<TextField>(bodyFields.first).controller?.text,
      '第三章',
    );

    // 等防抖保存定时器走完，再卸载编辑器停掉时钟
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await Future.delayed(const Duration(milliseconds: 100));
    });
  });
}
