import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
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

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final list = s.txnsInMonth(_month);
    final income = s.sumOf(list, TxnKind.income);
    final expense = s.sumOf(list, TxnKind.expense);
    final byCat = s.byCategory(list, TxnKind.expense);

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
              Expanded(
                child: _Box(label: 'الصافي', value: income - expense),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _Insights(month: _month),
          Text('المصروفات حسب التصنيف', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          if (byCat.isEmpty)
            const EmptyHint(icon: Icons.pie_chart_outline, text: 'لا توجد مصروفات في هذا الشهر')
          else ...[
            SizedBox(
              height: 200,
              child: PieChart(
                PieChartData(
                  centerSpaceRadius: 50,
                  sectionsSpace: 2,
                  sections: [
                    for (final e in byCat)
                      PieChartSectionData(
                        value: e.value.toDouble(),
                        color: Color(e.key.color),
                        radius: 40,
                        showTitle: false,
                      ),
                  ],
                ),
              ),
            ),
            Card(
              child: Column(
                children: [
                  for (final e in byCat)
                    ListTile(
                      leading: CategoryAvatar(icon: e.key.icon, color: e.key.color),
                      title: Text(e.key.name),
                      subtitle: LinearProgressIndicator(
                        value: e.value / expense,
                        color: Color(e.key.color),
                        backgroundColor: Color(e.key.color).withValues(alpha: 0.1),
                      ),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          AmountText(e.value),
                          Text('${(e.value * 100 / expense).toStringAsFixed(0)}٪', style: theme.textTheme.bodySmall),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 24),
          Text('الدخل والمصروف لآخر 6 أشهر', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          _SixMonths(end: _month),
        ],
      ),
    );
  }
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
        (s.sumOf(s.txnsInMonth(m), TxnKind.income) / 100, s.sumOf(s.txnsInMonth(m), TxnKind.expense) / 100),
    ];
    final maxY = data.fold<double>(0, (mx, d) => [mx, d.$1, d.$2].reduce((a, b) => a > b ? a : b));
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
                    barsSpace: 4,
                    barRods: [
                      BarChartRodData(toY: data[i].$1, color: incomeColor, width: 10),
                      BarChartRodData(toY: data[i].$2, color: expenseColor, width: 10),
                    ],
                  ),
              ],
            ),
          ),
        ),
        const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.square, color: incomeColor, size: 14),
            Text(' الدخل   '),
            Icon(Icons.square, color: expenseColor, size: 14),
            Text(' المصروف'),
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
