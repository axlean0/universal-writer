// 卡片数据结构 v2：「一个标签 = 一个版本」。
//
// 依据《开发交接文档》第 5.5 节：
// - 卡片是一个稳定实体，id 永不变；
// - 卡片类型（kind）承担分类职责，标签只表示版本；
// - 每个版本是一份内容快照（自由键值对）；
// - currentTag 决定「默认显示哪个版本」，只是默认值，不改变已显式指定版本的引用。

/// 卡片类型（承担分类职责，不是版本）。
enum CardType { character, location, faction, item, event, worldSetting, custom }

extension CardTypeX on CardType {
  String get label {
    switch (this) {
      case CardType.character:
        return '角色';
      case CardType.location:
        return '地点';
      case CardType.faction:
        return '势力';
      case CardType.item:
        return '道具';
      case CardType.event:
        return '事件';
      case CardType.worldSetting:
        return '设定';
      case CardType.custom:
        return '自定义';
    }
  }

  /// 新建卡片时按类型预填的字段名（第 5.6 节「字段模板」）。
  /// 只是起手式，用户可以随意增删改。
  List<String> get defaultFields {
    switch (this) {
      case CardType.character:
        return ['姓名', '身份', '性格', '关系', '描述'];
      case CardType.location:
        return ['区域', '气候', '势力', '描述'];
      case CardType.faction:
        return ['性质', '首领', '立场', '描述'];
      case CardType.item:
        return ['外观', '功能', '来源', '描述'];
      case CardType.event:
        return ['时间', '地点', '参与者', '结果', '描述'];
      case CardType.worldSetting:
        return ['类别', '规则', '影响', '描述'];
      case CardType.custom:
        return ['描述'];
    }
  }
}

/// 一个版本 = 一个标签 + 一份内容快照。
class CardVersion {
  String tag;
  DateTime createdAt;
  Map<String, String> fields;

  CardVersion({
    required this.tag,
    DateTime? createdAt,
    Map<String, String>? fields,
  })  : createdAt = createdAt ?? DateTime.now(),
        fields = Map<String, String>.from(fields ?? const {});

  Map<String, dynamic> toJson() => {
        'tag': tag,
        'createdAt': createdAt.toIso8601String(),
        'fields': fields,
      };

  static CardVersion fromJson(Map<String, dynamic> json, {required int index}) {
    return CardVersion(
      tag: (json['tag'] as String?)?.trim().isNotEmpty == true
          ? json['tag'] as String
          : '版本${index + 1}',
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      fields: _stringMap(json['fields']),
    );
  }

  static Map<String, String> _stringMap(Object? raw) {
    final map = <String, String>{};
    if (raw is Map) {
      raw.forEach((k, v) {
        if (k is String) map[k] = v == null ? '' : '$v';
      });
    }
    return map;
  }
}

/// 卡片（v2）。整个作品唯一一份卡片库里的一个成员。
class Card {
  /// 稳定 ID，永不变（`card_<序号>`）。
  final String id;

  /// 卡片类型，承担分类职责。
  CardType kind;

  /// 卡名，跨版本共用。
  String title;

  /// 默认显示哪个版本。
  String currentTag;

  /// 收藏。
  bool starred;

  /// 所属卷（可空，暂未使用）。
  String? volumeId;

  /// 版本列表，顺序即创建顺序。
  List<CardVersion> versions;

  /// 引用该卡的章节 ID 列表（存 ID，不存名字）。
  List<String> chapterRefs;

  Card({
    required this.id,
    required this.title,
    this.kind = CardType.custom,
    String? currentTag,
    this.starred = false,
    this.volumeId,
    List<CardVersion>? versions,
    List<String>? chapterRefs,
  })  : versions = versions ?? <CardVersion>[],
        chapterRefs = chapterRefs ?? <String>[],
        currentTag = currentTag ?? '初版';

  /// 当前版本；版本列表为空时返回 null。
  CardVersion? get currentVersion {
    if (versions.isEmpty) return null;
    for (final v in versions) {
      if (v.tag == currentTag) return v;
    }
    return versions.first; // currentTag 指向的版本被删掉时回退到第一版
  }

  /// 当前版本的「描述」字段，卡片列表的摘要就取这里。
  String get currentDescription => currentVersion?.fields['描述'] ?? '';

  /// 所有版本标签。
  List<String> get tags => versions.map((v) => v.tag).toList();

  /// 切换当前版本。返回是否切换成功（标签不存在时不动）。
  bool setCurrentTag(String tag) {
    if (!versions.any((v) => v.tag == tag)) return false;
    currentTag = tag;
    return true;
  }

  CardVersion? versionByTag(String tag) {
    for (final v in versions) {
      if (v.tag == tag) return v;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'title': title,
        'currentTag': currentTag,
        'starred': starred,
        'volumeId': volumeId,
        'versions': versions.map((v) => v.toJson()).toList(),
        'chapterRefs': chapterRefs,
      };

  /// 宽容解析：任何字段缺失都用默认值兜底，单个卡片坏掉不影响整个卡片库。
  ///
  /// 同时兼容 v1 旧格式（扁平 `tags` + `description`，没有版本）：
  /// 旧卡视为「标签各一个版本」的单版本卡，版本名取旧标签。
  static Card fromJson(Map<String, dynamic> json) {
    final rawVersions = json['versions'];
    final versions = <CardVersion>[];
    if (rawVersions is List) {
      for (var i = 0; i < rawVersions.length; i++) {
        final item = rawVersions[i];
        if (item is Map<String, dynamic>) {
          versions.add(CardVersion.fromJson(item, index: i));
        }
      }
    }

    if (versions.isEmpty) {
      final legacyTags = _stringList(json['tags']);
      final legacyDesc = json['description'] as String? ?? '';
      final tagList = legacyTags.isEmpty ? <String>['初版'] : legacyTags;
      for (final tag in tagList) {
        versions.add(CardVersion(tag: tag, fields: {'描述': legacyDesc}));
      }
    }

    final rawCurrentTag = json['currentTag'] as String?;
    return Card(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      kind: _kindOf(json['kind'] ?? json['type']),
      currentTag: rawCurrentTag?.trim().isNotEmpty == true
          ? rawCurrentTag!
          : versions.first.tag,
      starred: json['starred'] as bool? ?? json['isStarred'] as bool? ?? false,
      volumeId: json['volumeId'] as String?,
      versions: versions,
      chapterRefs: _stringList(json['chapterRefs'] ?? json['associatedChapterIds']),
    );
  }

  static CardType _kindOf(Object? raw) {
    final name = raw is String ? raw : '';
    for (final t in CardType.values) {
      if (t.name == name) return t;
    }
    return CardType.custom;
  }

  static List<String> _stringList(Object? raw) {
    if (raw is! List) return <String>[];
    return raw.whereType<String>().toList();
  }
}
