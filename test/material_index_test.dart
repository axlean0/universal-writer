// 素材数据源的单元测试：作品内素材 + 全局素材。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/io_platform.dart' as io;
import 'package:universal_writer/data/material_index.dart';
import 'package:universal_writer/data/project_storage.dart';
import 'package:universal_writer/models/material_item.dart';

void main() {
  late Directory tempRoot;
  late String booksRoot;
  late String dataRoot;

  setUp(() async {
    tempRoot = Directory.systemTemp.createTempSync('uw_mat_test_');
    io.debugRootOverride = '${tempRoot.path}${Platform.pathSeparator}UniversalWriter';
    booksRoot = await ProjectStorage.booksRoot();
    dataRoot = await ProjectStorage.dataRoot();
    await io.ensureDirectory(booksRoot);
    await io.ensureDirectory(dataRoot);

    // 一部作品，带素材
    final workMat = io.joinPath(io.joinPath(booksRoot, '创作一号'), '素材');
    await io.ensureDirectory(workMat);
    await io.writeTextFile(io.joinPath(workMat, '角色插画.png'), 'x');

    // 全局素材
    final global = io.joinPath(dataRoot, '素材');
    await io.ensureDirectory(global);
    await io.writeTextFile(io.joinPath(global, '参考资料.pdf'), 'y');
  });

  tearDown(() {
    io.debugRootOverride = null;
    if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
  });

  test('扫描：作品素材和全局素材都能读到，且标出来源', () async {
    final entries = await MaterialIndex.scan();
    expect(entries.length, 2);

    final img = entries.firstWhere((e) => e.name == '角色插画.png');
    expect(img.source, '创作一号');
    expect(img.type, MaterialType.image);

    final pdf = entries.firstWhere((e) => e.name == '参考资料.pdf');
    expect(pdf.source, '未归属');
    expect(pdf.type, MaterialType.pdf);
  });

  test('类型按扩展名识别', () {
    expect(MaterialIndex.typeOf('a.PNG'), MaterialType.image);
    expect(MaterialIndex.typeOf('a.mp4'), MaterialType.video);
    expect(MaterialIndex.typeOf('a.mp3'), MaterialType.audio);
    expect(MaterialIndex.typeOf('a.pdf'), MaterialType.pdf);
    expect(MaterialIndex.typeOf('a.docx'), MaterialType.document);
    expect(MaterialIndex.typeOf('a.zip'), MaterialType.other);
  });

  test('上传到全局 / 到某作品，文件真的复制过去', () async {
    final src = io.joinPath(dataRoot, '临时.png');
    await io.writeTextFile(src, 'z');

    expect(await MaterialIndex.upload([src], workTitle: null), 1);
    expect(File(io.joinPath(io.joinPath(dataRoot, '素材'), '临时.png')).existsSync(), isTrue);

    expect(await MaterialIndex.upload([src], workTitle: '创作一号'), 1);
    expect(
      File(io.joinPath(
              io.joinPath(io.joinPath(booksRoot, '创作一号'), '素材'), '临时.png'))
          .existsSync(),
      isTrue,
    );
  });

  test('删除素材：进统一回收站，扫描里消失', () async {
    final entries = await MaterialIndex.scan();
    final img = entries.firstWhere((e) => e.name == '角色插画.png');

    expect(await MaterialIndex.delete(img), isTrue);
    final after = await MaterialIndex.scan();
    expect(after.any((e) => e.name == '角色插画.png'), isFalse);

    final trash = await MaterialIndex.trash();
    expect(trash.any((t) => t.name == '角色插画.png'), isTrue);
  });
}
