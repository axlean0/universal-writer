// 文件界面数据源的单元测试（P3 验收：新建真的落盘、删除真的进回收站、系统文件可识别）。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/file_system_service.dart';
import 'package:universal_writer/data/io_platform.dart' as io;
import 'package:universal_writer/data/project_storage.dart';

void main() {
  late Directory tempRoot;
  late String booksRoot;

  setUp(() async {
    tempRoot = Directory.systemTemp.createTempSync('uw_files_test_');
    io.debugRootOverride = '${tempRoot.path}${Platform.pathSeparator}UniversalWriter';
    booksRoot = await ProjectStorage.booksRoot();
    await io.ensureDirectory(booksRoot);

    // 造一个作品目录：四个系统文件
    final bookDir = io.joinPath(booksRoot, 'book_001');
    await io.ensureDirectory(bookDir);
    for (final name in FileSystemService.systemFiles) {
      await io.createTextFile(io.joinPath(bookDir, name), '{"version":1}');
    }
    await io.ensureDirectory(io.joinPath(bookDir, '素材'));
  });

  tearDown(() {
    io.debugRootOverride = null;
    if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
  });

  test('根目录能列出作品，并识别成「作品」而不是普通文件夹', () async {
    final nodes = await FileSystemService.list(booksRoot);
    expect(nodes.length, 1);
    expect(nodes.first.name, 'book_001');
    expect(nodes.first.isBook, isTrue);
    expect(nodes.first.isDirectory, isTrue);
  });

  test('作品目录里能列出系统文件与素材目录，系统文件被标记', () async {
    final nodes = await FileSystemService.list(io.joinPath(booksRoot, 'book_001'));
    // 目录在前
    expect(nodes.first.name, '素材');
    expect(nodes.first.isDirectory, isTrue);

    final files = nodes.where((n) => !n.isDirectory).map((n) => n.name).toSet();
    expect(files, containsAll(['作品.json', '正文.json', '剧作.json', '卡片.json']));
    for (final n in nodes.where((n) => !n.isDirectory)) {
      expect(n.isSystem, isTrue, reason: '${n.name} 应被识别为系统文件');
    }
  });

  test('新建文件夹：磁盘上真的出现', () async {
    final ok = await FileSystemService.createFolder(booksRoot, '我的资料');
    expect(ok, isTrue);
    expect(Directory(io.joinPath(booksRoot, '我的资料')).existsSync(), isTrue);

    // 重名不允许
    expect(await FileSystemService.createFolder(booksRoot, '我的资料'), isFalse);
  });

  test('新建文本文档：自动补 .txt 后缀', () async {
    final ok = await FileSystemService.createText(booksRoot, '灵感');
    expect(ok, isTrue);
    expect(File(io.joinPath(booksRoot, '灵感.txt')).existsSync(), isTrue);
  });

  test('删除进回收站 → 列表里消失、回收站里能查到 → 可还原', () async {
    final bookDir = io.joinPath(booksRoot, 'book_001');
    final nodes = await FileSystemService.list(bookDir);
    final body = nodes.firstWhere((n) => n.name == '正文.json');

    final trashPath = await FileSystemService.moveToTrash(body);
    expect(trashPath, isNotNull);
    expect(File(io.joinPath(bookDir, '正文.json')).existsSync(), isFalse);

    final trash = await FileSystemService.listTrash();
    expect(trash.length, 1);
    expect(trash.first.name, '正文.json');
    expect(trash.first.relativePath, '作品/book_001/正文.json');

    expect(await FileSystemService.restore(trash.first), isTrue);
    expect(File(io.joinPath(bookDir, '正文.json')).existsSync(), isTrue);
    expect(await FileSystemService.listTrash(), isEmpty);
  });

  test('彻底删除：文件消失，时间戳目录也被清掉', () async {
    final bookDir = io.joinPath(booksRoot, 'book_001');
    final nodes = await FileSystemService.list(bookDir);
    final body = nodes.firstWhere((n) => n.name == '正文.json');

    await FileSystemService.moveToTrash(body);
    final trash = await FileSystemService.listTrash();
    await FileSystemService.deleteForever(trash.first);

    expect(await FileSystemService.listTrash(), isEmpty);
    final trashRoot = await ProjectStorage.trashRoot();
    expect((await io.listDirectory(trashRoot)), isEmpty, reason: '空的时间戳目录应被清掉');
  });

  test('改名：成功后会出现在新名字下，重名不改', () async {
    final bookDir = io.joinPath(booksRoot, 'book_001');
    final nodes = await FileSystemService.list(bookDir);
    final body = nodes.firstWhere((n) => n.name == '正文.json');

    expect(await FileSystemService.rename(body, '正文备份.json'), isTrue);
    expect(File(io.joinPath(bookDir, '正文备份.json')).existsSync(), isTrue);
    expect(File(io.joinPath(bookDir, '正文.json')).existsSync(), isFalse);

    final updated = await FileSystemService.list(bookDir);
    final renamed = updated.firstWhere((n) => n.name == '正文备份.json');
    // 改了名就不再被当成系统文件——界面会据此提示「可能读不到」
    expect(renamed.isSystem, isFalse);
  });

  test('回收站目录不会出现在文件列表里', () async {
    final bookDir = io.joinPath(booksRoot, 'book_001');
    final nodes = await FileSystemService.list(bookDir);
    final body = nodes.firstWhere((n) => n.name == '正文.json');
    await FileSystemService.moveToTrash(body);

    final rootNodes = await FileSystemService.list(booksRoot);
    expect(rootNodes.any((n) => n.name == ProjectStorage.trashDirName), isFalse);
  });
}
