// 批量操作条：取消批量按钮和另外三个统一成同款胶囊（带图标）。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/widgets/batch_bar.dart';

void main() {
  testWidgets('取消批量与分组/导出/删除同款样式，点击有回调', (tester) async {
    var cancelled = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: BatchActionBar(
          selectedCount: 2,
          onCancel: () => cancelled++,
          onGroupAction: () {},
          onExport: () {},
          onDelete: () {},
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('取消批量'), findsOneWidget);
    // 取消批量前面也有图标
    expect(find.byIcon(Icons.close), findsOneWidget);
    expect(find.byIcon(Icons.drive_file_move), findsOneWidget);
    expect(find.byIcon(Icons.download), findsOneWidget);
    expect(find.byIcon(Icons.delete), findsOneWidget);
    // 不再是纯文字按钮
    expect(find.byType(TextButton), findsNothing);

    await tester.tap(find.text('取消批量'));
    await tester.pumpAndSettle();
    expect(cancelled, 1);
    expect(tester.takeException(), isNull);
  });
}
