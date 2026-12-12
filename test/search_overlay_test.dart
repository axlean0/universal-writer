// 搜索浮层的组件测试：确保点开面板不会抛异常，面板出现在搜索框下方。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/widgets/search_overlay.dart';

void main() {
  testWidgets('点开浮层不报错，面板内容显示在搜索框下方', (tester) async {
    var open = false;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(builder: (context, setState) {
          return Column(children: [
            const SizedBox(height: 20),
            SearchOverlay(
              visible: open,
              anchor: GestureDetector(
                onTap: () => setState(() => open = !open),
                child: Container(
                  height: 38,
                  color: Colors.white,
                  child: const Text('搜索框'),
                ),
              ),
              panel: Container(
                height: 200,
                color: Colors.white,
                child: const Text('面板内容'),
              ),
            ),
            const Expanded(child: Center(child: Text('正文区域'))),
          ]);
        }),
      ),
    ));

    // 点开
    await tester.tap(find.text('搜索框'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('面板内容'), findsOneWidget);

    // 面板应该盖在正文上方，而不是把正文挤下去
    final panelRect = tester.getRect(find.text('面板内容'));
    final bodyRect = tester.getRect(find.text('正文区域'));
    expect(panelRect.top, lessThan(bodyRect.bottom));

    // 再点一次收起（关闭逻辑由各界面自己的 TapRegion 负责，这里验收起不报错）
    await tester.tap(find.text('搜索框'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('面板内容'), findsNothing);
  });
}
