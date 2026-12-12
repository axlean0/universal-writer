// 全书 / 卷 / 章 三级搜索。
//
// 作者要的是「结果里直接看到关键词所在的段落，并高亮」，
// 所以命中项除了章节，还要带上上下文片段和命中位置。
import '../models/editor_models.dart';
import 'word_count.dart';

enum SearchScope { work, volume, chapter }

/// 一条命中：要么命中章标题，要么命中正文的某一处。
class SearchHit {
  final String chapterId;
  final String chapterTitle;
  final String volumeTitle;

  /// 命中在正文里的位置；标题命中时为 -1。
  final int bodyStart;
  final int matchLength;

  /// 用于显示的上下文片段。
  final String snippet;

  /// 命中在片段里的起点（用于高亮）。
  final int snippetMatchStart;

  final bool isTitleMatch;

  const SearchHit({
    required this.chapterId,
    required this.chapterTitle,
    required this.volumeTitle,
    required this.bodyStart,
    required this.matchLength,
    required this.snippet,
    required this.snippetMatchStart,
    required this.isTitleMatch,
  });
}

class SearchQuery {
  final String text;
  final SearchScope scope;

  /// scope 为 volume / chapter 时用
  final String? volumeId;
  final String? chapterId;

  /// 影响「当前章替换」等操作
  const SearchQuery({
    required this.text,
    this.scope = SearchScope.work,
    this.volumeId,
    this.chapterId,
  });
}

class SearchResultSet {
  final List<SearchHit> hits;

  /// 因为太多而被截掉的命中数（0 表示全部列出）
  final int truncated;

  const SearchResultSet(this.hits, this.truncated);

  int get total => hits.length + truncated;
  bool get isEmpty => hits.isEmpty;
}

/// 每章最多列这么多条，避免一个常用词把结果撑爆。
const int kMaxHitsPerChapter = 10;

/// 结果总数上限。
const int kMaxHits = 200;

/// 片段里命中前后各保留多少字。
const int kSnippetContext = 50;

SearchResultSet searchBook(EditorBook book, SearchQuery query) {
  final text = query.text;
  if (text.isEmpty) return const SearchResultSet([], 0);

  final hits = <SearchHit>[];
  var truncated = 0;

  bool inScopeVolume(Volume v) =>
      query.scope != SearchScope.volume || query.volumeId == v.id;
  bool inScopeChapter(Chapter c) =>
      query.scope != SearchScope.chapter || query.chapterId == c.id;

  for (final v in book.volumes) {
    if (!inScopeVolume(v)) continue;
    for (final c in v.chapters) {
      if (!inScopeChapter(c)) continue;

      // 1) 标题命中
      if (c.title.contains(text)) {
        hits.add(SearchHit(
          chapterId: c.id,
          chapterTitle: c.title,
          volumeTitle: v.title,
          bodyStart: -1,
          matchLength: text.length,
          snippet: c.title,
          snippetMatchStart: c.title.indexOf(text),
          isTitleMatch: true,
        ));
      }

      // 2) 正文命中（逐处列，带上下文）
      final positions = <int>[];
      var from = 0;
      while (true) {
        final at = c.body.indexOf(text, from);
        if (at < 0) break;
        positions.add(at);
        from = at + text.length;
      }

      var perChapter = 0;
      for (final at in positions) {
        if (perChapter >= kMaxHitsPerChapter || hits.length >= kMaxHits) {
          truncated++; // 超出上限的命中只计数，不列出来
          continue;
        }
        final start = at - kSnippetContext < 0 ? 0 : at - kSnippetContext;
        final end = at + text.length + kSnippetContext > c.body.length
            ? c.body.length
            : at + text.length + kSnippetContext;
        var snippet = c.body.substring(start, end);
        // 片段里把换行压成空格，列表才好显示
        snippet = snippet.replaceAll(RegExp(r'\s+'), ' ');
        final trimmed = snippet.trim();
        final leadTrim = snippet.length - snippet.replaceFirst(RegExp(r'^\s+'), '').length;

        hits.add(SearchHit(
          chapterId: c.id,
          chapterTitle: c.title,
          volumeTitle: v.title,
          bodyStart: at,
          matchLength: text.length,
          snippet: trimmed,
          snippetMatchStart: (at - start - leadTrim).clamp(0, trimmed.length),
          isTitleMatch: false,
        ));
        perChapter++;
      }
    }
  }

  return SearchResultSet(hits, truncated);
}

/// 当前章「全部替换」，返回替换次数。
int replaceAllInChapter(Chapter chapter, String from, String to) {
  if (from.isEmpty) return 0;
  var count = 0;
  var result = chapter.body;
  var index = 0;
  final buffer = StringBuffer();
  while (true) {
    final at = result.indexOf(from, index);
    if (at < 0) break;
    buffer.write(result.substring(index, at));
    buffer.write(to);
    index = at + from.length;
    count++;
  }
  if (count == 0) return 0;
  buffer.write(result.substring(index));
  chapter.body = buffer.toString();
  chapter.wordCount = countWords(chapter.body);
  return count;
}

/// 只替换某处（按正文位置），返回是否替换成功。
bool replaceOne(Chapter chapter, int bodyStart, String from, String to) {
  if (from.isEmpty || bodyStart < 0) return false;
  if (bodyStart + from.length > chapter.body.length) return false;
  if (chapter.body.substring(bodyStart, bodyStart + from.length) != from) {
    return false;
  }
  chapter.body = chapter.body.replaceRange(bodyStart, bodyStart + from.length, to);
  chapter.wordCount = countWords(chapter.body);
  return true;
}
