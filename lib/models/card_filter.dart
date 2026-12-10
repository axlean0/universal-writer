// 卡片筛选条件。
//
// 「一个标签 = 一个版本」之外，界面上只需要两种筛选：
// - 收藏；
// - 按卡片类型（kind）。
// 正文-卡片的「筛选」菜单、剧作-卡片的「卡片统计」点击，都落到这里。
import 'card_model.dart';

enum CardFilterKind { all, starred, type }

class CardFilter {
  final CardFilterKind kind;
  final CardType? type;

  const CardFilter._(this.kind, this.type);

  static const all = CardFilter._(CardFilterKind.all, null);
  static const starred = CardFilter._(CardFilterKind.starred, null);
  static CardFilter ofType(CardType type) => CardFilter._(CardFilterKind.type, type);

  bool get isAll => kind == CardFilterKind.all;

  String get label {
    switch (kind) {
      case CardFilterKind.all:
        return '全部卡片';
      case CardFilterKind.starred:
        return '收藏';
      case CardFilterKind.type:
        return type?.label ?? '全部卡片';
    }
  }

  bool matches(Card card) {
    switch (kind) {
      case CardFilterKind.all:
        return true;
      case CardFilterKind.starred:
        return card.starred;
      case CardFilterKind.type:
        return card.kind == type;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is CardFilter && other.kind == kind && other.type == type;

  @override
  int get hashCode => Object.hash(kind, type);
}
