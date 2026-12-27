// 悬停反馈：三个界面的「创建」卡片悬停时图标要变色/放大；「最近」背景不闪灰。
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide MaterialType;
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/theme/app_theme.dart';
import 'package:universal_writer/widgets/book_card.dart';
import 'package:universal_writer/widgets/file_card.dart';
import 'package:universal_writer/widgets/material_card.dart';
import 'package:universal_writer/widgets/recent_link.dart';

Future<void> _hover(WidgetTester tester, Finder target) async {
  final center = tester.getCenter(target);
  final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await gesture.addPointer(location: Offset.zero);
  addTearDown(gesture.removePointer);
  await tester.pump();
  await gesture.moveTo(center);
  await tester.pumpAndSettle();
}

final _windows = TargetPlatformVariant.only(TargetPlatform.windows);

void main() {
  testWidgets('创建新的作品：悬停时加号图标变高亮色', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: Center(child: SizedBox(width: 240, height: 400, child: CreateNewBookCard()))),
    ));
    await tester.pumpAndSettle();
    Icon icon() => tester.widget<Icon>(find.byIcon(Icons.add));
    expect(icon().color, AppColors.primary);

    await _hover(tester, find.byType(CreateNewBookCard));
    expect(icon().color, AppColors.secondary);
    expect(tester.takeException(), isNull);
  }, variant: _windows);

  testWidgets('新建文件（网格）：悬停时图标变高亮色', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(width: 300, height: 300, child: CreateNewFileGridCard(onTap: () {})),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    Icon icon() => tester.widget<Icon>(find.byIcon(Icons.create_new_folder));
    expect(icon().color, AppColors.outline);

    await _hover(tester, find.byType(CreateNewFileGridCard));
    expect(icon().color, AppColors.secondary);
    expect(tester.takeException(), isNull);
  }, variant: _windows);

  testWidgets('新建文件（列表）：悬停时加号图标变高亮色', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(child: CreateNewFileListRow(onTap: () {})),
      ),
    ));
    await tester.pumpAndSettle();
    Icon icon() => tester.widget<Icon>(find.byIcon(Icons.add));
    expect(icon().color, AppColors.primary);

    await _hover(tester, find.byType(CreateNewFileListRow));
    expect(icon().color, AppColors.secondary);
    expect(tester.takeException(), isNull);
  }, variant: _windows);

  testWidgets('新素材（网格）：悬停时图标变高亮色', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(width: 300, height: 300, child: UploadNewMaterialGridCard(onTap: () {})),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    Icon icon() => tester.widget<Icon>(find.byIcon(Icons.note_add));
    expect(icon().color, AppColors.outline);

    await _hover(tester, find.byType(UploadNewMaterialGridCard));
    expect(icon().color, AppColors.secondary);
    expect(tester.takeException(), isNull);
  }, variant: _windows);

  testWidgets('新素材（列表）：悬停时加号图标变高亮色', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(child: UploadNewMaterialListRow(onTap: () {})),
      ),
    ));
    await tester.pumpAndSettle();
    Icon icon() => tester.widget<Icon>(find.byIcon(Icons.add));
    expect(icon().color, AppColors.primary);

    await _hover(tester, find.byType(UploadNewMaterialListRow));
    expect(icon().color, AppColors.secondary);
    expect(tester.takeException(), isNull);
  }, variant: _windows);

  testWidgets('最近：未悬停时背景是「同色 0 透明」，不会闪灰', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: RecentLink(
            title: '测试作品',
            time: DateTime(2026, 12, 27, 9, 5),
            onTap: () {},
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    Color bgColor() {
      final w = tester.widget<AnimatedContainer>(find.byType(AnimatedContainer));
      return (w.decoration as BoxDecoration).color!;
    }

    final rest = bgColor();
    expect(rest.a, 0);
    // 透明但保留亮色 RGB，插值不会经过黑色
    expect(rest.r, AppColors.surfaceContainerLow.r);
    expect(rest.g, AppColors.surfaceContainerLow.g);
    expect(rest.b, AppColors.surfaceContainerLow.b);

    await _hover(tester, find.byType(RecentLink));
    expect(bgColor(), AppColors.surfaceContainerLow);
    expect(tester.takeException(), isNull);
  }, variant: _windows);
}
