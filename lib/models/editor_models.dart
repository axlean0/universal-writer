/// ── Editor Data Models ──

enum EditorMode { body, drama } // 正文 / 剧作
enum RightPanelMode { outline, card, graph } // 大纲 / 卡片 / 图谱

/// A chapter within a volume.
class Chapter {
  final String id;
  String title;
  String body;          // 正文内容
  String dramaOutline;  // 剧作章纲
  int wordCount;
  final int order;

  Chapter({
    required this.id,
    required this.title,
    this.body = '',
    this.dramaOutline = '',
    this.wordCount = 0,
    required this.order,
  });
}

/// A volume containing chapters.
class Volume {
  final String id;
  String title;
  final List<Chapter> chapters;
  String dramaOutline;  // 剧作卷纲
  final int order;

  Volume({
    required this.id,
    required this.title,
    this.chapters = const [],
    this.dramaOutline = '',
    required this.order,
  });
}

/// A book project.
class EditorBook {
  final String id;
  final String title;
  final List<Volume> volumes;
  String outlinePreview;  // 正文大纲预览（保留兼容）
  String dramaOutline;    // 剧作总纲

  EditorBook({
    required this.id,
    required this.title,
    this.volumes = const [],
    this.outlinePreview = '',
    this.dramaOutline = '',
  });
}

/// 右侧「快速查看」筛选里选中的内容来源。
///
/// 只影响快速查看显示什么，不会改变当前正在编辑的章节/卷。
enum QuickViewScope { book, volume, chapter }

class QuickViewTarget {
  final QuickViewScope scope;
  final String? volumeId;
  final String? chapterId;

  const QuickViewTarget.book()
      : scope = QuickViewScope.book,
        volumeId = null,
        chapterId = null;

  const QuickViewTarget.volume(String id)
      : scope = QuickViewScope.volume,
        volumeId = id,
        chapterId = null;

  const QuickViewTarget.chapter(String id)
      : scope = QuickViewScope.chapter,
        volumeId = null,
        chapterId = id;

  @override
  bool operator ==(Object other) =>
      other is QuickViewTarget &&
      other.scope == scope &&
      other.volumeId == volumeId &&
      other.chapterId == chapterId;

  @override
  int get hashCode => Object.hash(scope, volumeId, chapterId);
}
