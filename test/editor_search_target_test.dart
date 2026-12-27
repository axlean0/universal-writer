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
import 'package:universal_writer/widgets/editor/card_edit_dialog.dart';

void main() {
  testWidgets('搜索命中跳转：正文选词、大纲总纲/卷纲/章纲、卡片', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final tempRoot = Directory.systemTemp.createTempSync('uw_search_target_test_');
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
                {'id': 'c1', 'title': '第一章', 'order': 0},
                {'id': 'c2', 'title': '第二章', 'order': 1},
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
            'c1': {'text': '第一章正文', 'wordCount': 5},
            'c2': {'text': '第二章正文 关键词 target', 'wordCount': 10},
          },
        }),
      );
      await io.writeTextFile(
        io.joinPath(dir, '剧作.json'),
        jsonEncode({
          'version': 1,
          'bookOutline': '作品总纲内容',
          'volumeOutlines': {'v1': '第一卷大纲内容'},
          'chapterOutlines': {'c2': '第二章大纲内容'},
        }),
      );
      await io.writeTextFile(
        io.joinPath(dir, '卡片.json'),
        jsonEncode({
          'version': 2,
          'cards': [
            {
              'id': 'card_001',
              'kind': 'character',
              'title': '林风',
              'currentTag': '主角',
              'versions': [
                {
                  'tag': '主角',
                  'fields': {'描述': '卡片内容'},
                },
              ],
            },
          ],
        }),
      );
      await DocumentStore.i.openBook('b1', dir: dir);
    });

    Future<void> pumpShell({
      EditorPaneMode mode = EditorPaneMode.bodyOutline,
      String? chapterId,
      String? volumeId,
      bool noSelection = false,
      int? bodyStart,
      int? matchLength,
      String? cardId,
    }) async {
      await tester.pumpWidget(MaterialApp(
        key: UniqueKey(),
        home: EditorShell(
          key: UniqueKey(),
          bookId: 'b1',
          initialMode: mode,
          initialChapterId: chapterId,
          initialVolumeId: volumeId,
          initialNoSelection: noSelection,
          initialBodyStart: bodyStart,
          initialMatchLength: matchLength,
          initialCardId: cardId,
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    // 正文命中：选中第二章，并把命中的词选出来
    const body = '第二章正文 关键词 target';
    final hitStart = body.indexOf('关键词');
    await pumpShell(chapterId: 'c2', bodyStart: hitStart, matchLength: 3);
    final bodyFields = find.descendant(
      of: find.byType(BodyOutlinePage),
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(bodyFields.first).controller?.text, '第二章');
    final bodyCtrl = tester.widget<TextField>(bodyFields.last).controller!;
    expect(bodyCtrl.selection.baseOffset, hitStart);
    expect(bodyCtrl.selection.extentOffset, hitStart + 3);
    // 选词会触发一次落盘防抖
    await tester.pump(const Duration(milliseconds: 600));

    // 大纲命中：总纲（不选卷/章）
    await pumpShell(mode: EditorPaneMode.dramaOutline, noSelection: true);
    expect(find.byType(DramaOutlinePage), findsOneWidget);
    expect(
      find.descendant(
          of: find.byType(DramaOutlinePage), matching: find.text('作品总纲')),
      findsOneWidget,
    );

    // 大纲命中：卷纲（标题不再带「· 卷纲」后缀）
    await pumpShell(mode: EditorPaneMode.dramaOutline, volumeId: 'v1');
    expect(
      find.descendant(
          of: find.byType(DramaOutlinePage), matching: find.text('第一卷')),
      findsOneWidget,
    );

    // 大纲命中：章纲（标题只显示章节名）
    await pumpShell(mode: EditorPaneMode.dramaOutline, chapterId: 'c2');
    expect(
      find.descendant(
          of: find.byType(DramaOutlinePage), matching: find.text('第二章')),
      findsOneWidget,
    );

    // 卡片命中：进卡片库并把那张卡打开
    await pumpShell(mode: EditorPaneMode.dramaCard, cardId: 'card_001');
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(CardEditDialog), findsOneWidget);

    // 卸载编辑器，停掉计时/防抖
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 600));
    await tester.runAsync(() async {
      await Future.delayed(const Duration(milliseconds: 100));
    });
  });
}
