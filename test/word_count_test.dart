// 字数统计口径的单元测试。
//
// 规则：每个非空白字符算 1 个字（汉字、字母、数字、标点都算），空白不计。
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/word_count.dart';

void main() {
  test('多个数字分别计数', () {
    expect(countWords('123'), 3);
    expect(countWords('2026年'), 5);
  });

  test('数字后面紧跟汉字也要算上', () {
    expect(countWords('123字'), 4);
    expect(countWords('第1章'), 3);
  });

  test('汉字和标点各算一个字', () {
    expect(countWords('你好，世界！'), 6);
  });

  test('英文按字母计', () {
    expect(countWords('abc'), 3);
    expect(countWords('hello world'), 10);
  });

  test('空白不计（含换行、制表、全角空格）', () {
    expect(countWords(''), 0);
    expect(countWords('   '), 0);
    expect(countWords('a\nb\tc'), 3);
    expect(countWords('　　你好'), 2);
  });
}
