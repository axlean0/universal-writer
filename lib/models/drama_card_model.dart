enum CardType { character, location, faction, item, event, worldSetting, custom }

extension CardTypeX on CardType {
  String get label {
    switch (this) {
      case CardType.character:    return '角色';
      case CardType.location:     return '地点';
      case CardType.faction:      return '势力';
      case CardType.item:         return '道具';
      case CardType.event:        return '事件';
      case CardType.worldSetting: return '设定';
      case CardType.custom:       return '自定义';
    }
  }
}

class DramaCard {
  final String id;
  String title;
  String description;
  CardType type;
  List<String> tags;
  bool isStarred;
  /// V1 用章节名称做关联（便于展示）
  List<String> associatedChapters;

  /// 后续统一改用章节 ID 关联：章节改名也不会断链
  List<String> associatedChapterIds;

  String? volumeId;

  DramaCard({
    required this.id,
    required this.title,
    this.description = '',
    this.type = CardType.character,
    this.tags = const [],
    this.isStarred = false,
    this.associatedChapters = const [],
    this.associatedChapterIds = const [],
    this.volumeId,
  });
}
