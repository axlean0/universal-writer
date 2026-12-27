import 'package:flutter/material.dart' hide Card;
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/models/editor_models.dart';
import 'package:universal_writer/widgets/editor/editor_right_panel.dart';

void main() {
  testWidgets('快速查看筛选：几千章也不卡，打开先定位当前章所在的卷', (tester) async {
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final chaptersV1 = <Chapter>[
      for (var i = 1; i <= 2000; i++)
        Chapter(
          id: 'c$i',
          title: i == 2000
              ? '第2000章 ${'这是一个特别特别长的章节标题' * 6}'
              : '第$i章 标题$i',
          order: i - 1,
        ),
    ];
    final chaptersV2 = <Chapter>[
      Chapter(id: 'd1', title: '第二卷第一章', order: 0),
      Chapter(id: 'd2', title: '第二卷第二章', order: 1),
      Chapter(id: 'd3', title: '第二卷第三章', order: 2),
    ];
    final volumes = [
      Volume(id: 'v1', title: '第一卷', order: 0, chapters: chaptersV1),
      Volume(id: 'v2', title: '第二卷', order: 1, chapters: chaptersV2),
    ];
    final picked = <QuickViewTarget>[];

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Row(children: [
          const Expanded(child: SizedBox()),
          SizedBox(
            width: 260,
            height: 800,
            child: EditorRightPanel(
              editorMode: EditorMode.body,
              volumes: volumes,
              currentChapterId: 'c2000',
              currentVolumeId: 'v1',
              quickViewSelection: const QuickViewTarget.chapter('c2000'),
              onQuickViewTargetChanged: picked.add,
            ),
          ),
        ]),
      ),
    ));

    await tester.tap(find.byIcon(Icons.filter_list));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: '长标题不能溢出');

    // 默认落在当前章所在的卷：能看到第 2000 章，而不是从第一章开始全铺出来
    expect(find.byKey(const ValueKey('quick-view-chapter-c2000')), findsOneWidget);
    expect(find.byKey(const ValueKey('quick-view-chapter-c1')), findsNothing,
        reason: '章节列表要懒加载，不能一次把 2000 个都建出来');
    expect(find.byKey(const ValueKey('quick-view-chapter-d1')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('quick-view-chapter-c2000')),
        matching: find.text('当前'),
      ),
      findsOneWidget,
    );
    expect(find.text('当前卷'), findsOneWidget);

    // 换到第二卷后，选章节
    await tester.tap(find.byKey(const ValueKey('quick-view-volume-v2')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quick-view-chapter-c2000')), findsNothing);
    expect(find.byKey(const ValueKey('quick-view-chapter-d1')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('quick-view-chapter-d1')));
    await tester.pumpAndSettle();
    expect(picked, isNotEmpty);
    expect(picked.last.scope, QuickViewScope.chapter);
    expect(picked.last.chapterId, 'd1');
  });

  testWidgets('剧作-大纲筛选只列章节，不出现总纲/卷纲条目', (tester) async {
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final volumes = [
      Volume(id: 'v1', title: '第一卷', order: 0, chapters: [
        Chapter(id: 'c1', title: '第一章', order: 0),
        Chapter(id: 'c2', title: '第二章', order: 1),
      ]),
      Volume(id: 'v2', title: '第二卷', order: 1, chapters: [
        Chapter(id: 'c3', title: '第三章', order: 0),
      ]),
    ];

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Row(children: [
          const Expanded(child: SizedBox()),
          SizedBox(
            width: 260,
            height: 800,
            child: EditorRightPanel(
              editorMode: EditorMode.drama,
              volumes: volumes,
              currentChapterId: 'c3',
              currentVolumeId: 'v2',
              quickViewSelection: const QuickViewTarget.chapter('c3'),
            ),
          ),
        ]),
      ),
    ));

    await tester.tap(find.byIcon(Icons.filter_list));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    expect(find.byKey(const ValueKey('quick-view-chapter-c3')), findsOneWidget);
    expect(find.byKey(const ValueKey('quick-view-chapter-c1')), findsNothing,
        reason: '打开先选当前章所在的第二卷');
    expect(find.byKey(const ValueKey('quick-view-book-outline')), findsNothing);
    expect(find.byKey(const ValueKey('quick-view-volume-outline-v2')), findsNothing);
    expect(find.byKey(const ValueKey('quick-view-volume-outline-v1')), findsNothing);
    expect(find.textContaining('卷纲'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('quick-view-chapter-c3')),
        matching: find.text('当前'),
      ),
      findsOneWidget,
    );
  });
}
