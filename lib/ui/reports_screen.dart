import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';

import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../state/freelance.dart';
import '../state/reports.dart';
import '../util/format.dart';
import 'space_switcher.dart';
import 'more_screen.dart';
import 'widgets.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final list = s.txnsInMonth(_month);
    final income = s.sumOf(list, TxnKind.income);
    final expense = s.sumOf(list, TxnKind.expense);
    final repaid = s.debtRepaid(list);
    final received = s.debtReceived(list);
    final lent = s.debtLent(list);
    final byCat = s.byCategory(list, TxnKind.expense);
    // Slices: expense categories, then all debt repayments as one.
    final slices = <_Slice>[
      for (final e in byCat) (name: e.key.name, icon: e.key.icon, color: e.key.color, value: e.value),
      if (repaid > 0) (name: 'سداد الديون', icon: 'bank', color: _debtColors.first, value: repaid),
      if (lent > 0) (name: 'ديون أعطيتها', icon: 'bank', color: _debtColors[2], value: lent),
    ];
    final days = _month.year == DateTime.now().year && _month.month == DateTime.now().month
        ? DateTime.now().day
        : DateTime(_month.year, _month.month + 1, 0).day;

    return Scaffold(
      appBar: AppBar(
        title: const Text('التقارير'),
        actions: [
          IconButton(
            tooltip: tr('تصدير PDF أو Excel'),
            icon: const Icon(Icons.ios_share),
            onPressed: () => showReportExport(context),
          ),
          const SpaceSwitcher(),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
        children: [
          MonthBar(
            month: _month,
            onChanged: (m) => setState(() => _month = m),
            archive: {for (final t in s.txns) DateTime(t.date.year, t.date.month)},
          ),
          _MonthSummary(
            income: income,
            expense: expense,
            repaid: repaid,
            received: received,
            lent: lent,
            handed: s.freelanceVisible ? s.freelanceHanded(list) : 0,
            days: days,
          ),
          const SizedBox(height: 8),
          _Insights(month: _month),
          _Breakdown(title: 'المصروفات وسداد الديون', empty: 'لا توجد مصروفات في هذا الشهر', slices: slices),
          const SizedBox(height: 16),
          _Breakdown(
            title: 'الدخل حسب التصنيف',
            empty: 'لا يوجد دخل في هذا الشهر',
            slices: [
              for (final e in s.byCategory(list, TxnKind.income))
                (name: e.key.name, icon: e.key.icon, color: e.key.color, value: e.value),
              if (received > 0) (name: 'الديون الداخلة', icon: 'bank', color: _debtInColor.toARGB32(), value: received),
            ],
          ),
          const SizedBox(height: 24),
          Text('الدخل والمصروف والديون لآخر 6 أشهر', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          _SixMonths(end: _month),
          if (s.freelanceVisible) ...[const SizedBox(height: 24), _FreelanceIncome(month: _month)],
          const SizedBox(height: 24),
          _DebtTrend(month: _month),
          const SizedBox(height: 24),
          _OutlookTrend(month: _month),
        ],
      ),
    );
  }

  static const _debtColors = [0xFF795548, 0xFF8D6E63, 0xFFA1887F, 0xFF6D4C41, 0xFFBCAAA4];
}

typedef _Slice = ({String name, String icon, int color, int value});

/// A ring of shares (expenses or income) with its total, and the list under it on a tap.
class _Breakdown extends StatefulWidget {
  final String title;
  final String empty;
  final List<_Slice> slices;
  const _Breakdown({required this.title, required this.empty, required this.slices});

  @override
  State<_Breakdown> createState() => _BreakdownState();
}

class _BreakdownState extends State<_Breakdown> {
  bool _details = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Largest first, debt repayments included.
    final slices = [...widget.slices]..sort((a, b) => b.value.compareTo(a.value));
    final total = slices.fold(0, (a, e) => a + e.value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.title, style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        if (slices.isEmpty)
          EmptyHint(icon: Icons.pie_chart_outline, text: widget.empty)
        else ...[
          GestureDetector(
            onTap: () => setState(() => _details = !_details),
            child: SizedBox(
              height: 200,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  PieChart(
                    PieChartData(
                      centerSpaceRadius: 50,
                      sectionsSpace: 2,
                      pieTouchData: PieTouchData(
                        touchCallback: (e, r) {
                          if (e is FlTapUpEvent) setState(() => _details = !_details);
                        },
                      ),
                      sections: [
                        for (final e in slices)
                          PieChartSectionData(
                            value: e.value.toDouble(),
                            color: Color(e.color),
                            radius: 40,
                            showTitle: false,
                          ),
                      ],
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('المجموع', style: theme.textTheme.bodySmall),
                      AmountText(total),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Center(
            child: TextButton.icon(
              onPressed: () => setState(() => _details = !_details),
              icon: Icon(_details ? Icons.expand_less : Icons.expand_more),
              label: Text(_details ? 'إخفاء التفاصيل' : 'عرض التفاصيل (${slices.length})'),
            ),
          ),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 200),
            crossFadeState: _details ? CrossFadeState.showSecond : CrossFadeState.showFirst,
            firstChild: const SizedBox(width: double.infinity),
            secondChild: Card(
              child: Column(
                children: [
                  for (final e in slices)
                    ListTile(
                      leading: CategoryAvatar(icon: e.icon, color: e.color),
                      title: Text(e.name),
                      subtitle: LinearProgressIndicator(
                        value: e.value / total,
                        color: Color(e.color),
                        backgroundColor: Color(e.color).withValues(alpha: 0.1),
                      ),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          AmountText(e.value),
                          Text('${(e.value * 100 / total).toStringAsFixed(0)}٪', style: theme.textTheme.bodySmall),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// My income from the freelance work (its category): each day of this month,
/// or each month of the year or of the whole period.
class _FreelanceIncome extends StatefulWidget {
  /// The month open in the reports: its days, or the year ending with it.
  final DateTime month;
  const _FreelanceIncome({required this.month});

  @override
  State<_FreelanceIncome> createState() => _FreelanceIncomeState();
}

class _FreelanceIncomeState extends State<_FreelanceIncome> {
  TrendPeriod _p = TrendPeriod.month;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final all = s.freelanceIncome;
    // The whole time starts at the first freelance income, not the first record in the app.
    final today = DateTime.now();
    final since = all.map((t) => t.date).fold(today, (a, d) => d.isBefore(a) ? d : a);
    final dates = s.trendDates(_p, month: widget.month, since: since);
    int sum(Iterable<Txn> l) => l.fold(0, (a, t) => a + t.amount);
    // The whole time: what came since the point before.
    bool upTo(Txn t, DateTime d) => t.date.isBefore(DateTime(d.year, d.month, d.day + 1));
    final values = [
      for (final (i, d) in dates.indexed)
        switch (_p) {
          TrendPeriod.month => sum(all.where((t) => DateUtils.isSameDay(t.date, d))),
          TrendPeriod.year => sum(all.where((t) => t.month.year == d.year && t.month.month == d.month)),
          TrendPeriod.all => sum(all.where((t) => upTo(t, d) && (i == 0 || !upTo(t, dates[i - 1])))),
        },
    ];
    final total = values.fold(0, (a, b) => a + b);
    final withData = _p == TrendPeriod.all
        ? {for (final t in all) (t.month.year, t.month.month)}.length
        : values.where((v) => v > 0).length;
    final avg = total ~/ (withData == 0 ? 1 : withData);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('دخل العمل الحر', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        _PeriodSwitch(value: _p, onChanged: (v) => setState(() => _p = v)),
        const SizedBox(height: 8),
        if (total == 0)
          const EmptyHint(icon: Icons.show_chart, text: 'لا يوجد دخل من العمل الحر في هذه الفترة')
        else ...[
          Text(
            _p == TrendPeriod.month
                ? '${formatMonth(widget.month)} ${formatMoney(total)} · المتوسط ${formatMoney(avg)} في يوم العمل'
                : 'المجموع ${formatMoney(total)} · المتوسط ${formatMoney(avg)} شهرياً',
            style: TextStyle(color: incomeColor),
          ),
          const SizedBox(height: 8),
          _Trend(
            dates: dates,
            period: _p,
            sums: true,
            series: [(name: 'دخل العمل الحر', color: incomeColor, values: values)],
          ),
        ],
      ],
    );
  }
}

class _SixMonths extends StatelessWidget {
  final DateTime end;
  const _SixMonths({required this.end});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final months = [for (var i = 5; i >= 0; i--) DateTime(end.year, end.month - i)];
    final data = [
      for (final m in months)
        (
          s.sumOf(s.txnsInMonth(m), TxnKind.income) / 100,
          s.sumOf(s.txnsInMonth(m), TxnKind.expense) / 100,
          (s.debtRepaid(s.txnsInMonth(m)) + s.debtLent(s.txnsInMonth(m))) / 100,
          s.debtReceived(s.txnsInMonth(m)) / 100,
        ),
    ];
    final maxY = data.fold<double>(0, (mx, d) => [mx, d.$1, d.$2, d.$3, d.$4].reduce((a, b) => a > b ? a : b));
    if (maxY == 0) {
      return const EmptyHint(icon: Icons.bar_chart, text: 'لا توجد بيانات كافية بعد');
    }
    final short = DateFormat('MMM', uiLocale);
    final step = niceStep(maxY, 4);
    return Column(
      children: [
        SizedBox(
          height: 220,
          child: BarChart(
            BarChartData(
              maxY: (maxY / step).ceil() * step,
              gridData: FlGridData(
                drawVerticalLine: false,
                horizontalInterval: step,
                getDrawingHorizontalLine: (_) =>
                    FlLine(color: Theme.of(context).colorScheme.outlineVariant, strokeWidth: 0.5),
              ),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                leftTitles: _amountAxis(context, step),
                rightTitles: const AxisTitles(),
                topTitles: const AxisTitles(),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 26,
                    getTitlesWidget: (v, meta) => SideTitleWidget(
                      meta: meta,
                      child: Text(
                        short.format(months[v.toInt()]),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 10),
                      ),
                    ),
                  ),
                ),
              ),
              barTouchData: BarTouchData(
                touchTooltipData: BarTouchTooltipData(
                  fitInsideHorizontally: true,
                  fitInsideVertically: true,
                  getTooltipItem: (g, i, rod, j) =>
                      BarTooltipItem(formatMoney((rod.toY * 100).round()), const TextStyle(color: Colors.white)),
                ),
              ),
              barGroups: [
                for (var i = 0; i < data.length; i++)
                  BarChartGroupData(
                    x: i,
                    barsSpace: 2,
                    barRods: [
                      BarChartRodData(toY: data[i].$1, color: incomeColor, width: 7),
                      BarChartRodData(toY: data[i].$4, color: _debtInColor, width: 7),
                      BarChartRodData(toY: data[i].$2, color: expenseColor, width: 7),
                      BarChartRodData(toY: data[i].$3, color: _repayColor, width: 7),
                    ],
                  ),
              ],
            ),
          ),
        ),
        const Wrap(
          alignment: WrapAlignment.center,
          spacing: 12,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.square, color: incomeColor, size: 14),
                Text(' الدخل'),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.square, color: _debtInColor, size: 14),
                Text(' ديون داخلة'),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.square, color: expenseColor, size: 14),
                Text(' المصروف'),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.square, color: _repayColor, size: 14),
                Text(' ديون خارجة'),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

class _Insights extends StatelessWidget {
  final DateTime month;
  const _Insights({required this.month});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final items = s.monthInsights(month);
    if (items.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Card(
        color: theme.colorScheme.tertiaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.lightbulb_outline),
                  const SizedBox(width: 8),
                  Text('ملاحظات مقارنة بالشهر السابق', style: theme.textTheme.titleSmall),
                ],
              ),
              const SizedBox(height: 8),
              for (final i in items)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text(_describe(i.category.name, i.now, i.before)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static String _describe(String name, int now, int before) {
    if (before == 0) return '• $name: مصروف جديد هذا الشهر (${formatMoney(now)})';
    if (now == 0) return '• $name: لم تصرف عليه هذا الشهر (كان ${formatMoney(before)})';
    final pct = ((now - before).abs() * 100 / before).round();
    return now > before
        ? '• $name: زاد $pct٪ (${formatMoney(now)} مقابل ${formatMoney(before)})'
        : '• $name: نقص $pct٪ (${formatMoney(now)} مقابل ${formatMoney(before)})';
  }
}

const _repayColor = Color(0xFF8D6E63);

/// Debt money that came in, beside the income.
const _debtInColor = Color(0xFF26A69A);

/// Period switch shared by the trend charts.
class _PeriodSwitch extends StatelessWidget {
  final TrendPeriod value;
  final ValueChanged<TrendPeriod> onChanged;
  const _PeriodSwitch({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => SegmentedButton<TrendPeriod>(
    showSelectedIcon: false,
    segments: const [
      ButtonSegment(value: TrendPeriod.month, label: Text('الشهر')),
      ButtonSegment(value: TrendPeriod.year, label: Text('السنة')),
      ButtonSegment(value: TrendPeriod.all, label: Text('المدة كاملة')),
    ],
    selected: {value},
    onSelectionChanged: (v) => onChanged(v.first),
  );
}

/// A line chart of amounts over [dates], one line per series.
class _Trend extends StatelessWidget {
  final List<DateTime> dates;
  final TrendPeriod period;
  final List<({String name, Color color, List<int> values})> series;

  /// Each value is a sum since the point before (not an amount at its date).
  final bool sums;
  const _Trend({required this.dates, required this.period, required this.series, this.sums = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (dates.length < 2) {
      return const EmptyHint(icon: Icons.show_chart, text: 'لا توجد بيانات كافية بعد');
    }
    final all = [for (final s in series) ...s.values];
    var minY = all.reduce((a, b) => a < b ? a : b) / 100;
    var maxY = all.reduce((a, b) => a > b ? a : b) / 100;
    // From the lowest value to the highest (not from zero); a flat line gets a little room.
    final flat = maxY.abs() * 0.2 < 100 ? 100.0 : maxY.abs() * 0.2;
    final yStep = niceStep(maxY - minY == 0 ? flat : maxY - minY, 4);
    minY = (minY / yStep).floor() * yStep;
    maxY = (maxY / yStep).ceil() * yStep;
    if (minY == maxY) {
      if (minY >= yStep || minY < 0) minY -= yStep;
      maxY += yStep;
    }
    final label = switch (period) {
      TrendPeriod.month => DateFormat('d', uiLocale),
      TrendPeriod.year => DateFormat('MMM', uiLocale),
      // Days apart: the day shows while the whole time is under a year.
      TrendPeriod.all => DateFormat(dates.last.difference(dates.first).inDays < 365 ? 'd/M' : 'M/yy', uiLocale),
    };
    // At most 4 labels, counted back from the latest so the last one always shows.
    final step = ((dates.length - 1) / 3).ceil().clamp(1, 1000);
    String at(int i) {
      final to = formatShortDate(dates[i]);
      if (!sums || period != TrendPeriod.all || i == 0) return to;
      final from = DateTime(dates[i - 1].year, dates[i - 1].month, dates[i - 1].day + 1);
      return from == dates[i] ? to : '${formatShortDate(from)} – $to';
    }

    return Column(
      children: [
        SizedBox(
          height: 220,
          child: LineChart(
            LineChartData(
              minY: minY,
              maxY: maxY,
              gridData: FlGridData(
                drawVerticalLine: false,
                horizontalInterval: yStep,
                getDrawingHorizontalLine: (_) => FlLine(color: theme.colorScheme.outlineVariant, strokeWidth: 0.5),
              ),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                leftTitles: _amountAxis(context, yStep),
                rightTitles: const AxisTitles(),
                topTitles: const AxisTitles(),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    interval: 1,
                    reservedSize: 26,
                    getTitlesWidget: (v, meta) {
                      final i = v.toInt();
                      if (v != i || i < 0 || i >= dates.length || (dates.length - 1 - i) % step != 0) {
                        return const SizedBox();
                      }
                      return SideTitleWidget(
                        meta: meta,
                        fitInside: SideTitleFitInsideData.fromTitleMeta(meta),
                        child: Text(label.format(dates[i]), style: theme.textTheme.bodySmall?.copyWith(fontSize: 10)),
                      );
                    },
                  ),
                ),
              ),
              lineTouchData: LineTouchData(
                touchTooltipData: LineTouchTooltipData(
                  fitInsideHorizontally: true,
                  fitInsideVertically: true,
                  getTooltipItems: (spots) => [
                    for (final sp in spots)
                      LineTooltipItem(
                        '${sp.barIndex == 0 ? '${at(sp.x.toInt())}\n' : ''}'
                        '${series[sp.barIndex].name}: ${formatMoney((sp.y * 100).round())}',
                        const TextStyle(color: Colors.white),
                      ),
                  ],
                ),
              ),
              lineBarsData: [
                for (final s in series)
                  LineChartBarData(
                    spots: [for (var i = 0; i < dates.length; i++) FlSpot(i.toDouble(), s.values[i] / 100)],
                    color: s.color,
                    barWidth: 2.5,
                    isCurved: true,
                    preventCurveOverShooting: true,
                    dotData: FlDotData(show: dates.length <= 12),
                    belowBarData: BarAreaData(show: series.length == 1, color: s.color.withValues(alpha: 0.12)),
                  ),
              ],
            ),
          ),
        ),
        if (series.length > 1)
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            children: [
              for (final s in series)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.square, color: s.color, size: 14),
                    Text(' ${s.name}'),
                  ],
                ),
            ],
          ),
      ],
    );
  }
}

/// Total of debts over time: what I owe and what is owed to me.
class _DebtTrend extends StatefulWidget {
  /// The month open in the reports: its days, or the year ending with it.
  final DateTime month;
  const _DebtTrend({required this.month});

  @override
  State<_DebtTrend> createState() => _DebtTrendState();
}

class _DebtTrendState extends State<_DebtTrend> {
  TrendPeriod _p = TrendPeriod.month;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final dates = s.trendDates(_p, month: widget.month);
    final values = [for (final d in dates) s.debtsAt(d)];
    final change = values.isEmpty ? 0 : values.last.$1 - values.first.$1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('إجمالي الديون', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        _PeriodSwitch(value: _p, onChanged: (v) => setState(() => _p = v)),
        const SizedBox(height: 8),
        if (values.length >= 2)
          Text(
            change < 0
                ? 'انخفض ما عليك ${formatMoney(-change)} في هذه الفترة'
                : change > 0
                ? 'زاد ما عليك ${formatMoney(change)} في هذه الفترة'
                : 'لم يتغيّر ما عليك في هذه الفترة',
            style: TextStyle(color: change <= 0 ? incomeColor : expenseColor),
          ),
        const SizedBox(height: 8),
        // Each on its own chart, its scale from its own lowest to highest.
        Text('ما عليّ', style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        _Trend(
          dates: dates,
          period: _p,
          series: [
            (name: 'عليّ', color: expenseColor, values: [for (final v in values) v.$1]),
          ],
        ),
        if (values.any((v) => v.$2 > 0)) ...[
          const SizedBox(height: 16),
          Text('لي عند الناس', style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          _Trend(
            dates: dates,
            period: _p,
            series: [
              (name: 'لي عند الناس', color: incomeColor, values: [for (final v in values) v.$2]),
            ],
          ),
        ],
      ],
    );
  }
}

/// «يتبقى معك بعد سدادها» over time.
class _OutlookTrend extends StatefulWidget {
  /// The month open in the reports: its days, or the year ending with it.
  final DateTime month;
  const _OutlookTrend({required this.month});

  @override
  State<_OutlookTrend> createState() => _OutlookTrendState();
}

class _OutlookTrendState extends State<_OutlookTrend> {
  TrendPeriod _p = TrendPeriod.month;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final dates = s.trendDates(_p, month: widget.month);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('يتبقى معك بعد سدادها', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        _PeriodSwitch(value: _p, onChanged: (v) => setState(() => _p = v)),
        const SizedBox(height: 8),
        FutureBuilder<Map<String, int>>(
          key: ValueKey((s.allTxns, _p, widget.month)),
          future: s.outlookHistory(),
          builder: (context, snap) {
            if (!snap.hasData) return const SizedBox(height: 220);
            final values = s.outlookSeries(dates, snap.data!);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Trend(
                  dates: dates,
                  period: _p,
                  series: [(name: 'يتبقى معك', color: theme.colorScheme.primary, values: values)],
                ),
                Text(
                  'يُحفظ يومياً من الآن. قبل ذلك يُعرض رصيدك في نهاية كل فترة، وهو ما بقي بعد مدفوعاتها.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// Amounts on the side of a chart, shortened (5k, 1.2M).
AxisTitles _amountAxis(BuildContext context, double step) => AxisTitles(
  sideTitles: SideTitles(
    showTitles: true,
    reservedSize: 40,
    interval: step,
    getTitlesWidget: (v, meta) => SideTitleWidget(
      meta: meta,
      child: Text(formatCompact(v), style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 10)),
    ),
  ),
);

/// The month in plain words: what came in, what went out, and the difference.
class _MonthSummary extends StatelessWidget {
  final int income, expense, repaid, days;

  /// Debt money that came in, and what I lent out.
  final int received, lent;

  /// The weekly party's own money handed to them: shown, not part of the difference.
  final int handed;
  const _MonthSummary({
    required this.income,
    required this.expense,
    required this.repaid,
    required this.received,
    required this.lent,
    required this.handed,
    required this.days,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final net = income + received - expense - repaid - lent;
    Widget row(String label, int v, {TxnKind? kind, bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label, style: bold ? theme.textTheme.titleMedium : null)),
          AmountText(v, kind: kind, style: bold ? theme.textTheme.titleMedium : null),
        ],
      ),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            row('الدخل', income, kind: TxnKind.income),
            if (received > 0) row('الديون الداخلة', received, kind: TxnKind.income),
            row('المصروف', expense, kind: TxnKind.expense),
            row('سداد الديون', repaid, kind: TxnKind.expense),
            if (lent > 0) row('ديون أعطيتها', lent, kind: TxnKind.expense),
            const Divider(),
            Row(
              children: [
                Expanded(child: Text('الفرق هذا الشهر', style: theme.textTheme.titleMedium)),
                AmountText(
                  net,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: net > 0 ? incomeColor : (net < 0 ? expenseColor : null),
                  ),
                ),
              ],
            ),
            Text(
              net >= 0 ? 'هذا ما زاد في حساباتك خلال الشهر.' : 'هذا ما نقص من حساباتك خلال الشهر.',
              style: theme.textTheme.bodySmall,
            ),
            if (handed > 0) ...[
              const SizedBox(height: 8),
              row('سُلّم للعمل الحر', handed),
              Text('مالهم الذي عندك: لا يُحسب من دخلك ولا يُخصم من الفرق.', style: theme.textTheme.bodySmall),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                // Borrowed money is not a saving.
                if (income > 0)
                  Text(
                    'ادّخرت ${((income - expense - repaid) * 100 / income).round()}٪ من دخلك',
                    style: theme.textTheme.bodySmall,
                  ),
                if (expense > 0)
                  Text('متوسط الصرف اليومي ${formatMoney(expense ~/ days)}', style: theme.textTheme.bodySmall),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'يختلف عن «يتبقى معك» في الرئيسية: ذاك رصيدك الآن بعد خصم ما بقي عليك دفعه حتى نهاية الشهر، '
              'وهذا ما دخل وخرج خلال الشهر نفسه.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
            ),
          ],
        ),
      ),
    );
  }
}
