// 卡片数据入口（CardRepository）。
//
// 卡片属于作品，整个作品只有一份卡片库。这里只是 DocumentStore 的门面：
// 界面直接读写 Card（v2 结构），落盘由 DocumentStore 负责。
import '../models/card_model.dart';
import 'document_store.dart';

class CardRepository {
  CardRepository._();
  static final CardRepository i = CardRepository._();

  DocumentStore get _store => DocumentStore.i;

  List<Card> get all => _store.cards;
  List<Card> get starred => _store.cards.where((c) => c.starred).toList();

  List<Card> byKind(CardType kind) =>
      _store.cards.where((c) => c.kind == kind).toList();

  int countByKind(CardType kind) => byKind(kind).length;

  /// 章节 ID → 标题。卡片上展示「关联：第一章」时用，改名后自动跟着变。
  Map<String, String> get chapterTitles => _store.chapterTitles;

  void add(Card card) => _store.addCard(card);

  void replace(Card card) => _store.replaceCard(card);

  void remove(String id) => _store.removeCard(id);

  /// 界面上直接改了卡片对象（例如点收藏）后调用，标记需要落盘。
  void markDirty() => _store.markDirty();
}
