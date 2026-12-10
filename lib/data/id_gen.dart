/// 全局 ID 生成器。
///
/// 规范（《开发交接文档》5.8）：
/// - 作品 `book_<序号>`，三位补零：`book_001`
/// - 卷 `v<序号>`：`v1`
/// - 章 `c<序号>`：`c1`
/// - 卡片 `card_<序号>`，三位补零：`card_001`
///
/// 规则：全局唯一、不随名称变化、删除不复用。
/// 生成序号取「当前已有最大值 + 1」，并在内存里维护高水位，
/// 保证同一次运行内即使删掉最后一个也不会重新发号。
class IdGenerator {
  int _volume = 0;
  int _chapter = 0;
  int _card = 0;

  int get lastVolume => _volume;
  int get lastChapter => _chapter;
  int get lastCard => _card;

  /// 换了作品就归零，避免上一部作品的高水位带过来。
  void reset() {
    _volume = 0;
    _chapter = 0;
    _card = 0;
  }

  /// 从已有数据同步高水位，避免与磁盘上的 ID 撞号。
  void sync({
    Iterable<String> volumes = const [],
    Iterable<String> chapters = const [],
    Iterable<String> cards = const [],
  }) {
    _volume = _maxOf(volumes, _volume);
    _chapter = _maxOf(chapters, _chapter);
    _card = _maxOf(cards, _card);
  }

  String nextVolumeId() => 'v${++_volume}';

  String nextChapterId() => 'c${++_chapter}';

  String nextCardId() => 'card_${_pad3(++_card)}';

  /// `book_001` 形式的作品 ID。
  static String bookId(int seq) => 'book_${_pad3(seq)}';

  /// 从 `book_007` / `v12` / `c3` / `card_009` 里取出尾部数字。
  /// 解析不出来返回 0。
  static int seqOf(String id) {
    var end = id.length;
    while (end > 0 && _isDigit(id.codeUnitAt(end - 1))) {
      end--;
    }
    if (end == id.length) return 0; // 尾部没有数字
    final digits = id.substring(end);
    return int.tryParse(digits) ?? 0;
  }

  static int _maxOf(Iterable<String> ids, int current) {
    var max = current;
    for (final id in ids) {
      final n = seqOf(id);
      if (n > max) max = n;
    }
    return max;
  }

  static bool _isDigit(int code) => code >= 0x30 && code <= 0x39;

  static String _pad3(int n) => n.toString().padLeft(3, '0');
}
