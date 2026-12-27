import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/document_store.dart';
import 'package:universal_writer/data/editor_repository.dart';
import 'package:universal_writer/data/io_platform.dart' as io;
import 'package:universal_writer/data/project_storage.dart';
import 'package:universal_writer/pages/editor/drama_outline_page.dart';
import 'package:universal_writer/pages/editor/editor_controller.dart';
import 'package:universal_writer/pages/editor/editor_shell.dart';
import 'package:universal_writer/widgets/editor/chapter_tree.dart';
import 'package:universal_writer/widgets/editor/editor_right_panel.dart';
import 'package:universal_writer/widgets/hover_scroll_text.dart';

void main() {
  testWidgets('剧作-大纲：总纲/卷纲/章纲各自独立编辑，切换不互相覆盖', (tester) async {
    final tempRoot = Directory.systemTemp.createTempSync('uw_drama_outline_test_');
    io.debugRootOverride =
        '${tempRoot.path}${Platform.pathSeparator}UniversalWriter';
    addTearDown(() {
      io.debugRootOverride = null;
      if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
    });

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
                {'id': 'c1', 'title': '第一章 甲', 'order': 0},
                {'id': 'c2', 'title': '第二章 乙', 'order': 1},
              ],
            },
          ],
        }),
      );
      await io.writeTextFile(
        io.joinPath(dir, '剧作.json'),
        jsonEncode({
          'version': 1,
          'bookOutline': '总纲X',
          'volumeOutlines': {'v1': '卷纲V1'},
          'chapterOutlines': {'c1': '章纲C1', 'c2': '章纲C2'},
        }),
      );
      await DocumentStore.i.openBook('b1', dir: dir);
    });

    final c1 = EditorRepository.i.chapterById('c1')!;
    final c2 = EditorRepository.i.chapterById('c2')!;
    final v1 = EditorRepository.i.volumeById('v1')!;
    final book = EditorRepository.i.current;
    final selection = ValueNotifier<String>('c1');
    addTearDown(selection.dispose);
    var edited = 0;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ValueListenableBuilder<String>(
          valueListenable: selection,
          builder: (_, s, _) => DramaOutlinePage(
            key: const ValueKey('drama-page'),
            chapter: s == 'c1' ? c1 : s == 'c2' ? c2 : null,
            volume: s == 'v1' ? v1 : null,
            onEdited: () => edited++,
          ),
        ),
      ),
    ));
    await tester.pump();

    TextEditingController ctrl() =>
        tester.widget<TextField>(find.byType(TextField)).controller!;
    Future<void> switchTo(String id) async {
      selection.value = id;
      await tester.pump();
      await tester.pump();
    }

    expect(ctrl().text, '章纲C1');

    // 改第一章章纲，然后切到第二章：不能把第一章的内容写进第二章
    await tester.enterText(find.byType(TextField), '改后的C1');
    await tester.pump();
    expect(edited, greaterThan(0));
    await switchTo('c2');
    expect(ctrl().text, '章纲C2');
    expect(c1.dramaOutline, '改后的C1');
    expect(c2.dramaOutline, '章纲C2');

    // 改第二章章纲，切到卷纲
    await tester.enterText(find.byType(TextField), '改后的C2');
    await tester.pump();
    await switchTo('v1');
    expect(ctrl().text, '卷纲V1');
    expect(c2.dramaOutline, '改后的C2');
    expect(v1.dramaOutline, '卷纲V1');

    // 改卷纲，切到作品总纲
    await tester.enterText(find.byType(TextField), '改后的V1');
    await tester.pump();
    await switchTo('book');
    expect(ctrl().text, '总纲X');
    expect(v1.dramaOutline, '改后的V1');
    expect(book.dramaOutline, '总纲X');

    // 改总纲，再切回第一章：三份内容依然各自保留
    await tester.enterText(find.byType(TextField), '改后的总纲');
    await tester.pump();
    await switchTo('c1');
    expect(ctrl().text, '改后的C1');
    expect(book.dramaOutline, '改后的总纲');
    expect(c1.dramaOutline, '改后的C1');
    expect(c2.dramaOutline, '改后的C2');
    expect(v1.dramaOutline, '改后的V1');

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await Future.delayed(const Duration(milliseconds: 50));
    });
  });

  testWidgets('剧作-大纲：左栏卷/章带卷纲章纲后缀并套用滚动，字数统计当前大纲',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final tempRoot = Directory.systemTemp.createTempSync('uw_drama_words_test_');
    io.debugRootOverride =
        '${tempRoot.path}${Platform.pathSeparator}UniversalWriter';
    addTearDown(() {
      io.debugRootOverride = null;
      if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
    });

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
                {'id': 'c1', 'title': '第一章 甲', 'order': 0},
                {'id': 'c2', 'title': '第二章 乙', 'order': 1},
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
            'c1': {'text': '一二三四五六七八九十', 'wordCount': 10},
            'c2': {'text': '两个字符', 'wordCount': 4},
          },
        }),
      );
      await io.writeTextFile(
        io.joinPath(dir, '剧作.json'),
        jsonEncode({
          'version': 1,
          'bookOutline': '总纲总纲总纲',
          'volumeOutlines': {'v1': '卷纲卷纲'},
          'chapterOutlines': {'c1': '章纲一', 'c2': '章纲二二二'},
        }),
      );
      await DocumentStore.i.openBook('b1', dir: dir);
    });

    await tester.pumpWidget(MaterialApp(
      home: EditorShell(
        bookId: 'b1',
        initialMode: EditorPaneMode.dramaOutline,
        initialChapterId: 'c1',
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    Finder rightText(String text) => find.descendant(
        of: find.byType(EditorRightPanel), matching: find.text(text));

    // 当前章是第一章：字数统计的是第一章章纲，不是正文
    expect(rightText('3 字'), findsOneWidget);
    expect(rightText('10 字'), findsNothing);

    // 左栏卷/章名用和作品名一样的横向滚动控件，字号调小到 14
    HoverScrollText treeTitle(String text) => tester
        .widgetList<HoverScrollText>(find.descendant(
          of: find.byType(ChapterTree),
          matching: find.byType(HoverScrollText),
        ))
        .firstWhere((w) => w.text == text);
    expect(treeTitle('第一卷').style?.fontSize, 14);

    // 左栏卷名后加「卷纲」，展开后章名后加「章纲」
    final tree = find.byType(ChapterTree);
    expect(
      find.descendant(of: tree, matching: find.text('卷纲')),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(of: tree, matching: find.byIcon(Icons.chevron_right)).first,
    );
    await tester.pump();
    expect(
      find.descendant(of: find.byType(ChapterTree), matching: find.text('章纲')),
      findsNWidgets(2),
    );
    expect(treeTitle('第一章 甲').style?.fontSize, 14);

    // 切到第二章，字数跟着第二章章纲（5 字）更新，不是正文的 4 字
    await tester.tap(find.descendant(
      of: find.byType(ChapterTree),
      matching: find.text('第二章 乙'),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(rightText('5 字'), findsOneWidget);
    expect(rightText('4 字'), findsNothing);

    // 选中第一卷：字数统计卷纲
    await tester.tap(find.descendant(
      of: find.byType(ChapterTree),
      matching: find.text('第一卷'),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(rightText('4 字'), findsOneWidget);
    expect(rightText('5 字'), findsNothing);

    // 选中总纲：字数统计总纲
    await tester.tap(find.descendant(
      of: find.byType(EditorRightPanel),
      matching: find.text('总纲'),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(rightText('6 字'), findsOneWidget);
    expect(rightText('4 字'), findsNothing);

    // 编辑总纲时字数实时变化
    await tester.enterText(
      find.descendant(
        of: find.byType(DramaOutlinePage),
        matching: find.byType(TextField),
      ),
      '一二三四五六七',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(rightText('7 字'), findsOneWidget);
    expect(rightText('6 字'), findsNothing);

    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await Future.delayed(const Duration(milliseconds: 100));
    });
  });
}
