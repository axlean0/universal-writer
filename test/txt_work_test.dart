// 纯文本章节解析的单元测试。
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/txt_work.dart';

void main() {
  test('按「第X章」拆章，标题行不算进正文', () {
    const raw = '''
第一章 相遇
北境的寒风里，她第一次见到那个人。

第二章 启程
黎明时分，他们上路了。
''';
    final parsed = parseTxtWork(raw, '测试书');
    final chapters = parsed.volumes.single.chapters;

    expect(chapters.length, 2);
    expect(chapters[0].title, '第一章 相遇');
    expect(chapters[0].body, startsWith('北境的寒风里'));
    expect(chapters[0].body.contains('第一章 相遇'), isFalse);
    expect(chapters[1].title, '第二章 启程');
    expect(chapters[1].body, contains('黎明时分'));
  });

  test('识别「卷」：章归到对应卷下', () {
    const raw = '''
第一卷 觉醒
第一章 出发
他走了。
第二章 抵达
他到了。
第二卷 旅途
第三章 风雪
下雪了。
''';
    final parsed = parseTxtWork(raw, '测试书');
    expect(parsed.volumes.length, 2);
    expect(parsed.volumes[0].chapters.length, 2);
    expect(parsed.volumes[1].chapters.length, 1);
    expect(parsed.volumes[1].chapters.first.title, '第三章 风雪');
  });

  test('支持楔子 / 序章 / 番外', () {
    const raw = '''
楔子
很久以前。
序章 风起
故事开始。
番外 后来
结局之后。
''';
    final parsed = parseTxtWork(raw, '测试书');
    final chapters = parsed.volumes.single.chapters;
    expect(chapters.length, 3);
    expect(chapters[0].title, '楔子');
    expect(chapters[2].title, '番外 后来');
  });

  test('一个标题都认不出来时，整篇当一章', () {
    const raw = '这是一段没有任何章节标题的正文。\n第二行。';
    final parsed = parseTxtWork(raw, '我的小说');
    final chapters = parsed.volumes.single.chapters;
    expect(chapters.length, 1);
    expect(chapters.single.title, '我的小说');
    expect(chapters.single.body, contains('没有任何章节标题'));
  });

  test('开头的 BOM 会被去掉', () {
    final parsed = parseTxtWork('\uFEFF第一章 开始\n正文', '书');
    expect(parsed.volumes.single.chapters.first.title, '第一章 开始');
  });

  test('正文前的信息块归到「前言」，不算成第一章', () {
    const raw = '''
玄鉴仙族
作者:季越人
内容简介:一个少年……
第一章 出发
他走了。
''';
    final parsed = parseTxtWork(raw, '玄鉴仙族');
    final chapters = parsed.volumes.single.chapters;
    expect(chapters.first.title, '前言');
    expect(chapters.first.body, contains('作者:季越人'));
    expect(chapters[1].title, '第一章 出发');
  });

  test('显式写了「前言」标题时用它', () {
    const raw = '''
前言
写在前面的话。
第一章 开始
正文。
''';
    final parsed = parseTxtWork(raw, '书');
    expect(parsed.volumes.single.chapters.first.title, '前言');
  });

  test('中文数字章号也能认（第一百二十三章）', () {
    const raw = '''
第一百二十三章 终局
一切都结束了。
''';
    final parsed = parseTxtWork(raw, '书');
    expect(parsed.volumes.single.chapters.length, 1);
    expect(parsed.volumes.single.chapters.first.title, '第一百二十三章 终局');
  });
}
