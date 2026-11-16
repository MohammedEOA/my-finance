import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../state/reports.dart';
import '../util/format.dart';
import 'space_switcher.dart';
import 'widgets.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  bool _details = false;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final list = s.txnsInMonth(_month);
    final income = s.sumOf(list, TxnKind.income);
    final expense = s.sumOf(list, TxnKind.expense);
    final repaid = s.debtRepayments(list).fold(0, (a, t) => a + t.amount);
    final byCat = s.byCategory(list, TxnKind.expense);
    final byPerson = s.repaymentsByPerson(list);
    final outTotal = expense + repaid;
    // Slices: expense categories, then debt repayments by person.
    final slices = <({String name, String icon, int color, int value})>[
      for (final e in byCat) (name: e.key.name, icon: e.key.icon, color: e.key.color, value: e.value),
      for (var i = 0; i < byPerson.length; i++)
        (
          name: 'سداد: ${byPerson[i].key}',
          icon: 'bank',
          color: _debtColors[i % _debtColors.length],
          value: byPerson[i].value,
        ),
    ];
    final days = _month.year == DateTime.now().year && _month.month == DateTime.now().month
        ? DateTime.now().day
        : DateTime(_month.year, _month.month + 1, 0).day;
    final biggest = s.biggestExpenses(list);

    return Scaffold(
      appBar: AppBar(title: const Text('التقارير'), actions: const [SpaceSwitcher()]),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
        children: [
          MonthBar(month: _month, onChanged: (m) => setState(() => _month = m)),
          Row(
            children: [
              Expanded(
                child: _Box(label: 'الدخل', value: income, kind: TxnKind.income),
              ),
              Expanded(
                child: _Box(label: 'المصروف', value: expense, kind: TxnKind.expense),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: _Box(label: 'سداد الديون', value: repaid, kind: TxnKind.expense),
              ),
              Expanded(
                child: _Box(label: 'الصافي بعد السداد', value: income - expense - repaid),
              ),
            ],
          ),
          if (income > 0 || expense > 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (income > 0)
                    Chip(
                      avatar: const Icon(Icons.savings_outlined, size: 18),
                      label: Text('ادّخرت ${((income - expense - repaid) * 100 / income).round()}٪ من دخلك'),
                    ),
                  if (expense > 0)
                    Chip(
                      avatar: const Icon(Icons.today_outlined, size: 18),
                      label: Text('متوسط الصرف اليومي ${formatMoney(expense ~/ days)}'),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          _Insights(month: _month),
          Text('المصروفات وسداد الديون', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          if (slices.isEmpty)
            const EmptyHint(icon: Icons.pie_chart_outline, text: 'لا توجد مصروفات في هذا الشهر')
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
                        AmountText(outTotal),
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
                          value: e.value / outTotal,
                          color: Color(e.color),
                          backgroundColor: Color(e.color).withValues(alpha: 0.1),
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            AmountText(e.value),
                            Text('${(e.value * 100 / outTotal).toStringAsFixed(0)}٪', style: theme.textTheme.bodySmall),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
          if (biggest.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('أكبر المصروفات هذا الشهر', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Card(child: Column(children: [for (final t in biggest) TxnTile(t)])),
          ],
          const SizedBox(height: 24),
          Text('الدخل والمصروف وسداد الديون لآخر 6 أشهر', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          _SixMonths(end: _month),
          const SizedBox(height: 24),
          const _DebtTrend(),
          const SizedBox(height: 24),
          const _OutlookTrend(),
        ],
      ),
    );
  }

  static const _debtColors = [0xFF795548, 0xFF8D6E63, 0xFFA1887F, 0xFF6D4C41, 0xFFBCAAA4];
}

class _Box extends StatelessWidget {
  final String label;
  final int value;
  final TxnKind? kind;
  const _Box({required this.label, required this.value, this.kind});

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          FittedBox(child: AmountText(value, kind: kind)),
        ],
      ),
    ),
  );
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
          s.debtRepayments(s.txnsInMonth(m)).fold(0, (a, t) => a + t.amount) / 100,
        ),
    ];
    final maxY = data.fold<double>(0, (mx, d) => [mx, d.$1, d.$2, d.$3].reduce((a, b) => a > b ? a : b));
    if (maxY == 0) {
      return const EmptyHint(icon: Icons.bar_chart, text: 'لا توجد بيانات كافية بعد');
    }
    final short = DateFormat('MMM', 'ar');
    return Column(
      children: [
        SizedBox(
          height: 220,
          child: BarChart(
            BarChartData(
              maxY: maxY * 1.15,
              gridData: const FlGridData(show: false),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                leftTitles: const AxisTitles(),
                rightTitles: const AxisTitles(),
                topTitles: const AxisTitles(),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    getTitlesWidget: (v, _) =>
                        Text(short.format(months[v.toInt()]), style: Theme.of(context).textTheme.bodySmall),
                  ),
                ),
              ),
              barTouchData: BarTouchData(
                touchTooltipData: BarTouchTooltipData(
                  getTooltipItem: (g, i, rod, j) =>
                      BarTooltipItem(formatMoney((rod.toY * 100).round()), const TextStyle(color: Colors.white)),
                ),
              ),
              barGroups: [
                for (var i = 0; i < data.length; i++)
                  BarChartGroupData(
                    x: i,
                    barsSpace: 3,
                    barRods: [
                      BarChartRodData(toY: data[i].$1, color: incomeColor, width: 8),
                      BarChartRodData(toY: data[i].$2, color: expenseColor, width: 8),
                      BarChartRodData(toY: data[i].$3, color: _repayColor, width: 8),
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
                Icon(Icons.square, color: expenseColor, size: 14),
                Text(' المصروف'),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.square, color: _repayColor, size: 14),
                Text(' سداد الديون'),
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
  const _Trend({required this.dates, required this.period, required this.series});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (dates.length < 2) {
      return const EmptyHint(icon: Icons.show_chart, text: 'لا توجد بيانات كافية بعد');
    }
    final all = [for (final s in series) ...s.values];
    var minY = all.reduce((a, b) => a < b ? a : b) / 100;
    var maxY = all.reduce((a, b) => a > b ? a : b) / 100;
    final pad = ((maxY - minY).abs() * 0.1).clamp(1, double.infinity);
    minY -= pad;
    maxY += pad;
    final label = period == TrendPeriod.month ? DateFormat('d', 'ar') : DateFormat('MMM yy', 'ar');
    final step = (dates.length / 6).ceil().clamp(1, 1000);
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
                getDrawingHorizontalLine: (_) => FlLine(color: theme.colorScheme.outlineVariant, strokeWidth: 0.5),
              ),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                leftTitles: const AxisTitles(),
                rightTitles: const AxisTitles(),
                topTitles: const AxisTitles(),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    interval: 1,
                    getTitlesWidget: (v, _) {
                      final i = v.toInt();
                      if (v != i || i < 0 || i >= dates.length || (i % step != 0 && i != dates.length - 1)) {
                        return const SizedBox();
                      }
                      return Text(label.format(dates[i]), style: theme.textTheme.bodySmall);
                    },
                  ),
                ),
              ),
              lineTouchData: LineTouchData(
                touchTooltipData: LineTouchTooltipData(
                  getTooltipItems: (spots) => [
                    for (final sp in spots)
                      LineTooltipItem(
                        '${sp.barIndex == 0 ? '${formatShortDate(dates[sp.x.toInt()])}\n' : ''}'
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
  const _DebtTrend();

  @override
  State<_DebtTrend> createState() => _DebtTrendState();
}

class _DebtTrendState extends State<_DebtTrend> {
  TrendPeriod _p = TrendPeriod.year;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final dates = s.trendDates(_p);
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
        _Trend(
          dates: dates,
          period: _p,
          series: [
            (name: 'عليّ', color: expenseColor, values: [for (final v in values) v.$1]),
            if (values.any((v) => v.$2 > 0))
              (name: 'لي عند الناس', color: incomeColor, values: [for (final v in values) v.$2]),
          ],
        ),
      ],
    );
  }
}

/// «يتبقى معك بعد سدادها» over time.
class _OutlookTrend extends StatefulWidget {
  const _OutlookTrend();

  @override
  State<_OutlookTrend> createState() => _OutlookTrendState();
}

class _OutlookTrendState extends State<_OutlookTrend> {
  TrendPeriod _p = TrendPeriod.year;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final dates = s.trendDates(_p);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('يتبقى معك بعد سدادها', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        _PeriodSwitch(value: _p, onChanged: (v) => setState(() => _p = v)),
        const SizedBox(height: 8),
        FutureBuilder<Map<String, int>>(
          key: ValueKey((s.allTxns, _p)),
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
