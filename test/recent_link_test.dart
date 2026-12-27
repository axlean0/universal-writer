// 「最近」跳转组件：标签统一是「最近」，悬停/点击有反馈。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/widgets/recent_link.dart';

void main() {
  testWidgets('显示「最近」+ 名称 + 时间，点击触发回调', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RecentLink(
          title: '超长的作品名称',
          time: DateTime(2026, 12, 27, 9, 5),
          tooltip: '打开这部作品',
          onTap: () => taps++,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('最近'), findsOneWidget);
    expect(find.text('超长的作品名称'), findsOneWidget);
    expect(find.textContaining('09:05'), findsOneWidget);
    // 名称不再斜体
    final title = tester.widget<Text>(find.text('超长的作品名称'));
    expect(title.style?.fontStyle, isNot(FontStyle.italic));

    await tester.tap(find.text('超长的作品名称'));
    await tester.pumpAndSettle();
    expect(taps, 1);
    expect(tester.takeException(), isNull);
  });
}
