import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../../i18n/widgets.dart';

import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import '../../state/freelance.dart';
import '../../util/format.dart';
import '../finance.dart';
import '../models.dart';
import '../store.dart';
import '../text.dart' show clockText;
import 'measure_screen.dart';
import 'report_charts.dart';
import 'trip_screen.dart' show editSessionTimes, minutesText;
import 'widgets.dart';

enum _Period { week, month, custom, all }

/// The trips over a week or a month: money, sessions, kilometres, time kept,
/// and whether everything matches the freelance records.
class TripReportScreen extends StatefulWidget {
  const TripReportScreen({super.key});

  @override
  State<TripReportScreen> createState() => _TripReportScreenState();
}

class _TripReportScreenState extends State<TripReportScreen> {
  _Period _p = _Period.week;
  DateTimeRange? _custom;

  /// Weeks or months back from this one (0 = now).
  int _back = 0;

  bool get _steps => _p == _Period.week || _p == _Period.month;

  void _go(int by) {
    if (!_steps) return;
    final b = _back + by;
    if (b > 0) return;
    setState(() => _back = b);
  }

  Future<void> _pick() async {
    final now = DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2025),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: _custom,
      helpText: 'من تاريخ إلى تاريخ',
      saveText: 'تم',
    );
    if (r != null) {
      setState(() {
        _p = _Period.custom;
        _custom = r;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<AppState>().toPersonalSpace();
      context.read<MishwarStore>().measureMissing();
    });
  }

  (DateTime, DateTime) _range(DateTime now) => switch (_p) {
    _Period.week => (
      TripMoney.weekOfMoment(now).add(Duration(days: 7 * _back, hours: 4)),
      _back == 0
          ? now.add(const Duration(days: 1))
          : TripMoney.weekOfMoment(now).add(Duration(days: 7 * (_back + 1), hours: 4)),
    ),
    // A work day ends at 4 am, as in the freelance records: a trip after
    // midnight on the 1st belongs to the month before in both.
    _Period.month => (
      DateTime(freelanceWorkDay(now).year, freelanceWorkDay(now).month + _back, 1, 4),
      DateTime(freelanceWorkDay(now).year, freelanceWorkDay(now).month + _back + 1, 1, 4),
    ),
    _Period.custom => (
      DateTime(_custom!.start.year, _custom!.start.month, _custom!.start.day, 4),
      DateTime(_custom!.end.year, _custom!.end.month, _custom!.end.day + 1, 4),
    ),
    _Period.all => (DateTime(2000), now.add(const Duration(days: 1))),
  };

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    final app = context.watch<AppState>();
    final now = DateTime.now();
    final (from, to) = _range(now);
    final list = [
      for (final t in s.finished)
        if (!(t.doneAt ?? t.createdAt).isBefore(from) && (t.doneAt ?? t.createdAt).isBefore(to)) t,
    ];
    final ended = list.where((t) => t.actualMinutes != null).toList();
    int diff(Trip t) => t.actualMinutes! - t.plannedMinutes;
    final onTime = ended.where((t) => diff(t).abs() <= sessionGrace).length;
    final longer = ended.where((t) => diff(t) > sessionGrace).length;
    final shorter = ended.where((t) => diff(t) < -sessionGrace).length;
    final unmeasuredTrips = list.where(MishwarStore.lacksDistance).toList();
    final unmeasured = unmeasuredTrips.length;
    final bad = app.tripMismatches(list);
    double km(double Function(Trip) f) => list.fold(0, (a, t) => a + f(t));
    String kmText(double v) => '${v.toStringAsFixed(1)} كم';
    int sum(int Function(Trip) f) => list.fold(0, (a, t) => a + f(t));
    final mine = sum((t) => t.fees + t.rates.bonus);
    final income = app.freelanceIncomeIn(from, to);
    final theme = Theme.of(context);
    // A week shows all its seven days, even the ones still to come.
    final buckets = tripBuckets(
      list,
      from,
      _p == _Period.week ? from.add(const Duration(days: 7)) : to,
      byWeek: _p == _Period.month,
    );
    final labels = [for (final b in buckets) b.label];
    List<double> per(int Function(Trip) f) => [for (final b in buckets) b.trips.fold<double>(0, (a, t) => a + f(t))];
    List<double> pct(Timing Function(List<Trip>) f) => [
      for (final b in buckets) (f(b.trips).onTimePct ?? -1).toDouble(),
    ];
    const green = Color(0xFF2E7D32), gold = Color(0xFF9A5F06), blue = Color(0xFF1565C0), grey = Color(0xFF78909C);
    final specTiming = [
      for (final x in s.specialists)
        if (sessionTiming(list, sid: x.id) case final st when st.count > 0) (x.name, st),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('تقرير المشاوير')),
      // Swipe sideways to the week or month before or after (right = next, as in Arabic).
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragEnd: (e) {
          final v = e.primaryVelocity ?? 0;
          if (v.abs() >= 300) _go(v > 0 ? 1 : -1);
        },
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: SegmentedButton<_Period>(
                showSelectedIcon: false,
                segments: [
                  const ButtonSegment(value: _Period.week, label: Text('الأسبوع')),
                  const ButtonSegment(value: _Period.month, label: Text('الشهر')),
                  ButtonSegment(
                    value: _Period.custom,
                    icon: const Icon(Icons.date_range, size: 18),
                    label: const Text('مخصص'),
                  ),
                  const ButtonSegment(value: _Period.all, label: Text('الكل')),
                ],
                selected: {_p},
                onSelectionChanged: (v) {
                  if (v.first == _Period.custom) {
                    _pick();
                  } else {
                    setState(() {
                      _p = v.first;
                      _back = 0;
                    });
                  }
                },
              ),
            ),
            if (_steps)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: _p == _Period.week ? 'الأسبوع السابق' : 'الشهر السابق',
                    icon: const Icon(Icons.chevron_right),
                    onPressed: () => _go(-1),
                  ),
                  Text(
                    _p == _Period.month
                        ? formatMonth(from)
                        : (_back == 0
                              ? 'هذا الأسبوع'
                              : 'أسبوع ${formatShortDate(from)} – ${formatShortDate(to.subtract(const Duration(days: 1)))}'),
                    style: theme.textTheme.titleSmall,
                  ),
                  IconButton(
                    tooltip: _p == _Period.week ? 'الأسبوع التالي' : 'الشهر التالي',
                    icon: const Icon(Icons.chevron_left),
                    onPressed: _back == 0 ? null : () => _go(1),
                  ),
                ],
              ),
            if (_p == _Period.custom && _custom != null)
              Center(
                child: TextButton.icon(
                  onPressed: _pick,
                  icon: const Icon(Icons.edit_calendar, size: 18),
                  label: Text('من ${formatShortDate(_custom!.start)} إلى ${formatShortDate(_custom!.end)}'),
                ),
              ),
            Section(
              title: 'مطابقة العمل الحر',
              trailing: Pill(
                bad.isEmpty ? 'مطابق' : '${bad.length} غير مطابق',
                bad.isEmpty ? const Color(0xFF0B7A5F) : theme.colorScheme.error,
              ),
              children: [
                if (bad.isEmpty)
                  Text(
                    list.isEmpty
                        ? 'لا مشاوير في هذه الفترة.'
                        : 'كل المشاوير (${list.length}) مسجّلة في العمل الحر بنفس مبالغها.',
                  )
                else
                  for (final (t, why) in bad)
                    Text('مشوار ${t.no}: $why', style: TextStyle(color: theme.colorScheme.error)),
                _row('جلسات المشاوير (للعمل الحر)', formatMoney(sum((t) => t.remaining))),
                _row('مستحق للعمل الحر الآن', formatMoney(app.freelanceOwed)),
              ],
            ),
            Section(
              title: 'المال والجلسات',
              children: [
                GroupedBars(
                  labels: labels,
                  series: [
                    (name: 'الكاش', color: grey, values: per((t) => t.collected)),
                    (name: 'للعمل الحر', color: gold, values: per((t) => t.remaining)),
                    (name: 'دخلي', color: green, values: per((t) => t.fees + t.rates.bonus)),
                  ],
                ),
                HideableData(
                  id: 'money',
                  children: [
                    _row('عدد المشاوير', '${list.length}'),
                    _row('عدد الجلسات', '${list.fold(0, (a, t) => a + t.dests.length)}'),
                    _row('الكاش المستلم', formatMoney(sum((t) => t.collected))),
                    _row('دخلك من المشاوير (مندوب + الإضافي)', formatMoney(mine), bold: true),
                    if (income.trips != mine) _row('فرق المسجّل في العمل الحر', formatMoney(income.trips - mine)),
                    if (income.others != 0) _row('دخل عمل حر مسجّل بلا مشوار', formatMoney(income.others)),
                    _row(
                      'مجموع دخل العمل الحر (كما في التقارير)',
                      formatMoney(income.trips + income.others),
                      bold: true,
                    ),
                    _row('للمختصين', formatMoney(sum((t) => t.allSpecs))),
                  ],
                ),
              ],
            ),
            Section(
              title: 'الكيلومترات',
              children: [
                ShareRing(
                  slices: [
                    ('للوصول للمختصين', km((t) => t.kmSpecs), blue),
                    ('من المختصين للعملاء', km((t) => t.kmCustomers), green),
                    ('إرجاع المختصين', km((t) => t.kmReturn), gold),
                  ],
                  format: kmText,
                ),
                HideableData(
                  id: 'km',
                  children: [
                    _row('للوصول للمختصين', kmText(km((t) => t.kmSpecs))),
                    _row('من المختصين للعملاء', kmText(km((t) => t.kmCustomers))),
                    _row('إرجاع المختصين', kmText(km((t) => t.kmReturn))),
                    const Divider(height: 1),
                    _row('المجموع', kmText(km((t) => t.km)), bold: true),
                    if (unmeasured > 0)
                      InkWell(
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => MissingDistanceScreen(tripIds: [for (final t in unmeasuredTrips) t.id]),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '$unmeasured مشوار بلا مسافة أو بمسافة جزئية (لا مواقع كافية أو لم يتصل بالإنترنت). اضغط لمراجعتها.',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.primary,
                                    decoration: TextDecoration.underline,
                                  ),
                                ),
                              ),
                              Icon(Icons.chevron_left, size: 18, color: theme.colorScheme.primary),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            Section(
              title: 'التزامي بالمواعيد',
              children: [
                if (arriveTiming(list).count > 0)
                  GroupedBars(
                    labels: labels,
                    series: [(name: 'الالتزام', color: blue, values: pct(arriveTiming))],
                    top: (v) => '${v.round()}%',
                    maxY: 115,
                    colorOf: timingColor,
                  ),
                HideableData(
                  id: 'arrive',
                  children: [
                    TimingView(arriveTiming(list), arrivals: true, empty: 'لا مشاوير لها موعد محدد في هذه الفترة.'),
                  ],
                ),
              ],
            ),
            Section(
              title: 'التزام المختصين بمدة الجلسة',
              children: [
                if (specTiming.isNotEmpty)
                  GroupedBars(
                    labels: [for (final x in specTiming) x.$1.split(' ').first],
                    series: [
                      (
                        name: 'الالتزام',
                        color: green,
                        values: [for (final x in specTiming) x.$2.onTimePct!.toDouble()],
                      ),
                    ],
                    top: (v) => '${v.round()}%',
                    maxY: 115,
                    colorOf: timingColor,
                  ),
                HideableData(
                  id: 'specs',
                  children: [
                    TimingView(sessionTiming(list), empty: 'لم تُنهَ أي جلسة بزر «انتهت الجلسة» في هذه الفترة.'),
                    for (final (name, st) in specTiming)
                      _row(
                        name,
                        '${st.onTimePct}% · تأخر ${st.late.length} من ${st.count}',
                        color: st.late.isEmpty ? null : theme.colorScheme.error,
                      ),
                  ],
                ),
              ],
            ),
            Section(
              title: 'وقت الجلسات',
              children: [
                if (ended.isEmpty)
                  const Text('لم تُنهَ أي جلسة بزر «انتهت الجلسة» في هذه الفترة.')
                else ...[
                  ShareRing(
                    slices: [
                      ('في وقتها', onTime.toDouble(), green),
                      ('أطول من المحدد', longer.toDouble(), theme.colorScheme.error),
                      ('أقصر من المحدد', shorter.toDouble(), gold),
                    ],
                    format: (v) => '${v.round()}',
                  ),
                  HideableData(
                    id: 'lengths',
                    children: [
                      _row('في وقتها (±$sessionGrace دقائق)', '$onTime'),
                      _row('أطول من المحدد', '$longer'),
                      _row('أقصر من المحدد', '$shorter'),
                      const Divider(height: 1),
                      for (final t in ended)
                        InkWell(
                          onTap: () => editSessionTimes(context, t),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: _row(
                              'مشوار ${t.no} · المحددة ${minutesText(t.plannedMinutes)}',
                              '${minutesText(t.actualMinutes!)} (${diff(t) > 0 ? '+' : ''}${diff(t)} د)',
                              color: diff(t).abs() <= sessionGrace
                                  ? null
                                  : (diff(t) > 0 ? theme.colorScheme.error : const Color(0xFF9A5F06)),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// A keeping-to-time share's colour: 80% and up green, 60% to 80% orange, below red.
  static Color timingColor(double v) =>
      v >= 80 ? const Color(0xFF2E7D32) : (v >= 60 ? const Color(0xFFE08A00) : const Color(0xFFC62828));

  Widget _row(String a, String b, {bool bold = false, Color? color}) {
    final st = TextStyle(fontWeight: bold ? FontWeight.w700 : null, color: color);
    return Row(
      children: [
        Expanded(child: Text(a, style: st)),
        Text(b, style: st),
      ],
    );
  }
}

/// The reason [t] was late (my arrival when [arrive], else the session's
/// length): one of the accepted reasons from the settings, «ليس بسببه» with
/// none, or no reason (counted).
Future<void> chooseExcuse(BuildContext context, Trip t, {required bool arrive, TripSpec? spec}) async {
  final s = context.read<MishwarStore>();
  final list = s.excusesFor(arrive: arrive);
  const counted = '\u0000';
  final now = arrive
      ? (t.excuseArrive ? t.excuseArriveText : null)
      : spec != null
      ? (t.excusedFor(spec) ? t.excuseTextFor(spec) : null)
      : (t.excuseSession ? t.excuseSessionText : null);
  final picked = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              arrive
                  ? 'عذر تأخرك في الوصول · مشوار ${t.no}'
                  : spec != null
                  ? 'عذر ${spec.name} في زيادة مدة الجلسة · مشوار ${t.no}'
                  : 'عذر زيادة مدة الجلسة · مشوار ${t.no}',
              style: Theme.of(c).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              spec != null && t.overFor(spec) != null
                  ? 'المحددة لها ${minutesText(t.plannedFor(spec.sid))} · زادت ${minutesText(t.overFor(spec)!)}. العذر المقبول لا يُحسب تأخيراً.'
                  : 'العذر المقبول لا يُحسب تأخيراً.',
              style: Theme.of(c).textTheme.bodySmall,
            ),
            if (list.isEmpty)
              Text(
                'لا أعذار مكتوبة بعد: أضفها من «إعدادات العمل الحر» ← «أعذار التأخير».',
                style: Theme.of(c).textTheme.bodySmall,
              ),
            for (final e in list)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(now == e.text ? Icons.radio_button_checked : Icons.radio_button_off),
                title: Text(e.text),
                onTap: () => Navigator.pop(c, e.text),
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(now == '' ? Icons.radio_button_checked : Icons.radio_button_off),
              title: const Text('ليس بسببه (بلا ذكر عذر)'),
              onTap: () => Navigator.pop(c, ''),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(now == null ? Icons.radio_button_checked : Icons.radio_button_off),
              title: const Text('لا يوجد عذر (يُحسب تأخيراً)'),
              onTap: () => Navigator.pop(c, counted),
            ),
          ],
        ),
      ),
    ),
  );
  if (picked == null) return;
  s.setExcuse(t, arrive: arrive, reason: picked == counted ? null : picked, spec: spec);
}

/// The reason shown for an excused delay.
String excuseLabel(Trip t, {required bool arrive, TripSpec? spec}) {
  final x = arrive ? t.excuseArriveText : (spec != null ? t.excuseTextFor(spec) : t.excuseSessionText);
  return x.isEmpty ? 'ليس بسببه' : x;
}

/// Keeping to time: the share on time, how often late, by how much, and when.
class TimingView extends StatelessWidget {
  final Timing timing;

  /// What is measured, for the words: true = my arrivals, false = sessions.
  final bool arrivals;
  final String empty;

  /// With the excuse buttons (not on a specialist's page).
  final bool excusable;
  const TimingView(this.timing, {super.key, this.arrivals = false, required this.empty, this.excusable = true});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = timing;
    if (t.count == 0) return Text(empty, style: theme.textTheme.bodySmall);
    Widget row(String a, String b, {Color? color, bool bold = false}) {
      final st = TextStyle(fontWeight: bold ? FontWeight.w700 : null, color: color);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Expanded(child: Text(a, style: st)),
            Text(b, style: st),
          ],
        ),
      );
    }

    final pct = t.onTimePct!;
    final good = pct >= 80, ok = pct >= 60;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row(
          'الالتزام بالوقت',
          '$pct% (${t.count - t.late.length} من ${t.count})',
          bold: true,
          color: good ? const Color(0xFF2E7D32) : (ok ? const Color(0xFF9A5F06) : theme.colorScheme.error),
        ),
        row(arrivals ? 'مرات تأخّري' : 'مرات التأخير', '${t.late.length}'),
        if (t.late.isNotEmpty) ...[row('متوسط التأخير', minutesText(t.avgLate))],
        Text(
          arrivals
              ? 'يُحسب من ضغطة «وصلت» مقابل موعد العميل، ولا يُعد تأخيراً ما كان خلال $arriveGrace دقائق؛ كل دقيقة بعدها تخصم $latePenalty% من نسبة ذلك المشوار، والنسبة متوسط كل المشاوير. اضغط مشواراً لتصحيح وقته.'
              : 'يُحسب من «وصلت» إلى «انتهت الجلسة» مقابل المدة المحددة (+$decorMinutes دقائق للديكور)، ولا تُعد أول $sessionGrace دقائق زائدة تأخيراً؛ كل دقيقة بعدها تخصم $latePenalty% من نسبة تلك الجلسة، والنسبة متوسط كل الجلسات. اضغط جلسة لتصحيح وقتها.',
          style: theme.textTheme.bodySmall,
        ),
        if (t.late.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(arrivals ? 'أوقات التأخر' : 'الجلسات المتأخرة', style: theme.textTheme.titleSmall),
          for (final (trip, m, who) in t.late.take(12))
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () => editSessionTimes(context, trip),
                    child: row(
                      [
                        'مشوار ${trip.no}',
                        formatShortDate(trip.doneAt ?? trip.createdAt),
                        ?who?.name,
                        if (arrivals && trip.dueAt != null)
                          'الموعد ${clockText(trip.dueAt!)} · وصلت ${clockText(trip.doneAt!)}'
                        else
                          'المحددة ${minutesText(who != null ? trip.plannedFor(who.sid) : trip.plannedMinutes)}',
                      ].join(' · '),
                      '+${minutesText(m)}',
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
                if (excusable)
                  IconButton(
                    tooltip: tr('عذر مقبول: لا يُحسب'),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.do_not_disturb_on_outlined, size: 18),
                    onPressed: () => chooseExcuse(context, trip, arrive: arrivals, spec: who),
                  ),
              ],
            ),
        ],
        if (t.excused.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('مستثناة بعذر', style: theme.textTheme.titleSmall),
          for (final (trip, who) in t.excused.take(12))
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: excusable ? () => chooseExcuse(context, trip, arrive: arrivals, spec: who) : null,
                    child: Text(
                      [
                        'مشوار ${trip.no}',
                        formatShortDate(trip.doneAt ?? trip.createdAt),
                        ?who?.name,
                        excuseLabel(trip, arrive: arrivals, spec: who),
                      ].join(' · '),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ),
                if (excusable)
                  TextButton(
                    onPressed: () => context.read<MishwarStore>().setExcuse(trip, arrive: arrivals, spec: who),
                    child: const Text('احسبه'),
                  ),
              ],
            ),
        ],
      ],
    );
  }
}
