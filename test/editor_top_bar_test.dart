// 真实顶栏的冒烟测试：点搜索框、切范围、切替换、下拉选卷/章，都不能抛异常。
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/text_search.dart';
import 'package:universal_writer/models/editor_models.dart';
import 'package:universal_writer/widgets/editor/editor_top_bar.dart';

void main() {
  testWidgets('编辑器顶栏：点开搜索/切范围/切替换都不报错', (tester) async {
    final searchCtrl = TextEditingController();
    final replaceCtrl = TextEditingController();

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Scaffold(
          body: Column(children: [
            EditorTopBar(
              searchCtrl: searchCtrl,
              replaceCtrl: replaceCtrl,
              searchHits: const [],
              searchTruncated: 0,
              searchScope: SearchScope.work,
              volumes: const [],
              currentVolumeTitle: '当前卷',
              onSearch: (_) {},
              onScopeChanged: (_) {},
              onScopeVolumeChanged: (_) {},
              onScopeChapterChanged: (_) {},
              onChapterFilterVolumeChanged: (_) {},
              onJumpToHit: (_) {},
              checkedKeys: const {},
              onToggleChecked: (_) {},
              onReplaceChecked: () {},
              onReplaceAllInChapter: () {},
            ),
            const Expanded(child: Center(child: Text('正文'))),
          ]),
        ),
      ),
    ));

    // 顶栏右侧不再有「查找/替换」按钮（移进弹窗里了）
    expect(find.text('替换'), findsNothing);
    expect(find.text('查找'), findsNothing);

    // 点搜索框
    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // 弹窗范围栏最右侧出现「查找 / 替换」
    expect(find.text('替换'), findsOneWidget);
    expect(find.text('查找'), findsOneWidget);

    // 点面板内部（范围按钮），面板不能消失
    await tester.tap(find.text('整部作品'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('范围'), findsOneWidget,
        reason: '点面板内部不应该把面板关掉');

    // 切到「替换」
    await tester.tap(find.text('替换'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('替换选中（0）'), findsOneWidget);
    // 替换区不再显示「只作用于… / 先在左侧选中一章」
    expect(find.textContaining('只作用于'), findsNothing);
    expect(find.text('先在左侧选中一章'), findsNothing);

    // 窄窗口下（替换行按钮多）不能出现溢出
    await tester.binding.setSurfaceSize(const Size(380, 700));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: '窄窗口下不应溢出');
    await tester.binding.setSurfaceSize(null);
    await tester.pumpAndSettle();

    // 切回「查找」：替换输入区应消失
    await tester.tap(find.text('查找'));
    await tester.pumpAndSettle();
    expect(find.text('替换选中（0）'), findsNothing);
    expect(find.text('范围'), findsOneWidget, reason: '切回查找后面板应还开着');

    // 点空白处收起
    await tester.tapAt(const Offset(600, 560));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('搜索框空着时，提示只在鼠标移上去才出现', (tester) async {
    final searchCtrl = TextEditingController();
    final replaceCtrl = TextEditingController();

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: EditorTopBar(
          searchCtrl: searchCtrl,
          replaceCtrl: replaceCtrl,
          searchHits: const [],
          searchTruncated: 0,
          searchScope: SearchScope.work,
          volumes: const [],
          currentVolumeTitle: '当前卷',
          onSearch: (_) {},
          onScopeChanged: (_) {},
          onScopeVolumeChanged: (_) {},
          onScopeChapterChanged: (_) {},
          onChapterFilterVolumeChanged: (_) {},
          onJumpToHit: (_) {},
          checkedKeys: const {},
          onToggleChecked: (_) {},
          onReplaceChecked: () {},
          onReplaceAllInChapter: () {},
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // 没悬停 → 不显示提示
    expect(find.text('查找并替换'), findsNothing);

    final field = find.byType(TextField).first;
    final center = tester.getCenter(field);
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: center);
    addTearDown(gesture.removePointer);
    await tester.pump();
    await gesture.moveTo(center + const Offset(1, 0));
    await tester.pump();

    expect(find.text('查找并替换'), findsOneWidget);

    // 移开 → 提示又消失
    await gesture.moveTo(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('查找并替换'), findsNothing);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('当前卷：点按钮弹下拉菜单选卷，面板不关', (tester) async {
    final searchCtrl = TextEditingController();
    final replaceCtrl = TextEditingController();
    final volumes = [
      Volume(id: 'v1', title: '第一卷', order: 0, chapters: [
        Chapter(id: 'c1', title: '第一章', order: 0),
      ]),
      Volume(id: 'v2', title: '第二卷', order: 1, chapters: [
        Chapter(id: 'c2', title: '第二章', order: 0),
      ]),
    ];
    final changed = <String?>[];

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: EditorTopBar(
          searchCtrl: searchCtrl,
          replaceCtrl: replaceCtrl,
          searchHits: const [],
          searchTruncated: 0,
          searchScope: SearchScope.volume,
          scopeVolumeId: 'v1',
          volumes: volumes,
          currentVolumeTitle: '当前卷',
          onSearch: (_) {},
          onScopeChanged: (_) {},
          onScopeVolumeChanged: changed.add,
          onScopeChapterChanged: (_) {},
          onChapterFilterVolumeChanged: (_) {},
          onJumpToHit: (_) {},
          checkedKeys: const {},
          onToggleChecked: (_) {},
          onReplaceChecked: () {},
          onReplaceAllInChapter: () {},
        ),
      ),
    ));

    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();
    expect(find.text('第一卷'), findsOneWidget);

    // 点文字只切范围，不弹菜单
    await tester.tap(find.text('第一卷'));
    await tester.pumpAndSettle();
    expect(find.text('第二卷'), findsNothing);

    // 只有点下拉箭头才弹出菜单
    await tester.tap(find.byKey(const ValueKey('scope-volume-dropdown')));
    await tester.pumpAndSettle();
    expect(find.text('第二卷'), findsOneWidget);
    await tester.tap(find.text('第二卷'));
    await tester.pumpAndSettle();

    expect(changed, ['v2']);
    expect(find.text('范围'), findsOneWidget, reason: '选完菜单后面板应保持打开');
    expect(tester.takeException(), isNull);
  });

  testWidgets('当前章：点按钮弹下拉菜单选章', (tester) async {
    final searchCtrl = TextEditingController();
    final replaceCtrl = TextEditingController();
    final volumes = [
      Volume(id: 'v1', title: '第一卷', order: 0, chapters: [
        Chapter(id: 'c1', title: '第一章', order: 0),
        Chapter(id: 'c2', title: '第二章', order: 1),
      ]),
      Volume(id: 'v2', title: '第二卷', order: 1, chapters: [
        Chapter(id: 'c3', title: '第三章', order: 0),
      ]),
    ];
    final changed = <String?>[];

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: EditorTopBar(
          searchCtrl: searchCtrl,
          replaceCtrl: replaceCtrl,
          searchHits: const [],
          searchTruncated: 0,
          searchScope: SearchScope.chapter,
          scopeChapterId: 'c2',
          volumes: volumes,
          currentVolumeTitle: '当前卷',
          onSearch: (_) {},
          onScopeChanged: (_) {},
          onScopeVolumeChanged: (_) {},
          onScopeChapterChanged: changed.add,
          onChapterFilterVolumeChanged: (_) {},
          onJumpToHit: (_) {},
          checkedKeys: const {},
          onToggleChecked: (_) {},
          onReplaceChecked: () {},
          onReplaceAllInChapter: () {},
        ),
      ),
    ));

    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();
    expect(find.text('第二章'), findsOneWidget);

    // 点文字不弹菜单
    await tester.tap(find.text('第二章'));
    await tester.pumpAndSettle();
    expect(find.text('第三章'), findsNothing);

    // 点下拉箭头才出现菜单
    await tester.tap(find.byKey(const ValueKey('scope-chapter-dropdown')));
    await tester.pumpAndSettle();
    expect(find.text('第三章'), findsOneWidget);
    await tester.tap(find.text('第三章'));
    await tester.pumpAndSettle();

    expect(changed, ['c3']);
    expect(find.text('范围'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('搜索框很窄时：面板保底 320 宽，范围选项和查找/替换仍可点', (tester) async {
    tester.view.physicalSize = const Size(800, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final searchCtrl = TextEditingController();
    final replaceCtrl = TextEditingController();
    final scopes = <SearchScope>[];

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: 280,
            child: EditorTopBar(
              searchCtrl: searchCtrl,
              replaceCtrl: replaceCtrl,
              searchHits: const [],
              searchTruncated: 0,
              searchScope: SearchScope.work,
              volumes: const [],
              currentVolumeTitle: '当前卷',
              onSearch: (_) {},
              onScopeChanged: scopes.add,
              onScopeVolumeChanged: (_) {},
              onScopeChapterChanged: (_) {},
              onChapterFilterVolumeChanged: (_) {},
              onJumpToHit: (_) {},
              checkedKeys: const {},
              onToggleChecked: (_) {},
              onReplaceChecked: () {},
              onReplaceAllInChapter: () {},
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: '窄搜索框下面板不能溢出');
    expect(
      tester.getSize(find.byKey(const ValueKey('editor-search-panel'))).width,
      greaterThanOrEqualTo(320),
    );

    // 范围选项仍可命中
    await tester.tap(find.text('当前卷'));
    await tester.pumpAndSettle();
    expect(scopes, [SearchScope.volume]);

    // 查找 / 替换仍可切换
    await tester.tap(find.text('替换'));
    await tester.pumpAndSettle();
    expect(find.text('替换选中（0）'), findsOneWidget);
    await tester.tap(find.text('查找'));
    await tester.pumpAndSettle();
    expect(find.text('替换选中（0）'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
