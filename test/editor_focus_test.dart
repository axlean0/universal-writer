// 专注 / 全屏 相关状态的单元测试（控制器层）与专注模式页面宽度测试。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/settings_store.dart';
import 'package:universal_writer/models/editor_models.dart';
import 'package:universal_writer/pages/editor/body_outline_page.dart';
import 'package:universal_writer/pages/editor/drama_outline_page.dart';
import 'package:universal_writer/pages/editor/editor_controller.dart';

void main() {
  test('专注模式：三区收起；退出后恢复', () {
    final c = EditorController();
    expect(c.isFocus, isFalse);

    c.enterFocus();
    expect(c.topVisible, isFalse);
    expect(c.leftVisible, isFalse);
    expect(c.rightVisible, isFalse);
    expect(c.isFocus, isTrue);

    c.exitFocus();
    expect(c.isFocus, isFalse);
    expect(c.topVisible, isTrue);
    expect(c.leftVisible, isTrue);
    expect(c.rightVisible, isTrue);
  });

  testWidgets('专注模式：正文页自适应铺满，不再被页宽限制', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final chapter = Chapter(id: 'c1', title: '第一章', order: 0);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: BodyOutlinePage(chapter: chapter, expandWidth: true),
      ),
    ));
    await tester.pump();

    // 左右 padding 各 32，其余宽度都铺满
    expect(
      tester.getSize(find.byType(TextField).first).width,
      closeTo(1200 - 64, 1),
    );

    // 非专注状态仍按设置里的页宽
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: BodyOutlinePage(chapter: chapter)),
    ));
    await tester.pump();
    final expected =
        SettingsStore.i.value.pageWidth.clamp(0.0, 1200 - 64).toDouble();
    expect(
      tester.getSize(find.byType(TextField).first).width,
      closeTo(expected, 1),
    );
  });

  testWidgets('专注模式：剧作页也自适应铺满', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final chapter = Chapter(id: 'c1', title: '第一章', order: 0);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DramaOutlinePage(chapter: chapter, expandWidth: true),
      ),
    ));
    await tester.pump();
    expect(
      tester.getSize(find.byType(TextField).first).width,
      closeTo(1200 - 64, 1),
    );
  });
}
