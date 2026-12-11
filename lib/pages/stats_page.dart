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
/// - 每日新增字数与写作时长：`<文档>/UniversalWriter/统计.json`（[StatsStore]），
///   边写边记，历史量算不出来只能记。
/// 不再有任何写死的曲线。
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

  static const _metricUnits = ['字', '小时'];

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
        _books = [for (final b in scanned) _BookRow(name: b.title, words: b.wordCount)]
          ..sort((a, b) => b.words.compareTo(a.words));
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  // ── 真实数据 ──

  int get _totalWords => StatsStore.totalWords;
  int get _totalMinutes => StatsStore.totalMinutes;
  int get _streak => StatsStore.streakDays;

  bool get _hasHistory => _totalWords > 0 || _totalMinutes > 0;

  /// 当前时间尺度下的 7 个桶的起始日。
  List<DateTime> get _buckets {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    switch (_timeIndex) {
      case 0:
        return [for (var i = 6; i >= 0; i--) today.subtract(Duration(days: i))];
      case 1:
        final monday = today.subtract(Duration(days: today.weekday - 1));
        return [for (var i = 6; i >= 0; i--) monday.subtract(Duration(days: 7 * i))];
      case 2:
        return [for (var i = 6; i >= 0; i--) DateTime(now.year, now.month - i, 1)];
      default:
        return [for (var i = 6; i >= 0; i--) DateTime(now.year - i, 1, 1)];
    }
  }

  DateTime _bucketEnd(DateTime start, int index) {
    final buckets = _buckets;
    if (index + 1 < buckets.length) return buckets[index + 1];
    // 最后一个桶到今天为止
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day).add(const Duration(days: 1));
  }

  int _sumWords(DateTime start, DateTime end) {
    var total = 0;
    var day = start;
    while (day.isBefore(end)) {
      total += StatsStore.wordsOn(day);
      day = day.add(const Duration(days: 1));
    }
    return total;
  }

  int _sumMinutes(DateTime start, DateTime end) {
    var total = 0;
    var day = start;
    while (day.isBefore(end)) {
      total += StatsStore.minutesOn(day);
      day = day.add(const Duration(days: 1));
    }
    return total;
  }

  /// 当前尺度 × 当前指标下的 7 个真实取值。
  List<double> get _bucketValues {
    final buckets = _buckets;
    return [
      for (var i = 0; i < buckets.length; i++)
        (_metricIndex == 0
                ? _sumWords(buckets[i], _bucketEnd(buckets[i], i))
                : _sumMinutes(buckets[i], _bucketEnd(buckets[i], i)) *
                    1.0)
            .toDouble(),
    ];
  }

  /// 折线/柱状图要的是 0~1 的归一化值。
  List<double> _normalized(List<double> raw) {
    final maxValue = raw.fold<double>(0, (m, v) => v > m ? v : m);
    if (maxValue <= 0) return List<double>.filled(raw.length, 0);
    return raw.map((v) => (v / maxValue).clamp(0.0, 1.0)).toList();
  }

  List<double> get _trendData => _normalized(_bucketValues);

  List<double> get _heatData {
    final days = StatsStore.recentWords(140).map((e) => e.value.toDouble()).toList();
    return _normalized(days);
  }

  List<String> get _bucketLabels => [
        for (var i = 0; i < _buckets.length; i++) _labelFor(_buckets[i]),
      ];

  String _labelFor(DateTime d) {
    switch (_timeIndex) {
      case 0:
      case 1:
        return '${d.month}/${d.day}';
      case 2:
        return '${d.month}月';
      default:
        return '${d.year}';
    }
  }

  String get _dateRange {
    final buckets = _buckets;
    final first = buckets.first;
    final last = buckets.last;
    switch (_timeIndex) {
      case 0:
        return '${first.year}年${first.month}月${first.day}日 - ${last.month}月${last.day}日';
      case 1:
        return '${first.month}月${first.day}日 - ${last.month}月${last.day}日';
      case 2:
        return '${first.year}年${first.month}月 - ${last.year}年${last.month}月';
      default:
        return '${first.year}年 - ${last.year}年';
    }
  }

  String get _statUnit => _metricUnits[_metricIndex];

  String _formatCount(int n) {
    if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(2)}M';
    if (n >= 10000) return '${(n / 10000).toStringAsFixed(1)}k';
    return '$n';
  }

  String _formatHours(int minutes) {
    if (minutes < 60) return '$minutes';
    return (minutes / 60).toStringAsFixed(1);
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= 768;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Row(children: [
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
                  const SizedBox(height: 32),
                  _buildStatCards(),
                  const SizedBox(height: 32),
                  _buildControls(),
                  const SizedBox(height: 32),
                  LayoutBuilder(builder: (ctx, constraints) {
                    final wide = constraints.maxWidth > 800;
                    if (wide) {
                      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Expanded(flex: 2, child: _buildLeftColumn()),
                        const SizedBox(width: 32),
                        Expanded(flex: 1, child: _buildRightColumn()),
                      ]);
                    } else {
                      return Column(children: [_buildLeftColumn(), const SizedBox(height: 32), _buildRightColumn()]);
                    }
                  }),
                ]),
              ),
            ),
          ),
        ),
        if (!isDesktop) _buildMobileNav(),
      ]),
    );
  }

  Widget _buildHeader() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('统计', style: TextStyle(fontFamily: 'Manrope', fontSize: 40,
          fontWeight: FontWeight.w700, height: 48 / 40, letterSpacing: -0.8, color: AppColors.onBackground)),
      const SizedBox(height: 4),
      Text(
        _loading
            ? '正在统计…'
            : _hasHistory
                ? '回顾你的创作历程与产出效率'
                : '还没有写作记录：去写几段字，这里就会有数据',
        style: TextStyle(fontFamily: 'Manrope', fontSize: 15,
            color: AppColors.onSurfaceVariant.withAlpha(180)),
      ),
    ]);
  }

  // ── Stat cards ──

  Widget _buildStatCards() {
    final cards = [
      (
        _metricIndex == 0 ? '总字数' : '累计时长',
        _metricIndex == 0 ? _formatCount(_totalWords) : _formatHours(_totalMinutes),
        _statUnit,
        _metricIndex == 0 ? Icons.text_fields : Icons.timer,
      ),
      ('总作品数', '${_books.length}', '部', Icons.menu_book),
      ('连续创作天数', '$_streak', '天', Icons.whatshot),
      (
        _metricIndex == 0 ? '累计时长' : '总字数',
        _metricIndex == 0 ? _formatHours(_totalMinutes) : _formatCount(_totalWords),
        _metricIndex == 0 ? '小时' : '字',
        _metricIndex == 0 ? Icons.timer : Icons.text_fields,
      ),
    ];
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 4, crossAxisSpacing: 16, mainAxisSpacing: 16, childAspectRatio: 1.3),
      itemCount: 4,
      itemBuilder: (_, i) {
        final (label, value, unit, icon) = cards[i];
        return Container(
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
                  Text(value, style: const TextStyle(fontFamily: 'Manrope', fontSize: 30,
                      fontWeight: FontWeight.w700, color: AppColors.primary)),
                  const SizedBox(width: 4),
                  Padding(padding: const EdgeInsets.only(bottom: 3),
                      child: Text(unit, style: const TextStyle(fontSize: 15, color: AppColors.secondary))),
                ]),
              ]),
        );
      },
    );
  }

  // ── Controls ──

  Widget _buildControls() {
    return Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
            color: AppColors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: AppColors.outlineVariant)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text('全部作品', style: const TextStyle(fontSize: 15, color: AppColors.onSurface)),
          const SizedBox(width: 8),
          const Icon(Icons.expand_more, size: 18, color: AppColors.onSurfaceVariant),
        ]),
      ),
      _switcher(['日', '周', '月', '年'], _timeIndex, (i) => setState(() => _timeIndex = i)),
      const SizedBox(width: 8),
      _switcher(['字数', '时长'], _metricIndex, (i) => setState(() => _metricIndex = i)),
    ]);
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

  // ── Left: trend + heatmap ──

  Widget _buildLeftColumn() {
    return Column(children: [
      _buildTrendChart(),
      const SizedBox(height: 32),
      _buildHeatmap(),
    ]);
  }

  Widget _buildTrendChart() {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: AppColors.outlineVariant)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          const Text('写作趋势',
              style: TextStyle(fontFamily: 'Manrope', fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.primary)),
          Text(_dateRange, style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
        ]),
        const SizedBox(height: 24),
        SizedBox(
          height: 200,
          child: CustomPaint(
            painter: _TrendChartPainter(data: _trendData),
            size: const Size(double.infinity, 200),
          ),
        ),
        const SizedBox(height: 12),
        Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: _bucketLabels
                .map((d) => Text(d, style: const TextStyle(fontSize: 11, color: AppColors.onSurfaceVariant)))
                .toList()),
      ]),
    );
  }

  Widget _buildHeatmap() {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: AppColors.outlineVariant)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          const Text('创作热力图',
              style: TextStyle(fontFamily: 'Manrope', fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.primary)),
          Row(children: [
            const Text('少', style: TextStyle(fontSize: 10, color: AppColors.onSurfaceVariant)),
            const SizedBox(width: 4),
            Row(children: [
              Container(width: 10, height: 10, decoration: BoxDecoration(borderRadius: BorderRadius.circular(1), color: AppColors.surfaceContainer)),
              const SizedBox(width: 2),
              Container(width: 10, height: 10, decoration: BoxDecoration(borderRadius: BorderRadius.circular(1), color: AppColors.secondary.withAlpha(80))),
              const SizedBox(width: 2),
              Container(width: 10, height: 10, decoration: BoxDecoration(borderRadius: BorderRadius.circular(1), color: AppColors.secondary.withAlpha(160))),
              const SizedBox(width: 2),
              Container(width: 10, height: 10, decoration: BoxDecoration(borderRadius: BorderRadius.circular(1), color: AppColors.secondary)),
            ]),
            const SizedBox(width: 4),
            const Text('多', style: TextStyle(fontSize: 10, color: AppColors.onSurfaceVariant)),
          ]),
        ]),
        const SizedBox(height: 16),
        Wrap(spacing: 3, runSpacing: 3,
          children: _heatData.map((v) => Container(
            width: 14, height: 14,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(2),
              color: v > 0.7
                  ? AppColors.secondary
                  : v > 0.4
                      ? AppColors.secondary.withAlpha(80)
                      : AppColors.surfaceContainer,
            ),
          )).toList()),
      ]),
    );
  }

  // ── Right: activity + rankings ──

  Widget _buildRightColumn() {
    return Column(children: [
      _buildActivityChart(),
      const SizedBox(height: 32),
      _buildRankings(),
    ]);
  }

  /// 近期活跃度：最近 7 天的真实字数。
  Widget _buildActivityChart() {
    final days = StatsStore.recentWords(7);
    final maxValue = days.fold<int>(0, (m, e) => e.value > m ? e.value : m);
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: AppColors.outlineVariant)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('近期活跃度',
            style: TextStyle(fontFamily: 'Manrope', fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.primary)),
        const SizedBox(height: 24),
        SizedBox(
          height: 150,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: List.generate(7, (i) {
              final value = days[i].value;
              final ratio = maxValue == 0 ? 0.0 : value / maxValue;
              final h = 120 * ratio;
              return Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                Container(
                  width: 28,
                  height: max(h, 4),
                  decoration: BoxDecoration(
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.normal)),
                    color: AppColors.secondary.withAlpha(80 + (ratio * 150).round()),
                  ),
                ),
                const SizedBox(height: 8),
                Text('${days[i].key.month}/${days[i].key.day}',
                    style: const TextStyle(fontSize: 10, color: AppColors.onSurfaceVariant)),
              ]);
            }),
          ),
        ),
      ]),
    );
  }

  /// 作品排行榜：按真实字数排。
  Widget _buildRankings() {
    final top = _books.take(4).toList();
    final maxWords = top.isEmpty ? 1 : max(top.first.words, 1);
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: AppColors.outlineVariant)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('作品排行榜',
            style: TextStyle(fontFamily: 'Manrope', fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.primary)),
        const SizedBox(height: 24),
        if (top.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text('还没有作品', style: TextStyle(fontSize: 13, color: AppColors.outline)),
          ),
        ...top.asMap().entries.map((e) {
          final idx = e.key;
          final row = e.value;
          final pct = maxWords == 0 ? 0.0 : row.words / maxWords;
          return Padding(
            padding: const EdgeInsets.only(bottom: 16),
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
      ]),
    );
  }

  // ── Mobile nav ──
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
  final String name;
  final int words;

  const _BookRow({required this.name, required this.words});
}

// ── 折线图绘制（数据由真实统计归一化后传入）──
class _TrendChartPainter extends CustomPainter {
  final List<double> data;
  _TrendChartPainter({required this.data});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    const padL = 40.0, padR = 8.0, padT = 8.0, padB = 20.0;
    final cw = (w - padL - padR) / 6;
    final ch = h - padT - padB;

    final points = List.generate(7, (i) {
      final x = padL + i * cw;
      final y = padT + ch * (1 - data[i]);
      return Offset(x, y);
    });

    // 面积填充
    final areaPath = Path();
    areaPath.moveTo(points.first.dx, padT + ch);
    for (final p in points) {
      areaPath.lineTo(p.dx, p.dy);
    }
    areaPath.lineTo(points.last.dx, padT + ch);
    areaPath.close();

    final gradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [AppColors.primaryContainer.withAlpha(40), AppColors.primaryContainer.withAlpha(0)],
    );
    canvas.drawPath(areaPath, Paint()..shader = gradient.createShader(Rect.fromLTWH(0, padT, w, ch)));

    // 网格线
    for (int i = 0; i <= 4; i++) {
      final y = padT + ch * i / 4;
      canvas.drawLine(Offset(padL, y), Offset(w - padR, y),
          Paint()..color = AppColors.outlineVariant.withAlpha(30)..strokeWidth = 0.5);
    }

    // 平滑折线
    final linePath = Path();
    linePath.moveTo(points.first.dx, points.first.dy);
    for (int i = 0; i < points.length - 1; i++) {
      final cp1 = Offset(points[i].dx + cw / 3, points[i].dy);
      final cp2 = Offset(points[i + 1].dx - cw / 3, points[i + 1].dy);
      linePath.cubicTo(cp1.dx, cp1.dy, cp2.dx, cp2.dy, points[i + 1].dx, points[i + 1].dy);
    }
    canvas.drawPath(
        linePath,
        Paint()
          ..color = AppColors.secondary
          ..strokeWidth = 2
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round);

    // 数据点
    for (final p in points) {
      canvas.drawCircle(p, 3, Paint()..color = Colors.white);
      canvas.drawCircle(p, 3, Paint()..color = AppColors.secondary..style = PaintingStyle.stroke..strokeWidth = 1.5);
    }
  }

  @override
  bool shouldRepaint(covariant _TrendChartPainter oldDelegate) => oldDelegate.data != data;
}