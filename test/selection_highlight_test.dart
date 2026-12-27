// 选中高亮：文件卡片、素材卡片在非批量模式下选中时也要有可见的高亮边框。
import 'package:flutter/material.dart' hide MaterialType;
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/models/file_item.dart';
import 'package:universal_writer/models/material_item.dart';
import 'package:universal_writer/theme/app_theme.dart';
import 'package:universal_writer/widgets/file_card.dart';
import 'package:universal_writer/widgets/material_card.dart';

bool _hasPrimaryBorder(WidgetTester tester) {
  return tester
      .widgetList<Container>(find.byType(Container))
      .any((c) {
    final d = c.decoration;
    if (d is! BoxDecoration) return false;
    final b = d.border;
    return b is Border && b.top.color == AppColors.primary && b.top.width == 1.5;
  });
}

void main() {
  final fileItem = FileItem(
    id: '作品A/正文.txt',
    name: '正文.txt',
    type: FileType.text,
    size: 12,
    createdAt: DateTime(2026, 12, 27),
    lastModifiedAt: DateTime(2026, 12, 27),
  );
  final material = MaterialItem(
    id: '素材/资料.txt',
    name: '资料.txt',
    type: MaterialType.document,
    uploadedAt: DateTime(2026, 12, 27),
    lastOpenedAt: DateTime(2026, 12, 27),
  );

  testWidgets('文件卡片：选中时出现主色高亮边框，未选中没有', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 300,
          height: 400,
          child: FileGridCard(item: fileItem, selected: true),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(_hasPrimaryBorder(tester), isTrue);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 300,
          height: 400,
          child: FileGridCard(item: fileItem, selected: false),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(_hasPrimaryBorder(tester), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('素材卡片：选中时出现主色高亮边框', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 300,
          height: 400,
          child: MaterialGridCard(item: material, selected: true),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(_hasPrimaryBorder(tester), isTrue);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 300,
          height: 400,
          child: MaterialGridCard(item: material, selected: false),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(_hasPrimaryBorder(tester), isFalse);
    expect(tester.takeException(), isNull);
  });
}
