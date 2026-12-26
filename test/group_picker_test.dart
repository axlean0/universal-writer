// 分组选择器的组件测试：只列已有分组，末尾可新建分组。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/widgets/group_picker.dart';

void main() {
  testWidgets('只显示已有分组（不显示不存在的分组），点选会回调', (tester) async {
    String picked = '未分类';

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: GroupPicker(
          initialValue: '未分类',
          existingGroups: const ['长篇', '我的新分组'],
          onChanged: (v) => picked = v,
        ),
      ),
    ));

    expect(find.text('我的新分组'), findsOneWidget);
    expect(find.text('长篇'), findsOneWidget);
    expect(find.text('未分类'), findsWidgets);
    // 不存在的分组不再自动出现
    expect(find.text('短篇'), findsNothing);
    expect(find.text('随笔'), findsNothing);

    await tester.tap(find.text('我的新分组'));
    await tester.pumpAndSettle();
    expect(picked, '我的新分组');
    expect(tester.takeException(), isNull);
  });

  testWidgets('末尾「新建分组」：输入名称并确定后成为选中分组', (tester) async {
    String picked = '未分类';

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: GroupPicker(
          initialValue: '未分类',
          existingGroups: const ['长篇'],
          onChanged: (v) => picked = v,
        ),
      ),
    ));

    await tester.tap(find.text('新建分组'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '临时起的名字');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();

    expect(picked, '临时起的名字');
    expect(find.text('临时起的名字'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('点了别的分组后，新建分组输入框自动收起', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: GroupPicker(
          initialValue: '未分类',
          existingGroups: const ['长篇'],
          onChanged: (_) {},
        ),
      ),
    ));

    await tester.tap(find.text('新建分组'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);

    await tester.tap(find.text('长篇'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(tester.takeException(), isNull);
  });
}