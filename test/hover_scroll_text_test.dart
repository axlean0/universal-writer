// 悬停滚动文字：鼠标移上去滚到末尾一次，移开回开头。
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/widgets/hover_scroll_text.dart';

void main() {
  testWidgets('文字放不下时：悬停滚到末尾，移开回到开头', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 60,
            child: HoverScrollText('一二三四五六七八九十', style: const TextStyle(fontSize: 14)),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final scrollable = find.descendant(
      of: find.byType(HoverScrollText),
      matching: find.byType(Scrollable),
    );
    final state = tester.state<ScrollableState>(scrollable);
    final max = state.position.maxScrollExtent;
    expect(max, greaterThan(0), reason: '文字应该超出可用宽度');

    final center = tester.getCenter(find.byType(HoverScrollText));
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: center);
    addTearDown(gesture.removePointer);
    await tester.pump();
    // 微移一下，确保触发 enter 事件
    await gesture.moveTo(center + const Offset(1, 0));
    await tester.pump();

    // 滚到底需要一段时间，直接 pump 到动画结束
    await tester.pumpAndSettle();
    expect(state.position.pixels, closeTo(max, 0.5));

    // 移开鼠标 → 回到开头
    await gesture.moveTo(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(state.position.pixels, closeTo(0, 0.5));
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
