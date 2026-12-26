// 素材缩略图：图片显示真实图片，其他类型保持图标。
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart' hide MaterialType;
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/models/material_item.dart';
import 'package:universal_writer/widgets/material_card.dart';

/// 1x1 透明 PNG
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

MaterialItem _item(String id, MaterialType type) => MaterialItem(
      id: id,
      name: '测试素材',
      type: type,
      size: 100,
      group: '未归属',
      uploadedAt: DateTime(2026, 1, 1),
      lastOpenedAt: DateTime(2026, 1, 1),
    );

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('uw_thumb_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  testWidgets('图片素材存在时显示真实缩略图', (tester) async {
    final file = File('${tempDir.path}${Platform.pathSeparator}图.png');
    file.writeAsBytesSync(_png);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MaterialListRow(item: _item(file.path, MaterialType.image)),
      ),
    ));
    await tester.pump();

    expect(find.byType(Image), findsOneWidget);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('图片文件不存在时退回图标，不报错', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MaterialListRow(
            item: _item('${tempDir.path}${Platform.pathSeparator}不存在.png', MaterialType.image)),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNothing);
    expect(find.byIcon(Icons.image), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('非图片素材保持图标', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MaterialListRow(item: _item('x.pdf', MaterialType.pdf)),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNothing);
    expect(find.byIcon(Icons.picture_as_pdf), findsOneWidget);
  });

  testWidgets('网格卡片里的图片素材也显示缩略图', (tester) async {
    final file = File('${tempDir.path}${Platform.pathSeparator}图.png');
    file.writeAsBytesSync(_png);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 200,
          height: 300,
          child: MaterialGridCard(item: _item(file.path, MaterialType.image)),
        ),
      ),
    ));
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
