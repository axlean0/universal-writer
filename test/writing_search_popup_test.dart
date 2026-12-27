import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/data/writing_search_index.dart';
import 'package:universal_writer/models/book.dart';
import 'package:universal_writer/widgets/search_filter_chips.dart';
import 'package:universal_writer/widgets/top_bar.dart';

void main() {
  testWidgets('写作页搜索弹窗：类型数量、按类型筛选、点结果跳转', (tester) async {
    final now = DateTime(2026, 1, 1);
    final books = [
      Book(
        id: 'b1',
        title: '测试书',
        description: '作品简介',
        createdAt: now,
        lastEditedAt: now,
      ),
    ];
    final items = [
      const WritingSearchItem(
        type: SearchType.work,
        bookId: 'b1',
        bookTitle: '测试书',
        title: '测试书',
        content: '作品共同关键词',
      ),
      const WritingSearchItem(
        type: SearchType.chapter,
        bookId: 'b1',
        bookTitle: '测试书',
        title: '第一章',
        subtitle: '《测试书》 · 第一卷',
        content: '正文共同关键词',
        volumeId: 'v1',
        chapterId: 'c1',
      ),
      const WritingSearchItem(
        type: SearchType.outline,
        bookId: 'b1',
        bookTitle: '测试书',
        title: '作品总纲',
        subtitle: '《测试书》',
        content: '大纲共同关键词',
        outlineScope: OutlineScope.book,
      ),
      const WritingSearchItem(
        type: SearchType.card,
        bookId: 'b1',
        bookTitle: '测试书',
        title: '林风',
        subtitle: '《测试书》 · 角色',
        content: '卡片共同关键词',
        cardId: 'card_001',
      ),
    ];
    final index = WritingSearchIndex(
      items: items,
      counts: {
        SearchType.work: 1,
        SearchType.chapter: 1,
        SearchType.outline: 1,
        SearchType.card: 1,
        SearchType.graph: 0,
      },
    );
    final opened = <({WritingSearchItem item, String query})>[];
    final queries = <String>[];

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          AppTopBar(
            books: books,
            trashedBooks: const [],
            onSearch: queries.add,
            onRestore: (_) {},
            onDeleteForever: (_) {},
            onClearTrash: () {},
            onToggleBatchMode: () {},
            currentSort: SortMode.nameAsc,
            onSortChanged: (_) {},
            onImportTap: () {},
            viewMode: ViewMode.multi,
            onOpenBook: (_) {},
            searchIndex: index,
            onOpenSearchItem: (item, query) =>
                opened.add((item: item, query: query)),
          ),
          const Expanded(child: SizedBox()),
        ]),
      ),
    ));

    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();

    // 数量用真实统计，0 也显示出来（图谱没有数据）
    Finder chipText(String text) => find.byWidgetPredicate(
          (w) => w is Text && w.textSpan?.toPlainText() == text,
        );
    expect(chipText('作品 (1)'), findsOneWidget);
    expect(chipText('正文 (1)'), findsOneWidget);
    expect(chipText('大纲 (1)'), findsOneWidget);
    expect(chipText('卡片 (1)'), findsOneWidget);
    expect(chipText('图谱 (0)'), findsOneWidget);
    final chips = tester.widget<SearchFilterChips>(find.byType(SearchFilterChips));
    expect(chips.showZeroCounts, isTrue);

    await tester.enterText(find.byType(TextField).first, '共同');
    await tester.pumpAndSettle();
    expect(find.text('《测试书》'), findsWidgets);
    expect(find.text('第一章'), findsOneWidget);
    expect(find.text('作品总纲'), findsOneWidget);
    expect(find.text('林风'), findsOneWidget);
    expect(queries, contains('共同'));

    // 只选「正文」：结果只剩正文命中
    await tester.tap(find.byKey(const ValueKey('search-filter-正文')));
    await tester.pumpAndSettle();
    expect(find.text('第一章'), findsOneWidget);
    expect(find.text('林风'), findsNothing);
    expect(find.text('作品总纲'), findsNothing);
    expect(find.text('《测试书》'), findsNothing);

    // 切回全部再只选「卡片」
    await tester.tap(find.byKey(const ValueKey('search-filter-全部')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('search-filter-卡片')));
    await tester.pumpAndSettle();
    expect(find.text('林风'), findsOneWidget);
    expect(find.text('第一章'), findsNothing);

    // 点结果：回调带上命中条目和关键词，弹窗关闭
    await tester.tap(find.text('林风'));
    await tester.pumpAndSettle();
    expect(opened.length, 1);
    expect(opened.single.item.type, SearchType.card);
    expect(opened.single.item.cardId, 'card_001');
    expect(opened.single.query, '共同');
    // 打开命中后清空搜索词，返回书架时列表不会被残留关键词筛空
    expect(queries.last, '');
    expect(find.byType(SearchFilterChips), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
