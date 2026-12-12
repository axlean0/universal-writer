// 真实顶栏的冒烟测试：点搜索框、切范围、切替换，都不能抛异常。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/text_search.dart';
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

    // 点搜索框
    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // 点面板内部（范围按钮），面板不能消失
    await tester.tap(find.text('当前卷'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('范围'), findsOneWidget,
        reason: '点面板内部不应该把面板关掉');

    // 切到「替换」
    await tester.tap(find.text('替换'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('替换选中（0）'), findsOneWidget);

    // 窄窗口下（替换行按钮多）不能出现溢出
    await tester.binding.setSurfaceSize(const Size(380, 700));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: '窄窗口下不应溢出');
    await tester.binding.setSurfaceSize(null);

    // 点空白处收起
    await tester.tapAt(const Offset(600, 560));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
