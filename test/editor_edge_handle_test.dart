// 分界线箭头把手：两个状态都能画出来，点击能回调。
import 'package:flutter/material.dart' hide Card;
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/widgets/editor/editor_edge_handle.dart';

void main() {
  testWidgets('完整分界线把手与收起后的边缘箭头都能渲染，点击有回调', (tester) async {
    var taps = 0;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Row(children: [
          const SizedBox(width: 100),
          EditorEdgeHandle(
            axis: Axis.vertical,
            positive: false,
            fullLine: true,
            onTap: () => taps++,
          ),
          const SizedBox(width: 20),
          EditorEdgeHandle(
            axis: Axis.vertical,
            positive: true,
            fullLine: false,
            hitWidth: 32,
            hitHeight: 48,
            onTap: () => taps++,
          ),
          const SizedBox(width: 20),
          EditorEdgeHandle(
            axis: Axis.horizontal,
            positive: false,
            fullLine: true,
            lineOffset: 11,
            hitWidth: 64,
            hitHeight: 12,
            onTap: () => taps++,
          ),
        ]),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.byType(EditorEdgeHandle).first);
    await tester.pumpAndSettle();
    expect(taps, 1);
    expect(tester.takeException(), isNull);
  });
}
