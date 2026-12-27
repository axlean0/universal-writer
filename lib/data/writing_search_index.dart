// 写作页（书架）顶栏搜索弹窗的全局索引。
//
// 搜索范围是书架上所有作品：
// - 作品：书名 + 简介；
// - 正文：所有卷章（标题 + 正文），未升级的 txt 先按解析结果算；
// - 大纲：剧作的总纲 / 卷纲 / 章纲（只收有内容的）；
// - 卡片：卡片库里的每张卡（当前版本的字段）；
// - 图谱：功能还没做，固定 0 条。
//
// 只用于顶栏弹窗的筛选和统计，不落盘；书架重新扫描时重建。
import 'package:flutter/foundation.dart';

import '../models/book.dart';
import '../models/card_model.dart';
import 'book_index.dart';
import 'io_adapter.dart';
import 'project_storage.dart';
import 'txt_work.dart';

/// 大纲命中的层级：整本总纲 / 卷纲 / 章纲。
enum OutlineScope { book, volume, chapter }

/// 搜索弹窗里的一条可检索内容。
class WritingSearchItem {
  /// 类型：work=作品、chapter=正文、outline=大纲、card=卡片、graph=图谱。
  final SearchType type;
  final String bookId;
  final String bookTitle;

  /// 主标题（作品为书名，正文为章名，大纲为「卷纲 · 第一卷」，卡片为卡名）。
  final String title;

  /// 副标题：位置/类型信息。
  final String subtitle;

  /// 用于搜索和结果摘要的内容（正文、大纲文本、卡片字段或作品简介）。
  final String content;

  final String? volumeId;
  final String? chapterId;

  /// 未升级 txt 的章节没有稳定 ID，跳转时按标题找。
  final String? chapterTitle;
  final OutlineScope? outlineScope;
  final String? cardId;

  const WritingSearchItem({
    required this.type,
    required this.bookId,
    required this.bookTitle,
    required this.title,
    this.subtitle = '',
    this.content = '',
    this.volumeId,
    this.chapterId,
    this.chapterTitle,
    this.outlineScope,
    this.cardId,
  });

  String get displayTitle =>
      type == SearchType.work ? '《$title》' : title;

  bool matches(String query) =>
      title.contains(query) || content.contains(query);
}

class WritingSearchIndex {
  final List<WritingSearchItem> items;

  /// 各类型的真实总数（不受当前关键词影响，和素材页弹窗一致）。
  final Map<SearchType, int> counts;

  const WritingSearchIndex({required this.items, required this.counts});

  static const WritingSearchIndex empty =
      WritingSearchIndex(items: [], counts: {});

  static String _location(String bookTitle, String volumeTitle) =>
      volumeTitle.isEmpty ? '《$bookTitle》' : '《$bookTitle》 · $volumeTitle';

  /// 读一遍书架上的作品，生成可搜索条目和类型数量。
  ///
  /// 单部作品读取失败只跳过这一部，不影响其它作品。
  static Future<WritingSearchIndex> build(List<BookEntry> entries) async {
    final works = <WritingSearchItem>[];
    final chapters = <WritingSearchItem>[];
    final outlines = <WritingSearchItem>[];
    final cards = <WritingSearchItem>[];

    for (final entry in entries) {
      final book = entry.book;
      works.add(WritingSearchItem(
        type: SearchType.work,
        bookId: book.id,
        bookTitle: book.title,
        title: book.title,
        subtitle: book.group.isEmpty || book.group == '未分类' ? '' : book.group,
        content: book.description,
      ));

      try {
        if (entry.isTxt) {
          final path = entry.txtPath;
          if (path == null) continue;
          final raw = await readTextFileLenient(path);
          if (raw == null) continue;
          final parsed = parseTxtWork(raw, book.title);
          for (final v in parsed.volumes) {
            final volumeTitle = v.title.trim();
            for (final c in v.chapters) {
              final title = c.title.trim();
              chapters.add(WritingSearchItem(
                type: SearchType.chapter,
                bookId: book.id,
                bookTitle: book.title,
                title: title.isEmpty ? '未命名章节' : title,
                subtitle: _location(book.title, volumeTitle),
                content: c.body,
                chapterTitle: c.title,
              ));
            }
          }
        } else if (entry.dir.isNotEmpty) {
          final storage = ProjectStorage.forDirectory(entry.dir);
          final editorBook = await storage.load();
          if (editorBook != null) {
            for (final v in editorBook.volumes) {
              final volumeTitle = v.title.trim();
              for (final c in v.chapters) {
                final title = c.title.trim();
                chapters.add(WritingSearchItem(
                  type: SearchType.chapter,
                  bookId: book.id,
                  bookTitle: book.title,
                  title: title.isEmpty ? '未命名章节' : title,
                  subtitle: _location(book.title, volumeTitle),
                  content: c.body,
                  volumeId: v.id,
                  chapterId: c.id,
                  chapterTitle: c.title,
                ));

                final chapterOutline = c.dramaOutline.trim();
                if (chapterOutline.isNotEmpty) {
                  outlines.add(WritingSearchItem(
                    type: SearchType.outline,
                    bookId: book.id,
                    bookTitle: book.title,
                    title: '章纲 · ${title.isEmpty ? '未命名章节' : title}',
                    subtitle: _location(book.title, volumeTitle),
                    content: chapterOutline,
                    volumeId: v.id,
                    chapterId: c.id,
                    chapterTitle: c.title,
                    outlineScope: OutlineScope.chapter,
                  ));
                }
              }

              final volumeOutline = v.dramaOutline.trim();
              if (volumeOutline.isNotEmpty) {
                outlines.add(WritingSearchItem(
                  type: SearchType.outline,
                  bookId: book.id,
                  bookTitle: book.title,
                  title: '卷纲 · ${volumeTitle.isEmpty ? '未命名卷' : volumeTitle}',
                  subtitle: '《${book.title}》',
                  content: volumeOutline,
                  volumeId: v.id,
                  outlineScope: OutlineScope.volume,
                ));
              }
            }

            final bookOutline = editorBook.dramaOutline.trim();
            if (bookOutline.isNotEmpty) {
              outlines.add(WritingSearchItem(
                type: SearchType.outline,
                bookId: book.id,
                bookTitle: book.title,
                title: '作品总纲',
                subtitle: '《${book.title}》',
                content: bookOutline,
                outlineScope: OutlineScope.book,
              ));
            }
          }

          final bookCards = await storage.loadCards() ?? const <Card>[];
          for (final card in bookCards) {
            final fields = card.currentVersion?.fields ?? const <String, String>{};
            final content = fields.entries
                .where((e) => e.value.trim().isNotEmpty)
                .map((e) => '${e.key}：${e.value}')
                .join('\n');
            cards.add(WritingSearchItem(
              type: SearchType.card,
              bookId: book.id,
              bookTitle: book.title,
              title: card.title.trim().isEmpty ? '未命名卡片' : card.title,
              subtitle: '《${book.title}》 · ${card.kind.label}',
              content: content,
              cardId: card.id,
            ));
          }
        }
      } catch (e) {
        // 单部作品内容有问题时仍保留「作品」这一条，不拖垮整个搜索。
        debugPrint('[搜索索引] 《${book.title}》读取失败：$e');
      }
    }

    final items = <WritingSearchItem>[
      ...works,
      ...chapters,
      ...outlines,
      ...cards,
    ];
    return WritingSearchIndex(
      items: List.unmodifiable(items),
      counts: {
        SearchType.work: works.length,
        SearchType.chapter: chapters.length,
        SearchType.outline: outlines.length,
        SearchType.card: cards.length,
        SearchType.graph: 0,
      },
    );
  }
}
