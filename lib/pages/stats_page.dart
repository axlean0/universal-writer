import 'dart:math';

import 'package:flutter/material.dart';

import '../data/book_index.dart';
import '../data/stats_store.dart';
import '../theme/app_theme.dart';
import '../widgets/sidebar.dart';

/// 统计界面。
///
/// 数据来源：
/// - 作品与字数：扫描磁盘上的作品目录（[BookIndex]）；
/// - 每日新增字数与写作时长：`<数据根>/统计.json`（[StatsStore]），
///   边写边记，历史量算不出来只能记。
/// - 可以按单部作品筛选；所有图表都来自真实数据。
class StatsPage extends StatefulWidget {
  final VoidCallback? onNavigateToWriting;
  final VoidCallback? onNavigateToFiles;
  final VoidCallback? onNavigateToMaterials;
  final VoidCallback? onNavigateToSettings;

  const StatsPage({
    super.key,
    this.onNavigateToWriting,
    this.onNavigateToFiles,
    this.onNavigateToMaterials,
    this.onNavigateToSettings,
  });

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  int _timeIndex = 0; // 0=日, 1=周, 2=月, 3=年
  int _metricIndex = 0; // 0=字数, 1=时长
  bool _loading = true;
  List<_BookRow> _books = [];

  /// null = 全部作品；否则只看这部作品。
  String? _bookFilter;

  /// 热力图统计近几周。
  static const int _heatWeeks = 10;

  /// 「总字数」是否展开成精确数字（点一下切换，不加交互动效）。
  bool _showExactTotalWords = false;

  /// 「累计时长」是否用分钟显示（默认小时，点一下切换）。
  bool _durationInMinutes = false;

  bool get _isWords => _metricIndex == 0;

  /// 图表里「时长」用分钟显示，更直观。
  String get _trendUnit => _isWords ? '字' : '分钟';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final scanned = [for (final e in await BookIndex.scan()) e.book];
      // 让统计文件里的总字数和磁盘对齐（新导入/外部改动也能算进来）
      await StatsStore.syncTotals({for (final b in scanned) b.id: b.wordCount});
      if (!mounted) return;
      setState(() {
        _books = [
          for (final b in scanned)
            _BookRow(id: b.id, name: b.title, words: b.wordCount),
        ]..sort((a, b) => b.words.compareTo(a.words));
        if (_bookFilter != null && !_books.any((b) => b.id == _bookFilter)) {
          _bookFilter = null;
        }
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  // ── 当前筛选下的真实数据 ──

  int get _totalWords => _bookFilter == null
      ? StatsStore.totalWords
      : StatsStore.totalWordsFor(_bookFilter!);

  int get _totalMinutes => _bookFilter == null
      ? StatsStore.totalMinutes
      : StatsStore.totalMinutesFor(_bookFilter!);

  int get _streak => _bookFilter == null
      ? StatsStore.streakDays
      : StatsStore.streakDaysOf(bookId: _bookFilter);

  int get _todayWords => StatsStore.wordsOn(DateTime.now(), bookId: _bookFilter);

  /// 顶部两张「总」卡永远统计所有作品，不随作品筛选变化。
  int get _allTotalWords => StatsStore.totalWords;
  int get _allTotalMinutes => StatsStore.totalMinutes;

  bool get _hasHistory => _totalWords > 0 || _totalMinutes > 0;

  String get _filterLabel {
    if (_bookFilter == null) return '全部作品';
    for (final b in _books) {
      if (b.id == _bookFilter) return b.name;
    }
    return '全部作品';
  }

  /// 当前时间范围（日/周/月/年/历史）下各桶的起始日。
  /// 日=当天；周=本周周一到今天；月=本月 1 号到今天；
  /// 年=今年 1 月到本月；历史=从第一条记录所在月起（跨度太长按年）。
  List<DateTime> get _dateBuckets {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    switch (_timeIndex) {
      case 0:
        return [today];
      case 1:
        final monday = today.subtract(Duration(days: today.weekday - 1));
        final out = <DateTime>[];
        var d = monday;
        while (!d.isAfter(today)) {
          out.add(d);
          d = d.add(const Duration(days: 1));
        }
        return out;
      case 2:
        return [
          for (var d = 1; d <= today.day; d++) DateTime(today.year, today.month, d)
        ];
      case 3:
        return [
          for (var m = 1; m <= now.month; m++) DateTime(now.year, m, 1)
        ];
      default:
        final first = StatsStore.firstRecordDay(bookId: _bookFilter) ?? today;
        final months =
            (now.year - first.year) * 12 + (now.month - first.month) + 1;
        if (months <= 24) {
          return [
            for (var i = 0; i < months; i++)
              DateTime(first.year, first.month + i, 1)
          ];
        }
        final years = now.year - first.year + 1;
        return [
          for (var i = 0; i < years; i++) DateTime(first.year + i, 1, 1)
        ];
    }
  }

  /// 历史视图是否因为跨度太长而按年合并（>24 个月）。
  bool get _historyYearly => _timeIndex == 4 && _dateBuckets.length > 24;

  DateTime _bucketEnd(DateTime start, int index) {
    final buckets = _dateBuckets;
    if (index + 1 < buckets.length) return buckets[index + 1];
    // 最后一个桶到今天为止
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day).add(const Duration(days: 1));
  }

  int _sumWords(DateTime start, DateTime end) {
    var total = 0;
    var day = start;
    while (day.isBefore(end)) {
      total += StatsStore.wordsOn(day, bookId: _bookFilter);
      day = day.add(const Duration(days: 1));
    }
    return total;
  }

  int _sumMinutes(DateTime start, DateTime end) {
    var total = 0;
    var day = start;
    while (day.isBefore(end)) {
      total += StatsStore.minutesOn(day, bookId: _bookFilter);
      day = day.add(const Duration(days: 1));
    }
    return total;
  }

  /// 当前范围 × 当前指标的原始取值。
  /// 日视图按小时（0 点到当前小时）；其余范围按日期桶求和。
  List<double> get _bucketValues {
    if (_timeIndex == 0) {
      final now = DateTime.now();
      return [
        for (var h = 0; h <= now.hour; h++)
          (_isWords
                  ? StatsStore.wordsAtHour(now, h, bookId: _bookFilter)
                  : StatsStore.minutesAtHour(now, h, bookId: _bookFilter))
              .toDouble(),
      ];
    }
    final buckets = _dateBuckets;
    return [
      for (var i = 0; i < buckets.length; i++)
        (_isWords
                ? _sumWords(buckets[i], _bucketEnd(buckets[i], i))
                : _sumMinutes(buckets[i], _bucketEnd(buckets[i], i)))
            .toDouble(),
    ];
  }

  /// 当前范围的横轴标签（日=小时，其余按日期）。
  List<String> get _bucketLabels {
    if (_timeIndex == 0) {
      final hour = DateTime.now().hour;
      return [for (var h = 0; h <= hour; h++) '$h时'];
    }
    return [for (final d in _dateBuckets) _labelFor(d)];
  }

  /// 折线/柱状图要的是 0~1 的归一化值。
  List<double> _normalized(List<double> raw) {
    final maxValue = raw.fold<double>(0, (m, v) => v > m ? v : m);
    if (maxValue <= 0) return List<double>.filled(raw.length, 0);
    return raw.map((v) => (v / maxValue).clamp(0.0, 1.0)).toList();
  }

  String _labelFor(DateTime d) {
    switch (_timeIndex) {
      case 0:
      case 1:
      case 2:
        return '${d.month}/${d.day}';
      case 3:
        return '${d.month}月';
      default:
        if (_historyYearly) return '${d.year}年';
        return '${d.year}年${d.month}月';
    }
  }

  /// 横轴最多显示几个标签（点太多时抽稀，避免挤在一起）。
  List<int> _labelIndexes(int count, {int maxLabels = 5}) {
    if (count <= maxLabels) return [for (var i = 0; i < count; i++) i];
    final set = <int>{0, count - 1};
    for (var i = 1; i < maxLabels - 1; i++) {
      set.add((i * (count - 1) / (maxLabels - 1)).round());
    }
    return set.toList()..sort();
  }

  String get _dateRange {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (_timeIndex == 0) {
      return '${today.year}年${today.month}月${today.day}日（按小时）';
    }
    final buckets = _dateBuckets;
    final first = buckets.first;
    switch (_timeIndex) {
      case 1:
      case 2:
        return '${first.month}月${first.day}日 - ${today.month}月${today.day}日';
      case 3:
        return '${now.year}年1月 - ${now.month}月';
      default:
        if (_historyYearly) return '${first.year}年 - ${now.year}年';
        return '${first.year}年${first.month}月 - ${now.year}年${now.month}月';
    }
  }

  String _formatCount(int n) {
    if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(2)}M';
    if (n >= 10000) return '${(n / 10000).toStringAsFixed(1)}k';
    return '$n';
  }

  /// 时长按「小时」显示（不足 1 小时也保留一位小数）。
  String _formatHours(int minutes) {
    if (minutes <= 0) return '0';
    final h = minutes / 60;
    if (h >= 100) return h.toStringAsFixed(0);
    return h.toStringAsFixed(1);
  }

  String _formatBucketValue(double v) {
    final n = v.round();
    return _isWords ? _formatCount(n) : '$n';
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= 768;

    return Scaffold(
      backgroundColor: AppColors.background,
      // 移动端底部导航放在最下面，不占内容宽度（之前误放在 Row 里会挤窄页面）
      body: Column(children: [
        Expanded(
          child: Row(children: [
            if (isDesktop) AppSidebar(
              currentRoute: 'stats',
              onNavigateToWriting: widget.onNavigateToWriting,
              onNavigateToFiles: widget.onNavigateToFiles,
              onNavigateToMaterials: widget.onNavigateToMaterials,
              onNavigateToSettings: widget.onNavigateToSettings,
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(32),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: AppSpacing.containerMaxWidth),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      _buildHeader(),
                      const SizedBox(height: 24),
                      _buildStatCards(),
                      const SizedBox(height: 24),
                      _buildControls(),
                      const SizedBox(height: 24),
                      _buildTrendChart(),
                      const SizedBox(height: 24),
                      LayoutBuilder(builder: (ctx, constraints) {
                        if (constraints.maxWidth > 800) {
                          // 两张卡片同高（320），热力图按卡片高度/宽度铺满
                          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            SizedBox(
                              width: 384,
                              height: 340,
                              child: _buildHeatmap(fillHeight: true),
                            ),
                            const SizedBox(width: 24),
                            Expanded(
                              child: SizedBox(height: 340, child: _buildRankings()),
                            ),
                          ]);
                        }
                        return Column(children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 384),
                              child: _buildHeatmap(),
                            ),
                          ),
                          const SizedBox(height: 24),
                          SizedBox(height: 340, child: _buildRankings()),
                        ]);
                      }),
                    ]),
                  ),
                ),
              ),
            ),
          ]),
        ),
        if (!isDesktop) _buildMobileNav(),
      ]),
    );
  }

  Widget _buildHeader() {
    final String subtitle;
    if (_loading) {
      subtitle = '正在统计…';
    } else if (!_hasHistory) {
      subtitle = _bookFilter == null
          ? '还没有写作记录：去写几段字，这里就会有数据'
          : '这部作品还没有写作记录';
    } else if (_bookFilter != null) {
      subtitle = '正在查看《$_filterLabel》的写作数据';
    } else {
      subtitle = '回顾你的创作历程与产出效率';
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('统计', style: TextStyle(fontSize: 40,
          fontWeight: FontWeight.w700, height: 48 / 40, letterSpacing: -0.8, color: AppColors.onBackground)),
      const SizedBox(height: 4),
      Text(subtitle, style: TextStyle(fontSize: 15,
          color: AppColors.onSurfaceVariant.withAlpha(180))),
    ]);
  }

  // ── 4 张互不重复的统计卡 ──

  Widget _buildStatCards() {
    final cards = [
      (
        '总字数',
        _showExactTotalWords ? '$_allTotalWords' : _formatCount(_allTotalWords),
        '字',
        Icons.text_fields
      ),
      ('总作品数', '${_books.length}', '部', Icons.menu_book),
      ('今日新增', _formatCount(_todayWords), '字', Icons.today),
      ('连续创作天数', '$_streak', '天', Icons.whatshot),
      (
        '累计时长',
        _durationInMinutes ? '$_allTotalMinutes' : _formatHours(_allTotalMinutes),
        _durationInMinutes ? '分钟' : '小时',
        Icons.timer
      ),
    ];
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      final columns = width >= 900
          ? 5
          : (width >= 700
              ? 4
              : (width >= 460 ? 2 : 1));
      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: 16,
            mainAxisSpacing: 16,
            mainAxisExtent: 116),
        itemCount: cards.length,
        itemBuilder: (_, i) {
        final (label, value, unit, icon) = cards[i];
        final card = Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: AppColors.outlineVariant)),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600,
                      letterSpacing: 0.6, color: AppColors.onSurfaceVariant)),
                  Icon(icon, size: 20, color: AppColors.outline),
                ]),
                Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.bottomLeft,
                      child: Text(value, style: const TextStyle(fontSize: 30,
                          fontWeight: FontWeight.w700, color: AppColors.primary)),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Padding(padding: const EdgeInsets.only(bottom: 3),
                      child: Text(unit, style: const TextStyle(fontSize: 15, color: AppColors.secondary))),
                ]),
              ]),
        );
        // 「总字数」「累计时长」点一下切换显示方式；按作者要求不加悬停/点击动效
        VoidCallback? onTap;
        if (i == 0) {
          onTap = () => setState(() => _showExactTotalWords = !_showExactTotalWords);
        } else if (i == 4) {
          onTap = () => setState(() => _durationInMinutes = !_durationInMinutes);
        }
        if (onTap != null) {
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: card,
          );
        }
        return card;
      },
      );
    });
  }

  // ── 筛选控件 ──

  Widget _buildControls() {
    return Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
      _buildWorkSelector(),
      _switcher(['日', '周', '月', '年', '历史'], _timeIndex, (i) => setState(() => _timeIndex = i)),
      const SizedBox(width: 8),
      _switcher(['字数', '时长'], _metricIndex, (i) => setState(() => _metricIndex = i)),
    ]);
  }

  Widget _buildWorkSelector() {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _showWorkPicker,
        hoverColor: AppColors.surfaceContainerHigh.withAlpha(140),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
              color: AppColors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: AppColors.outlineVariant)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 180),
              child: Text(_filterLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, color: AppColors.onSurface)),
            ),
            const SizedBox(width: 8),
            const Icon(Icons.expand_more, size: 18, color: AppColors.onSurfaceVariant),
          ]),
        ),
      ),
    );
  }

  /// 选择统计范围（全部作品 / 某部作品）的弹窗。
  Future<void> _showWorkPicker() async {
    const allValue = '__all__';
    final sorted = [..._books]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(24),
        child: Container(
          width: 340,
          constraints: const BoxConstraints(maxHeight: 440),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppRadius.xl),
            border: Border.all(color: AppColors.outlineVariant),
            boxShadow: [
              BoxShadow(color: Colors.black.withAlpha(18), blurRadius: 32, offset: const Offset(0, 12)),
            ],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 10, 10),
              child: Row(children: [
                const Expanded(
                  child: Text('选择作品',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.primary)),
                ),
                InkWell(
                  onTap: () => Navigator.of(ctx).pop(),
                  borderRadius: BorderRadius.circular(999),
                  child: const Padding(
                    padding: EdgeInsets.all(6),
                    child: Icon(Icons.close, size: 18, color: AppColors.outline),
                  ),
                ),
              ]),
            ),
            const Divider(height: 1, color: AppColors.outlineVariant),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
                children: [
                  _workTile(ctx, allValue, '全部作品', '所有作品合计', Icons.apps,
                      _bookFilter == null),
                  if (sorted.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                      child: Text('还没有作品', style: TextStyle(fontSize: 13, color: AppColors.outline)),
                    ),
                  for (final b in sorted)
                    _workTile(ctx, b.id, b.name, '${b.words} 字',
                        Icons.menu_book_outlined, _bookFilter == b.id),
                ],
              ),
            ),
          ]),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => _bookFilter = picked == allValue ? null : picked);
  }

  Widget _workTile(BuildContext ctx, String value, String name, String subtitle,
      IconData icon, bool selected) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.of(ctx).pop(value),
          child: Ink(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: selected ? AppColors.primary.withAlpha(10) : Colors.transparent,
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: Row(children: [
              Icon(icon, size: 20, color: selected ? AppColors.primary : AppColors.onSurfaceVariant),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                        color: AppColors.onSurface)),
                const SizedBox(height: 2),
                Text(subtitle, style: const TextStyle(fontSize: 11, color: AppColors.outline)),
              ])),
              if (selected) const Icon(Icons.check, size: 18, color: AppColors.primary),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _switcher(List<String> labels, int active, ValueChanged<int> onChanged) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: AppColors.surfaceContainerHigh, borderRadius: BorderRadius.circular(AppRadius.lg)),
      child: Row(mainAxisSize: MainAxisSize.min,
        children: labels.asMap().entries.map((e) {
          final sel = e.key == active;
          return GestureDetector(
            onTap: () => onChanged(e.key),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              decoration: BoxDecoration(
                color: sel ? AppColors.surfaceContainerLowest : Colors.transparent,
                borderRadius: BorderRadius.circular(AppRadius.normal),
                boxShadow: sel ? [BoxShadow(color: Colors.black.withAlpha(8), blurRadius: 2, offset: const Offset(0, 1))] : null,
              ),
              child: Text(e.value, style: TextStyle(fontSize: 15,
                  fontWeight: sel ? FontWeight.w700 : FontWeight.w400,
                  color: sel ? AppColors.primary : AppColors.onSurfaceVariant)),
            ),
          );
        }).toList(),
      ),
    );
  }

  // ── 趋势 ──

  Widget _buildTrendChart() {
    final values = _bucketValues;
    final peak = values.fold<double>(0, (m, v) => v > m ? v : m);
    final total = values.fold<double>(0, (s, v) => s + v);
    const periodNames = ['今日', '本周', '本月', '今年', '历史'];
    final periodName = periodNames[_timeIndex];
    final hasData = peak > 0;
    final summary = !hasData
        ? ''
        : (values.length == 1
            ? '$periodName：${_formatBucketValue(total)} $_trendUnit'
            : '$periodName峰值 ${_formatBucketValue(peak)} $_trendUnit · 合计 ${_formatBucketValue(total)} $_trendUnit');
    final labels = _bucketLabels;
    final normalized = _normalized(values);
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: AppColors.outlineVariant)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            const Text('写作趋势',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.primary)),
            Text(_dateRange, style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
          ],
        ),
        if (hasData) ...[
          const SizedBox(height: 6),
          Text(summary, style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
        ],
        const SizedBox(height: 16),
        SizedBox(
          height: 220,
          child: !hasData
              ? Center(
                  child: Text('$periodName还没有记录',
                      style: const TextStyle(fontSize: 13, color: AppColors.outline)),
                )
              : LayoutBuilder(builder: (ctx, chartConstraints) {
                  final maxLabels = chartConstraints.maxWidth < 420 ? 3 : 5;
                  return CustomPaint(
                    painter: _TrendChartPainter(
                      data: normalized,
                      maxLabel: _formatBucketValue(peak),
                      labels: labels,
                      labelIndexes: _labelIndexes(labels.length, maxLabels: maxLabels),
                    ),
                    size: const Size(double.infinity, 220),
                  );
                }),
        ),
      ]),
    );
  }

  /// 近 10 周、按周对齐的每日数据（周一在最上）。
  List<_HeatCell> _heatCells() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final thisMonday = today.subtract(Duration(days: today.weekday - 1));
    final start = thisMonday.subtract(const Duration(days: 7 * (_heatWeeks - 1)));
    final cells = <_HeatCell>[];
    for (var i = 0; i < _heatWeeks * 7; i++) {
      final day = start.add(Duration(days: i));
      final future = day.isAfter(today);
      final value = future
          ? 0
          : (_isWords
              ? StatsStore.wordsOn(day, bookId: _bookFilter)
              : StatsStore.minutesOn(day, bookId: _bookFilter));
      cells.add(_HeatCell(day: day, value: value, future: future));
    }
    return cells;
  }

  Color _heatColor(int value, int maxValue) {
    if (value <= 0 || maxValue <= 0) return AppColors.surfaceContainer;
    final ratio = value / maxValue;
    if (ratio > 0.75) return AppColors.secondary;
    if (ratio > 0.5) return AppColors.secondary.withAlpha(170);
    if (ratio > 0.25) return AppColors.secondary.withAlpha(110);
    return AppColors.secondary.withAlpha(55);
  }

  Widget _heatBox(_HeatCell c, int maxValue, double cellW, double cellH) {
    if (c.future) {
      // 未来日期占位：保持和过去格子一样的尺寸，格子才不会被挤歪
      return SizedBox(width: cellW, height: cellH);
    }
    return Tooltip(
      message: '${c.day.month}/${c.day.day} · ${c.value} $_trendUnit',
      waitDuration: const Duration(milliseconds: 250),
      child: Container(
        width: cellW,
        height: cellH,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(3),
          color: _heatColor(c.value, maxValue),
        ),
      ),
    );
  }

  Widget _buildHeatmap({bool fillHeight = false}) {
    final cells = _heatCells();
    final maxValue = cells.fold<int>(0, (m, c) => c.value > m ? c.value : m);

    final grid = LayoutBuilder(builder: (ctx, constraints) {
      const gap = 4.0;
      final cellW = ((constraints.maxWidth - gap * (_heatWeeks - 1)) / _heatWeeks)
          .clamp(12.0, 40.0);
      final cellH = constraints.maxHeight.isFinite
          ? ((constraints.maxHeight - gap * 6) / 7).clamp(12.0, 40.0)
          : cellW;
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var w = 0; w < _heatWeeks; w++) ...[
              if (w > 0) SizedBox(width: gap),
              Column(children: [
                for (var d = 0; d < 7; d++) ...[
                  if (d > 0) SizedBox(height: gap),
                  _heatBox(cells[w * 7 + d], maxValue, cellW, cellH),
                ],
              ]),
            ],
          ],
        ),
      );
    });

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: AppColors.outlineVariant)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            const Text('创作热力图',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.primary)),
            Row(mainAxisSize: MainAxisSize.min, children: [
              const Text('少', style: TextStyle(fontSize: 10, color: AppColors.onSurfaceVariant)),
              const SizedBox(width: 4),
              Container(width: 10, height: 10, decoration: BoxDecoration(borderRadius: BorderRadius.circular(1), color: AppColors.surfaceContainer)),
              const SizedBox(width: 2),
              Container(width: 10, height: 10, decoration: BoxDecoration(borderRadius: BorderRadius.circular(1), color: AppColors.secondary.withAlpha(55))),
              const SizedBox(width: 2),
              Container(width: 10, height: 10, decoration: BoxDecoration(borderRadius: BorderRadius.circular(1), color: AppColors.secondary.withAlpha(110))),
              const SizedBox(width: 2),
              Container(width: 10, height: 10, decoration: BoxDecoration(borderRadius: BorderRadius.circular(1), color: AppColors.secondary.withAlpha(170))),
              const SizedBox(width: 2),
              Container(width: 10, height: 10, decoration: BoxDecoration(borderRadius: BorderRadius.circular(1), color: AppColors.secondary)),
              const SizedBox(width: 4),
              const Text('多', style: TextStyle(fontSize: 10, color: AppColors.onSurfaceVariant)),
            ]),
          ],
        ),
        const SizedBox(height: 16),
        // 宽屏：按卡片高度把格子铺满；窄屏：按宽度自然排布
        if (fillHeight) Expanded(child: grid) else grid,
      ]),
    );
  }

  // ── 排行榜 ──

  /// 作品排行榜：按真实字数排。
  Widget _buildRankings() {
    final top = _books.take(5).toList();
    final maxWords = top.isEmpty ? 1 : max(top.first.words, 1);
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: AppColors.outlineVariant)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            const Text('作品排行榜',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.primary)),
            Text('共 ${_books.length} 部',
                style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
          ],
        ),
        const SizedBox(height: 16),
        // 列表区放进可滚动区域：5 部作品放得下就完整显示，
        // 字体偏大/条目较多时滚动而不是溢出（底部不再出现黄黑条）
        Expanded(
          child: top.isEmpty
              ? const Align(
                  alignment: Alignment.topLeft,
                  child: Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('还没有作品', style: TextStyle(fontSize: 13, color: AppColors.outline)),
                  ),
                )
              : SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ...top.asMap().entries.map((e) {
                        final idx = e.key;
                        final row = e.value;
                        final pct = maxWords == 0 ? 0.0 : row.words / maxWords;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Row(children: [
                            Container(width: 24, height: 24, alignment: Alignment.center,
                              decoration: BoxDecoration(shape: BoxShape.circle,
                                color: idx == 0 ? AppColors.primary : AppColors.surfaceContainerHighest),
                              child: Text('${idx + 1}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700,
                                  color: idx == 0 ? Colors.white : AppColors.onSurfaceVariant))),
                            const SizedBox(width: 12),
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(row.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.onSurface)),
                              const SizedBox(height: 4),
                              Container(height: 6, decoration: BoxDecoration(color: AppColors.surfaceContainerHigh, borderRadius: BorderRadius.circular(3)),
                                child: FractionallySizedBox(alignment: Alignment.centerLeft, widthFactor: pct.clamp(0.0, 1.0),
                                  child: Container(decoration: BoxDecoration(color: AppColors.secondary, borderRadius: BorderRadius.circular(3))))),
                            ])),
                            const SizedBox(width: 12),
                            Text('${row.words}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primary)),
                          ]),
                        );
                      }),
                    ],
                  ),
                ),
        ),
      ]),
    );
  }

  // ── 移动端底部导航 ──

  Widget _buildMobileNav() {
    return Container(height: 64,
      decoration: BoxDecoration(color: AppColors.background,
        border: const Border(top: BorderSide(color: AppColors.outlineVariant)),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
        boxShadow: [BoxShadow(color: Colors.black.withAlpha(8), blurRadius: 16, offset: const Offset(0, -2))]),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
        _mobItem(Icons.edit, '写作', false, widget.onNavigateToWriting),
        _mobItem(Icons.folder, '文件', false, widget.onNavigateToFiles),
        _mobItem(Icons.inventory_2, '素材', false, widget.onNavigateToMaterials),
        _mobItem(Icons.insights, '统计', true, null),
        _mobItem(Icons.settings, '设置', false, widget.onNavigateToSettings),
      ]));
  }

  Widget _mobItem(IconData icon, String label, bool active, VoidCallback? onTap) => InkWell(onTap: onTap,
    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      Icon(icon, size: 22, color: active ? AppColors.primary : AppColors.onSurfaceVariant),
      const SizedBox(height: 4),
      Text(label, style: TextStyle(fontSize: 10, fontWeight: active ? FontWeight.w600 : FontWeight.w400,
          color: active ? AppColors.primary : AppColors.onSurfaceVariant)),
    ]));
}

class _BookRow {
  final String id;
  final String name;
  final int words;

  const _BookRow({required this.id, required this.name, required this.words});
}

class _HeatCell {
  final DateTime day;
  final int value;
  final bool future;
  const _HeatCell({required this.day, required this.value, required this.future});
}

// ── 趋势图绘制（数据由真实统计归一化后传入）──
class _TrendChartPainter extends CustomPainter {
  final List<double> data;
  final String maxLabel;
  final List<String> labels;
  final List<int> labelIndexes;

  _TrendChartPainter({
    required this.data,
    required this.maxLabel,
    required this.labels,
    required this.labelIndexes,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    const padL = 40.0, padR = 16.0, padT = 22.0, padB = 22.0;
    final ch = h - padT - padB;
    final n = data.length;
    if (n == 0) return;

    double xFor(int i) => n <= 1
        ? padL + (w - padL - padR) / 2
        : padL + (w - padL - padR) * i / (n - 1);
    double yFor(double v) => padT + ch * (1 - v.clamp(0.0, 1.0));

    // 只保留三条很淡的参考线（顶部 / 中间 / 底部），画面更干净
    for (final f in const [1.0, 0.5, 0.0]) {
      final y = padT + ch * (1 - f);
      canvas.drawLine(
        Offset(padL, y),
        Offset(w - padR, y),
        Paint()
          ..color = AppColors.outlineVariant.withAlpha(f == 0.0 ? 50 : 22)
          ..strokeWidth = f == 0.0 ? 0.8 : 0.6,
      );
    }

    // 纵轴：只标 0 和峰值，小而淡
    void drawYLabel(String text, double y) {
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: 10,
            color: AppColors.onSurfaceVariant.withAlpha(170),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
          canvas,
          Offset((padL - 8 - tp.width).clamp(0.0, double.infinity),
              (y - tp.height / 2).clamp(0.0, h - tp.height)));
    }

    drawYLabel('0', padT + ch);
    if (maxLabel != '0') drawYLabel(maxLabel, padT);

    final areaShader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        AppColors.secondary.withAlpha(32),
        AppColors.secondary.withAlpha(0),
      ],
    ).createShader(Rect.fromLTWH(0, padT, w, ch));

    final linePaint = Paint()
      ..color = AppColors.secondary
      ..strokeWidth = 2.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    void dot(Offset p, {bool peak = false}) {
      final r = peak ? 4.4 : 3.2;
      canvas.drawCircle(p, r, Paint()..color = Colors.white);
      canvas.drawCircle(
        p,
        r,
        Paint()
          ..color = AppColors.secondary
          ..style = PaintingStyle.stroke
          ..strokeWidth = peak ? 2.0 : 1.6,
      );
      if (peak) {
        canvas.drawCircle(p, 1.6, Paint()..color = AppColors.secondary);
      }
    }

    Offset? peakPoint;
    if (n == 1) {
      // 只有一个数据点时也用折线风格（水平线 + 圆点），不画柱子
      final y = yFor(data[0]);
      final area = Path()
        ..moveTo(padL, padT + ch)
        ..lineTo(padL, y)
        ..lineTo(w - padR, y)
        ..lineTo(w - padR, padT + ch)
        ..close();
      canvas.drawPath(area, Paint()..shader = areaShader);
      canvas.drawLine(Offset(padL, y), Offset(w - padR, y), linePaint);
      final center = Offset(xFor(0), y);
      dot(center, peak: data[0] > 0);
      if (data[0] > 0) peakPoint = center;
    } else {
      final points = [for (var i = 0; i < n; i++) Offset(xFor(i), yFor(data[i]))];

      // 面积
      final area = Path()..moveTo(points.first.dx, padT + ch);
      for (final p in points) {
        area.lineTo(p.dx, p.dy);
      }
      area
        ..lineTo(points.last.dx, padT + ch)
        ..close();
      canvas.drawPath(area, Paint()..shader = areaShader);

      // 折线：点少时平滑，点多时直接连线
      final line = Path()..moveTo(points.first.dx, points.first.dy);
      if (n <= 12) {
        final cw = points[1].dx - points[0].dx;
        for (var i = 0; i < points.length - 1; i++) {
          final cp1 = Offset(points[i].dx + cw / 3, points[i].dy);
          final cp2 = Offset(points[i + 1].dx - cw / 3, points[i + 1].dy);
          line.cubicTo(cp1.dx, cp1.dy, cp2.dx, cp2.dy, points[i + 1].dx, points[i + 1].dy);
        }
      } else {
        for (final p in points.skip(1)) {
          line.lineTo(p.dx, p.dy);
        }
      }
      canvas.drawPath(line, linePaint);

      // 峰值点
      var peakValue = 0.0;
      var peakIndex = 0;
      for (var i = 0; i < n; i++) {
        if (data[i] > peakValue) {
          peakValue = data[i];
          peakIndex = i;
        }
      }
      if (n <= 14) {
        for (var i = 0; i < n; i++) {
          dot(points[i], peak: i == peakIndex && peakValue > 0);
        }
      } else if (peakValue > 0) {
        dot(points[peakIndex], peak: true);
      }
      if (peakValue > 0) peakPoint = points[peakIndex];
    }

    // 峰值数值标签（放在峰值点上方）
    if (peakPoint != null && maxLabel != '0') {
      final tp = TextPainter(
        text: TextSpan(
          text: maxLabel,
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: AppColors.primary,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final lx = (peakPoint.dx - tp.width / 2).clamp(0.0, w - tp.width);
      final ly = (peakPoint.dy - tp.height - 8).clamp(2.0, h - tp.height);
      tp.paint(canvas, Offset(lx, ly));
    }

    // 横轴标签（自动抽稀）
    for (final idx in labelIndexes) {
      if (idx < 0 || idx >= labels.length) continue;
      final tp = TextPainter(
        text: TextSpan(
          text: labels[idx],
          style: TextStyle(
            fontSize: 10,
            color: AppColors.onSurfaceVariant.withAlpha(170),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final x = xFor(idx) - tp.width / 2;
      tp.paint(canvas, Offset(x.clamp(0.0, w - tp.width), h - padB + 8));
    }
  }

  @override
  bool shouldRepaint(covariant _TrendChartPainter oldDelegate) =>
      oldDelegate.data != data ||
      oldDelegate.maxLabel != maxLabel ||
      oldDelegate.labels != labels ||
      oldDelegate.labelIndexes != labelIndexes;
}
