import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/document_store.dart';
import 'package:universal_writer/data/io_platform.dart' as io;
import 'package:universal_writer/data/project_storage.dart';
import 'package:universal_writer/pages/editor/body_outline_page.dart';
import 'package:universal_writer/pages/editor/drama_outline_page.dart';
import 'package:universal_writer/pages/editor/editor_controller.dart';
import 'package:universal_writer/pages/editor/editor_shell.dart';
import 'package:universal_writer/widgets/editor/chapter_tree.dart';
import 'package:universal_writer/widgets/editor/editor_right_panel.dart';

void main() {
  testWidgets('快速查看：正文-大纲看剧作纲，剧作-大纲看整章正文，筛选只预览不改当前章', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final tempRoot = Directory.systemTemp.createTempSync('uw_quick_view_test_');
    io.debugRootOverride =
        '${tempRoot.path}${Platform.pathSeparator}UniversalWriter';
    addTearDown(() {
      io.debugRootOverride = null;
      if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
    });

    final longBodyC1 =
        '第一章正文：${'这是正文内容。' * 80}【结尾C1】';
    await tester.runAsync(() async {
      final root = await ProjectStorage.booksRoot();
      final dir = io.joinPath(root, 'book_001');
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
                {'id': 'c1', 'title': '第一章 相遇', 'order': 0},
                {'id': 'c2', 'title': '第二章 启程', 'order': 1},
              ],
            },
            {
              'id': 'v2',
              'title': '第二卷',
              'order': 1,
              'chapters': [
                {'id': 'c3', 'title': '第三章 考验', 'order': 0},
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
            'c1': {'text': longBodyC1, 'wordCount': longBodyC1.length},
            'c2': {'text': '第二章正文内容', 'wordCount': 7},
            'c3': {'text': '第三章整章正文内容', 'wordCount': 9},
          },
        }),
      );
      await io.writeTextFile(
        io.joinPath(dir, '剧作.json'),
        jsonEncode({
          'version': 1,
          'bookOutline': '作品总纲-文字',
          'volumeOutlines': {
            'v1': '第一卷卷纲-文字',
            'v2': '第二卷卷纲-文字',
          },
          'chapterOutlines': {
            'c1': '第一章章纲-文字',
            'c2': '第二章章纲-文字',
            'c3': '第三章章纲-文字',
          },
        }),
      );
      await DocumentStore.i.openBook('b1', dir: dir);
    });

    Future<void> pumpShell({
      EditorPaneMode mode = EditorPaneMode.bodyOutline,
      String? chapterId,
    }) async {
      await tester.pumpWidget(MaterialApp(
        key: UniqueKey(),
        home: EditorShell(
          key: UniqueKey(),
          bookId: 'b1',
          initialMode: mode,
          initialChapterId: chapterId,
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    Finder rightText(String text) => find.descendant(
        of: find.byType(EditorRightPanel), matching: find.text(text));

    Future<void> openQuickViewPicker() async {
      await tester.tap(find.descendant(
        of: find.byType(EditorRightPanel),
        matching: find.byIcon(Icons.filter_list),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    Future<void> tapAndSettleDialog(Finder finder) async {
      await tester.tap(finder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    // ── 正文-大纲：快速查看显示剧作大纲 ──
    await pumpShell(chapterId: 'c1');
    expect(rightText('第一章章纲-文字'), findsOneWidget);
    expect(rightText('第一章正文'), findsNothing);
    // 正文模式下左栏不加「卷纲/章纲」后缀
    expect(
      find.descendant(
          of: find.byType(ChapterTree), matching: find.text('卷纲')),
      findsNothing,
    );
    expect(
      find.descendant(
          of: find.byType(ChapterTree), matching: find.text('章纲')),
      findsNothing,
    );

    // 打开筛选：默认先选当前章所在的卷；当前章有「当前」标记
    await openQuickViewPicker();
    expect(find.byKey(const ValueKey('quick-view-book-outline')), findsOneWidget);
    expect(find.byKey(const ValueKey('quick-view-volume-outline-v1')), findsOneWidget);
    expect(find.byKey(const ValueKey('quick-view-chapter-c1')), findsOneWidget);
    expect(find.byKey(const ValueKey('quick-view-chapter-c2')), findsOneWidget);
    expect(find.byKey(const ValueKey('quick-view-chapter-c3')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('quick-view-chapter-c1')),
        matching: find.text('当前'),
      ),
      findsOneWidget,
    );
    expect(find.text('第一卷 · 章纲'), findsOneWidget);

    // 选本卷卷纲：只改快速查看
    await tapAndSettleDialog(
        find.byKey(const ValueKey('quick-view-volume-outline-v1')));
    expect(rightText('第一卷卷纲-文字'), findsOneWidget);
    expect(rightText('第一章章纲-文字'), findsNothing);

    // 再打开筛选，仍先落在当前章所在的第一卷
    await openQuickViewPicker();
    expect(find.byKey(const ValueKey('quick-view-chapter-c1')), findsOneWidget);
    expect(find.byKey(const ValueKey('quick-view-chapter-c3')), findsNothing);

    // 先选第二卷，再选第三章的章纲：只改快速查看，不切当前章
    await tester.tap(find.byKey(const ValueKey('quick-view-volume-v2')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('quick-view-chapter-c3')), findsOneWidget);
    expect(find.byKey(const ValueKey('quick-view-chapter-c1')), findsNothing);
    await tapAndSettleDialog(find.byKey(const ValueKey('quick-view-chapter-c3')));
    expect(rightText('第三章章纲-文字'), findsOneWidget);
    expect(rightText('第一章章纲-文字'), findsNothing);
    final bodyFields = find.descendant(
      of: find.byType(BodyOutlinePage),
      matching: find.byType(TextField),
    );
    expect(
      tester.widget<TextField>(bodyFields.first).controller?.text,
      '第一章 相遇',
      reason: '选筛选只改变快速查看，不应切换当前章节',
    );

    // 再次打开筛选：仍然先落在当前章所在的卷（第一卷），不是正在预览的第二卷
    await openQuickViewPicker();
    expect(find.byKey(const ValueKey('quick-view-chapter-c1')), findsOneWidget);
    expect(find.byKey(const ValueKey('quick-view-chapter-c3')), findsNothing);
    await tapAndSettleDialog(find.byKey(const ValueKey('quick-view-book-outline')));
    expect(rightText('作品总纲-文字'), findsOneWidget);

    // 切换当前章（左栏点第二章）后，快速查看自动回到跟随当前章
    final chapterTree = find.byType(ChapterTree);
    await tester.tap(
      find.descendant(
        of: chapterTree,
        matching: find.byIcon(Icons.chevron_right),
      ).first,
    );
    await tester.pump();
    await tester.tap(find.descendant(
      of: find.byType(ChapterTree),
      matching: find.text('第二章 启程'),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(rightText('第二章章纲-文字'), findsOneWidget);
    expect(rightText('作品总纲-文字'), findsNothing);

    // ── 剧作-大纲：快速查看显示整章正文 ──
    await pumpShell(mode: EditorPaneMode.dramaOutline, chapterId: 'c1');
    expect(rightText(longBodyC1), findsOneWidget, reason: '整章正文不截断');
    expect(find.textContaining('· 章纲'), findsNothing);
    final titleFinder = find.descendant(
      of: find.byType(DramaOutlinePage),
      matching: find.text('第一章 相遇'),
    );
    expect(titleFinder, findsOneWidget);
    final title = tester.widget<Text>(titleFinder);
    expect(title.style?.fontSize, 40);
    expect(title.style?.fontWeight, FontWeight.w700);
    expect(title.style?.height, closeTo(48 / 40, 0.001));

    // 剧作模式的筛选只列章节，不含总纲/卷纲，当前章标「当前」
    await openQuickViewPicker();
    expect(find.byKey(const ValueKey('quick-view-chapter-c1')), findsOneWidget);
    expect(find.byKey(const ValueKey('quick-view-chapter-c2')), findsOneWidget);
    expect(find.byKey(const ValueKey('quick-view-book-outline')), findsNothing);
    expect(find.byKey(const ValueKey('quick-view-volume-outline-v1')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('quick-view-chapter-c1')),
        matching: find.text('当前'),
      ),
      findsOneWidget,
    );
    // 选第二卷第三章：快速查看切到整章正文，当前章不变
    await tester.tap(find.byKey(const ValueKey('quick-view-volume-v2')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tapAndSettleDialog(find.byKey(const ValueKey('quick-view-chapter-c3')));
    expect(rightText('第三章整章正文内容'), findsOneWidget);
    expect(rightText(longBodyC1), findsNothing);
    expect(
      find.descendant(
        of: find.byType(DramaOutlinePage),
        matching: find.text('第一章 相遇'),
      ),
      findsOneWidget,
    );

    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await Future.delayed(const Duration(milliseconds: 100));
    });
  });
}
