// 右侧功能栏的组件测试：全屏按钮随状态切换、底部字数按钮保留。
import 'package:flutter/material.dart' hide Card;
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/models/card_filter.dart';
import 'package:universal_writer/models/card_model.dart';
import 'package:universal_writer/widgets/editor/editor_right_panel.dart';

Widget _host({required bool fullscreen, int wordCount = 0}) {
  return MaterialApp(
    home: Scaffold(
      body: Row(children: [
        Expanded(child: const SizedBox()),
        SizedBox(
          width: 260,
          height: 800,
          child: EditorRightPanel(
            isFullscreen: fullscreen,
            wordCount: wordCount,
            cards: const <Card>[],
            allCards: const <Card>[],
            cardFilter: CardFilter.all,
          ),
        ),
      ]),
    ),
  );
}

void main() {
  testWidgets('非全屏：显示「全屏」', (tester) async {
    await tester.pumpWidget(_host(fullscreen: false));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('全屏'), findsOneWidget);
    expect(find.byIcon(Icons.fullscreen), findsOneWidget);
    expect(find.text('退出全屏'), findsNothing);
  });

  testWidgets('全屏：变成「退出全屏」', (tester) async {
    await tester.pumpWidget(_host(fullscreen: true));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('退出全屏'), findsOneWidget);
    expect(find.byIcon(Icons.fullscreen_exit), findsOneWidget);
  });

  testWidgets('字数只在底部功能按钮里出现一次（不再有长条本章字数）', (tester) async {
    await tester.pumpWidget(_host(fullscreen: false, wordCount: 1234));
    await tester.pumpAndSettle();
    expect(find.text('1234 字'), findsOneWidget);
    expect(find.text('本章字数'), findsNothing);
  });
}
