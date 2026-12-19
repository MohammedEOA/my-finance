import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../../i18n/widgets.dart';
import 'package:intl/intl.dart';

import '../../state/freelance.dart' show freelanceWorkDay;
import '../../util/format.dart';
import '../finance.dart';
import '../models.dart';

/// A part of the report's period (a day, a week or a month) with its trips.
typedef Bucket = ({String label, List<Trip> trips});

/// The period's trips split for a chart: by day for a week (or a short span),
/// by week for a month, by month for longer.
List<Bucket> tripBuckets(List<Trip> list, DateTime from, DateTime to, {bool byWeek = false}) {
  DateTime at(Trip t) => t.doneAt ?? t.createdAt;
  if (list.isEmpty) return const [];
  var start = freelanceWorkDay(
    from.isBefore(DateTime(2001)) ? list.map(at).reduce((a, b) => a.isBefore(b) ? a : b) : from,
  );
  final end = freelanceWorkDay(to.subtract(const Duration(minutes: 1)));
  final days = end.difference(start).inDays + 1;
  final out = <Bucket>[];
  if (byWeek) {
    var w = TripMoney.weekOfMoment(start.add(const Duration(hours: 5)));
    while (!w.isAfter(end)) {
      final ww = w;
      out.add((
        label: '${ww.day}/${ww.month}',
        trips: [
          for (final t in list)
            if (TripMoney.weekOfMoment(at(t)) == ww) t,
        ],
      ));
      w = DateTime(w.year, w.month, w.day + 7);
    }
  } else if (days <= 31) {
    for (var i = 0; i < days; i++) {
      final d = DateTime(start.year, start.month, start.day + i);
      out.add((
        label: days <= 7 ? DateFormat('E', uiLocale).format(d) : '${d.day}',
        trips: [
          for (final t in list)
            if (freelanceWorkDay(at(t)) == d) t,
        ],
      ));
    }
  } else {
    start = DateTime(start.year, start.month);
    for (var m = start; !m.isAfter(end); m = DateTime(m.year, m.month + 1)) {
      out.add((
        label: DateFormat('MMM', uiLocale).format(m),
        trips: [
          for (final t in list)
            if (freelanceWorkDay(at(t)).year == m.year && freelanceWorkDay(at(t)).month == m.month) t,
        ],
      ));
    }
    // The last 12 months at most: more do not fit a phone.
    if (out.length > 12) return out.sublist(out.length - 12);
  }
  return out;
}

/// One series of bars: its name, colour and a value per bucket (below zero: nothing to show there).
typedef BarSeries = ({String name, Color color, List<double> values});

/// Bars side by side for each label (the first label on the right, as Arabic reads), with a legend.
class GroupedBars extends StatelessWidget {
  final List<String> labels;
  final List<BarSeries> series;

  /// How a value is written above its bar (null: nothing written).
  final String Function(double)? top;
  final double? maxY;

  /// A bar's colour by its value (instead of its series' colour).
  final Color Function(double)? colorOf;
  const GroupedBars({super.key, required this.labels, required this.series, this.top, this.maxY, this.colorOf});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (labels.isEmpty) return const SizedBox();
    final n = labels.length;
    final width = (series.length == 1 ? 18.0 : 9.0) * (n > 12 ? 0.6 : 1);
    final hi = series.expand((s) => s.values).fold<double>(0, (a, v) => v > a ? v : a);
    final small = theme.textTheme.bodySmall?.copyWith(fontSize: 10);
    // Right to left: the first bucket at the right.
    int at(int x) => n - 1 - x;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // More bars than the screen holds: the chart scrolls sideways (from the right, the first ones).
        LayoutBuilder(
          builder: (context, box) {
            final need = n * (series.length * width + 26);
            final chart = SizedBox(
              height: 170,
              width: need > box.maxWidth ? need : box.maxWidth,
              child: BarChart(
                BarChartData(
                  maxY: maxY ?? (hi <= 0 ? 1 : hi * 1.15),
                  minY: 0,
                  gridData: const FlGridData(show: false),
                  borderData: FlBorderData(show: false),
                  barTouchData: BarTouchData(enabled: false),
                  titlesData: FlTitlesData(
                    leftTitles: const AxisTitles(),
                    rightTitles: const AxisTitles(),
                    topTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: top != null && series.length == 1 && n <= 12,
                        interval: 1,
                        reservedSize: 22,
                        getTitlesWidget: (v, meta) => SideTitleWidget(
                          meta: meta,
                          child: Text(
                            series.first.values[at(v.toInt())] < 0 ? '' : top!(series.first.values[at(v.toInt())]),
                            style: small,
                          ),
                        ),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        interval: 1,
                        reservedSize: 26,
                        getTitlesWidget: (v, meta) {
                          final i = at(v.toInt());
                          // Many days: every other one written.
                          if (n > 16 && i.isOdd) return const SizedBox();
                          return SideTitleWidget(
                            meta: meta,
                            child: Text(labels[i], style: small),
                          );
                        },
                      ),
                    ),
                  ),
                  barGroups: [
                    for (var x = 0; x < n; x++)
                      BarChartGroupData(
                        x: x,
                        barsSpace: 2,
                        barRods: [
                          for (final s in series)
                            BarChartRodData(
                              toY: s.values[at(x)] < 0 ? 0 : s.values[at(x)],
                              width: width,
                              color: colorOf?.call(s.values[at(x)]) ?? s.color,
                              borderRadius: BorderRadius.circular(2),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            );
            return need > box.maxWidth ? SingleChildScrollView(scrollDirection: Axis.horizontal, child: chart) : chart;
          },
        ),
        if (series.length > 1)
          Wrap(spacing: 12, alignment: WrapAlignment.center, children: [for (final s in series) _Key(s.name, s.color)]),
      ],
    );
  }
}

/// A ring of shares with a legend beside it.
class ShareRing extends StatelessWidget {
  final List<(String, double, Color)> slices;
  final String Function(double) format;
  const ShareRing({super.key, required this.slices, required this.format});

  @override
  Widget build(BuildContext context) {
    final shown = slices.where((x) => x.$2 > 0).toList();
    if (shown.isEmpty) return const SizedBox();
    final total = shown.fold<double>(0, (a, x) => a + x.$2);
    return Row(
      children: [
        SizedBox(
          width: 104,
          height: 104,
          child: PieChart(
            PieChartData(
              centerSpaceRadius: 24,
              sectionsSpace: 2,
              sections: [
                for (final x in shown) PieChartSectionData(value: x.$2, color: x.$3, radius: 24, showTitle: false),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final x in shown)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  // The name on its line whole, its amount under it.
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(padding: const EdgeInsets.only(top: 5), child: _Dot(x.$3)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(x.$1, maxLines: 1, softWrap: false, overflow: TextOverflow.fade),
                            Text(
                              '${format(x.$2)} (${(x.$2 * 100 / total).round()}%)',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Dot extends StatelessWidget {
  final Color color;
  const _Dot(this.color);
  @override
  Widget build(BuildContext context) => Container(
    width: 10,
    height: 10,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

class _Key extends StatelessWidget {
  final String name;
  final Color color;
  const _Key(this.name, this.color);
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _Dot(color),
      const SizedBox(width: 4),
      Text(name, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}

/// The numbers under a chart, hidden or shown with an arrow (remembered while the app is open).
class HideableData extends StatefulWidget {
  final String id;
  final List<Widget> children;
  const HideableData({super.key, required this.id, required this.children});

  @override
  State<HideableData> createState() => _HideableDataState();
}

class _HideableDataState extends State<HideableData> {
  static final _closed = <String>{};

  @override
  Widget build(BuildContext context) {
    final open = !_closed.contains(widget.id);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => setState(() => open ? _closed.add(widget.id) : _closed.remove(widget.id)),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Text('البيانات', style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
                Icon(open ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down, color: theme.colorScheme.primary),
              ],
            ),
          ),
        ),
        if (open) ...widget.children,
      ],
    );
  }
}

/// Riyals for a chart label: «1.2k», «350».
String chartMoney(double halalas) => formatCompact(halalas / 100);
