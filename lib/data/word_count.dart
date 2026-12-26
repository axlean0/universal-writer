/// 全项目统一的字数统计口径。
///
/// 规则：**每个非空白字符算 1 个字**（汉字、字母、数字、标点都各算一个），
/// 空格、换行、制表符以及全角空格不计。编辑器、正文落盘、书架总字数、
/// 历史记录都用这一份实现，避免各处口径不一致。
///
/// 之前按「连续英文/数字算一个词」统计，导致「123」只算 1 字、数字后面
/// 紧跟汉字时数字还不被计入（作者反馈的问题），现改为逐字符统计。
int countWords(String text) {
  if (text.isEmpty) return 0;
  int count = 0;
  for (final rune in text.runes) {
    // 空白类（含换行、制表、全角空格、不换行空格）不计
    final s = String.fromCharCode(rune);
    if (s.trim().isEmpty) continue;
    count++;
  }
  return count;
}
