// 卡片数据入口（CardRepository）。
//
// 卡片属于作品，整个作品只有一份卡片库。这里同样是 DocumentStore 的门面：
// 界面仍然用 DramaCard 读写，落盘时由 DocumentStore 换算成 v2 结构。
import '../models/drama_card_model.dart';
import 'document_store.dart';

class CardRepository {
  CardRepository._();
  static final CardRepository i = CardRepository._();

  DocumentStore get _store => DocumentStore.i;

  List<DramaCard> get all => _store.cardViews;
  List<DramaCard> get starred => _store.cardViews.where((c) => c.isStarred).toList();

  List<DramaCard> byType(CardType type) =>
      _store.cardViews.where((c) => c.type == type).toList();

  int countByType(CardType type) => byType(type).length;

  void add(DramaCard card) {
    _store.addCard(card);
  }

  void remove(String id) {
    _store.removeCard(id);
  }

  /// 界面上直接改了卡片对象（例如点收藏）后调用，标记需要落盘。
  void markDirty() => _store.markDirty();
}
