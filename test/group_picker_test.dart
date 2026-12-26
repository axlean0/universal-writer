// 分组选择器的组件测试：能自由输入，也能点选现有分组。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/widgets/group_picker.dart';

void main() {
  testWidgets('显示已有分组，点选会回调；输入新分组也会回调', (tester) async {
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

    // 现有分组 + 固定分组都在
    expect(find.text('我的新分组'), findsOneWidget);
    expect(find.text('长篇'), findsOneWidget);
    expect(find.text('未分类'), findsWidgets);
    expect(find.text('短篇'), findsOneWidget);

    // 点选已有分组
    await tester.tap(find.text('我的新分组'));
    await tester.pumpAndSettle();
    expect(picked, '我的新分组');

    // 自由输入一个新分组
    await tester.enterText(find.byType(TextField), '临时起的名字');
    await tester.pumpAndSettle();
    expect(picked, '临时起的名字');
    expect(tester.takeException(), isNull);
  });
}
