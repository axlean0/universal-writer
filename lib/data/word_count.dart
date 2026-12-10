/// 全项目统一的字数统计口径。
///
/// 规则：中日韩等非 ASCII 字符按「字」计，连续的英文/数字按「单词」计，
/// 空白与换行不计。编辑器、正文落盘、书架总字数都用这一份实现，
/// 避免各处口径不一致导致同一章显示不同字数。
int countWords(String text) {
  if (text.isEmpty) return 0;
  int count = 0;
  bool inWord = false;
  for (int i = 0; i < text.length; i++) {
    final c = text[i];
    if (c == ' ' || c == '\n' || c == '\r' || c == '\t') {
      if (inWord) {
        count++;
        inWord = false;
      }
    } else if (c.codeUnitAt(0) > 127) {
      count++;
      inWord = false;
    } else {
      inWord = true;
    }
  }
  if (inWord) count++;
  return count;
}
