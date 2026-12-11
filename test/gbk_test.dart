// GBK 解码器的单元测试。中文 txt 很多是 GBK，Dart 只认 UTF-8，需要自己转。
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/gbk_table.dart';

void main() {
  test('常见汉字的 GBK 字节能正确还原', () {
    // 「中文测试」的 GBK 编码
    const bytes = [0xD6, 0xD0, 0xCE, 0xC4, 0xB2, 0xE2, 0xCA, 0xD4];
    expect(decodeGbk(bytes), '中文测试');
  });

  test('ASCII 原样保留', () {
    expect(decodeGbk([0x41, 0x42, 0x31, 0x20]), 'AB1 ');
  });

  test('中英混排', () {
    // 「第1章」= 第(B5DA) 1 章(D5C2)
    const bytes = [0xB5, 0xDA, 0x31, 0xD5, 0xC2];
    expect(decodeGbk(bytes), '第1章');
  });

  test('孤立的高位字节不会抛异常', () {
    final text = decodeGbk([0xD6]);
    expect(text.length, 1);
  });

  test('表长度与索引公式一致（126 段 × 190 项）', () {
    expect(gbkCodes.length, 126 * 190);
  });
}
