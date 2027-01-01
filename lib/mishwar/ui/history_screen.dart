import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../../i18n/widgets.dart';
import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import '../../ui/freelance_screen.dart' show forName, weekLabel;
import '../../state/freelance.dart';
import '../../ui/search_box.dart';
import '../../ui/month_archive.dart';
import '../../util/format.dart';
import '../finance.dart';
import '../models.dart';
import '../store.dart';
import '../text.dart';
import 'measure_screen.dart';
import 'report_screen.dart' show chooseExcuse, excuseLabel;
import 'trip_screen.dart' show GroupMessageBox, SessionCard, TripScreen, editSessionTimes, mayTouchTrip, minutesText;
import 'widgets.dart';

/// What a trip brought me (the delivery and the fixed bonus).
int tripMine(Trip t) => t.fees + t.rates.bonus;

/// «مشوار 3 — الحمراء».
String tripTitle(MishwarStore s, Trip t) =>
    'مشوار ${t.no}${t.dests.map(s.districtName).where((e) => e.isNotEmpty).toSet().map((e) => ' — $e').join()}';

/// One finished trip in a list: what it brought, and what of it is for the freelance party; a tap opens it.
class TripRow extends StatelessWidget {
  final Trip trip;

  /// Mark a trip with more than one specialist (when looking at one specialist's trips).
  final bool shared;
  const TripRow({super.key, required this.trip, this.shared = false});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    final t = trip;
    final theme = Theme.of(context);
    final at = t.doneAt ?? t.createdAt;
    return ListTile(
      onTap: () => openTrip(context, t),
      title: Text(tripTitle(s, t)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${formatShortDate(at)} ${clockText(at)} · ${t.specs.map((e) => e.name).join('، ')}'),
          Text(
            [
              if (t.anyCash) 'كاش ${formatMoney(t.collected)}',
              if (t.anyPrepaid) 'تحويل ${formatMoney(t.transferred)}',
              'حصتي ${formatMoney(tripMine(t))}',
            ].join(' · '),
          ),
          if (t.inSession || (shared && t.specs.length > 1))
            Wrap(
              spacing: 6,
              children: [
                if (t.inSession) const Pill('● الجلسة جارية', Color(0xFF2E7D32)),
                if (shared && t.specs.length > 1) Pill('مشتركة · ${t.specs.length} مختصين', const Color(0xFF9A5F06)),
              ],
            ),
        ],
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(formatMoney(t.remaining), style: const TextStyle(fontWeight: FontWeight.w700)),
          Text('للعمل الحر', style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

Future<void> openTrip(BuildContext context, Trip t) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => TripDetailScreen(tripId: t.id)));

/// One finished trip: its money, its times, its messages; correct its times, reopen or delete it.
class TripDetailScreen extends StatelessWidget {
  final String tripId;
  const TripDetailScreen({super.key, required this.tripId});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    final app = context.watch<AppState>();
    final t = s.trips.where((x) => x.id == tripId).firstOrNull;
    if (t == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('المشوار غير موجود')),
      );
    }
    final at = t.doneAt ?? t.createdAt;
    final red = Theme.of(context).colorScheme.error;
    Widget row(String a, String b, {bool bold = false, Color? color}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(a, style: TextStyle(color: color)),
          ),
          Text(
            b,
            style: TextStyle(fontWeight: bold || color != null ? FontWeight.w700 : null, color: color),
          ),
        ],
      ),
    );
    // Late past what is allowed: my arrival, or the session's length.
    final lateArrive = (t.arriveCounted ?? 0) > arriveGrace;
    final lateSession = (t.sessionLate ?? 0) > 0;
    // Late at all (excused or not): a reason can be picked or changed.
    final wasLateArrive = (t.arriveLate ?? 0) > arriveGrace;
    final wasLateSession = (t.overMinutes ?? 0) > sessionGrace;
    Widget excuseRow(bool arrive) {
      final on = arrive ? t.excuseArrive : t.excuseSession;
      return ListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        leading: Icon(on ? Icons.verified_outlined : Icons.help_outline, size: 20),
        title: Text(arrive ? 'عذر التأخر في الوصول' : 'عذر زيادة المدة'),
        subtitle: Text(on ? excuseLabel(t, arrive: arrive) : 'بلا عذر (يُحسب)'),
        trailing: const Icon(Icons.edit_outlined, size: 18),
        onTap: () => chooseExcuse(context, t, arrive: arrive),
      );
    }

    final bad = app.tripMismatches([t]);
    final weekMessage = app.tripWeekMessage(s, t);
    return Scaffold(
      appBar: AppBar(title: Text(tripTitle(s, t))),
      body: ListView(
        padding: const EdgeInsets.only(top: 6, bottom: 32),
        children: [
          if (t.inSession) SessionCard(trip: t, showOpen: false),
          Section(
            title: '${formatShortDate(at)} ${clockText(at)}',
            children: [
              row('المختصون', t.specs.map((e) => e.name).join('، ')),
              if (t.anyCash) row('كاش', formatMoney(t.collected)),
              if (t.anyPrepaid) row('تحويل', formatMoney(t.transferred)),
              if (t.paidNow > 0) row('للمختصين الآن', '− ${formatMoney(t.paidNow)}'),
              if (t.sentAccountId != null && t.sentNow > 0) row('منه تحويل', formatMoney(t.sentNow)),
              row('حصتي', formatMoney(tripMine(t))),
              row('للعمل الحر', formatMoney(t.remaining), bold: true),
              if (bad.isNotEmpty) Text(bad.single.$2, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ),
          Section(
            title: 'الأوقات',
            children: [
              if (t.dueAt != null) row('موعد العميل', clockText(t.dueAt!)),
              if (t.doneAt != null)
                row(
                  lateArrive ? 'وصلت (بدأت الجلسة) · متأخر ${minutesText(t.arriveCounted!)}' : 'وصلت (بدأت الجلسة)',
                  clockText(t.doneAt!),
                  color: lateArrive ? red : null,
                ),
              if (wasLateArrive) excuseRow(true),
              row('انتهت الجلسة', t.sessionEnd == null ? (t.inSession ? 'جارية' : '—') : clockText(t.sessionEnd!)),
              if (t.actualMinutes != null)
                row(
                  lateSession ? 'المدة · زادت ${minutesText(t.overMinutes!)}' : 'المدة',
                  '${minutesText(t.actualMinutes!)} من ${minutesText(t.plannedMinutes)}',
                  color: lateSession ? red : null,
                ),
              if (wasLateSession && t.specs.length <= 1) excuseRow(false),
              // More than one specialist: each one's end, length and reason.
              if (t.specs.length > 1 && t.sessionEnd != null)
                for (final x in t.specs) ...[
                  row(
                    '${x.name} · انتهى ${clockText(t.endOf(x)!)}',
                    '${minutesText(t.endOf(x)!.difference(t.doneAt!).inMinutes)} من ${minutesText(t.plannedFor(x.sid))}',
                    color: (t.lateFor(x) ?? 0) > 0 ? red : null,
                  ),
                  if ((t.overFor(x) ?? 0) > sessionGrace)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      leading: Icon(t.excusedFor(x) ? Icons.verified_outlined : Icons.help_outline, size: 20),
                      title: Text('عذر ${x.name} · زادت ${minutesText(t.overFor(x)!)}'),
                      subtitle: Text(t.excusedFor(x) ? excuseLabel(t, arrive: false, spec: x) : 'بلا عذر (يُحسب)'),
                      trailing: const Icon(Icons.edit_outlined, size: 18),
                      onTap: () => chooseExcuse(context, t, arrive: false, spec: x),
                    ),
                ],
              if (t.doneAt != null && !t.inSession)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: () => editSessionTimes(context, t),
                    icon: const Icon(Icons.edit_calendar_outlined, size: 18),
                    label: const Text('عدّل الوصول وبداية الجلسة ونهايتها'),
                  ),
                ),
              row(
                'المسافة',
                t.km == 0
                    ? 'لم تُحسب'
                    : '${t.km.toStringAsFixed(1)} كم${MishwarStore.lacksDistance(t) ? ' (جزئية)' : ''}',
              ),
              OutlinedButton.icon(
                onPressed: () =>
                    Navigator.of(context)
                        .push(MaterialPageRoute(builder: (_) => MissingDistanceScreen(tripIds: [t.id]))),
                icon: const Icon(Icons.route_outlined, size: 18),
                label: Text(MishwarStore.lacksDistance(t) ? 'أضف المواقع واحسب المسافة' : 'المواقع والمسافة'),
              ),
            ],
          ),
          Section(
            title: 'الرسائل',
            children: [
              GroupMessageBox(label: 'الرسالة الأولى', text: t.groupMsg),
              if (weekMessage.isNotEmpty) GroupMessageBox(label: 'الرسالة الثانية (الأسبوع)', text: weekMessage),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () async {
                    if (!await confirm(
                      context,
                      'إعادة فتح المشوار؟',
                      'يبقى تسجيله في العمل الحر كما هو حتى تحفظ. بعد التعديل يمكنك حفظه بأوقات الجلسة الأصلية أو تسجيل وصول جديد.',
                      yes: 'إعادة فتح',
                    )) {
                      return;
                    }
                    if (!context.mounted || !await mayTouchTrip(context, t)) return;
                    await app.reopenTrip(s, t);
                    if (context.mounted) {
                      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const TripScreen()));
                    }
                  },
                  child: const Text('إعادة فتح للتعديل'),
                ),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                  onPressed: () async {
                    if (await confirm(
                      context,
                      'حذف المشوار؟',
                      'يُحذف المشوار وما سُجّل له في العمل الحر. لا يمكن التراجع.',
                      yes: 'حذف',
                      danger: true,
                    )) {
                      if (!context.mounted || !await mayTouchTrip(context, t)) return;
                      await app.unrecordTrip(t);
                      await s.deleteTrip(t);
                      if (context.mounted) Navigator.of(context).pop();
                    }
                  },
                  child: const Text('حذف'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A period to look in.
enum _Period { all, thisWeek, lastWeek, thisMonth, custom }

/// A state to look for.
enum _State { late, noDistance, open, mismatch }

/// All finished trips, week by week; searched by any word and narrowed by period,
/// specialist, state and how it was paid, with the total of what is shown.
class TripHistoryScreen extends StatefulWidget {
  const TripHistoryScreen({super.key});

  @override
  State<TripHistoryScreen> createState() => _TripHistoryScreenState();
}

class _TripHistoryScreenState extends State<TripHistoryScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<MishwarStore>().measureMissing();
    });
  }

  String _q = '';
  _Period _period = _Period.all;
  DateTimeRange? _range;
  String? _sid;
  _State? _state;
  bool? _transfer;

  bool get _filtered =>
      _q.trim().isNotEmpty || _period != _Period.all || _sid != null || _state != null || _transfer != null;

  /// Every word the trip can be found by.
  String _words(MishwarStore s, Trip t) => [
    'مشوار ${t.no}',
    '${t.no}',
    for (final d in t.dests) ...[s.districtName(d), d.phone, d.services, d.address, d.notes],
    for (final x in t.specs) x.name,
    t.groupMsg,
  ].join(' ');

  /// Each word typed starts a word of the trip (numbers: anywhere, for phones),
  /// so «سا» finds «سارة» but not a name that only has those letters inside it.
  static bool _matches(String text, String query) {
    final words = foldAr(text).split(RegExp(r'[\s،,·\-—]+'));
    for (final q in foldAr(query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty)) {
      final ok = RegExp(r'^\d+$').hasMatch(q) ? words.any((w) => w.contains(q)) : words.any((w) => w.startsWith(q));
      if (!ok) return false;
    }
    return true;
  }

  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _inPeriod(Trip t) {
    final at = t.doneAt ?? t.createdAt;
    final now = DateTime.now();
    final week = TripMoney.weekOfMoment(now);
    switch (_period) {
      case _Period.all:
        return true;
      case _Period.thisWeek:
        return TripMoney.weekOfMoment(at) == week;
      case _Period.lastWeek:
        return TripMoney.weekOfMoment(at) == week.subtract(const Duration(days: 7));
      case _Period.thisMonth:
        final d = freelanceWorkDay(at);
        return d.year == now.year && d.month == now.month;
      case _Period.custom:
        final r = _range;
        if (r == null) return true;
        final d = freelanceWorkDay(at);
        return !d.isBefore(r.start) && !d.isAfter(r.end);
    }
  }

  bool _hasState(AppState app, Trip t) => switch (_state) {
    null => true,
    _State.late => (t.sessionLate ?? 0) > 0 || (t.arriveCounted ?? 0) > arriveGrace,
    _State.noDistance => MishwarStore.lacksDistance(t),
    _State.open => t.inSession,
    _State.mismatch => app.tripMismatches([t]).isNotEmpty,
  };

  String get _periodLabel => switch (_period) {
    _Period.all => 'كل الفترات',
    _Period.thisWeek => 'هذا الأسبوع',
    _Period.lastWeek => 'الأسبوع الماضي',
    _Period.thisMonth => 'هذا الشهر',
    _Period.custom =>
      _range == null
          ? 'تاريخ معيّن'
          : _range!.start == _range!.end
          ? formatShortDate(_range!.start)
          : '${formatShortDate(_range!.start)} – ${formatShortDate(_range!.end)}',
  };

  Future<void> _pickPeriod() async {
    final v = await showModalBottomSheet<_Period>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (p, l) in const [
              (_Period.all, 'كل الفترات'),
              (_Period.thisWeek, 'هذا الأسبوع'),
              (_Period.lastWeek, 'الأسبوع الماضي'),
              (_Period.thisMonth, 'هذا الشهر'),
              (_Period.custom, 'تاريخ معيّن… (يوم أو من–إلى)'),
            ])
              ListTile(
                title: Text(l),
                trailing: _period == p ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(c, p),
              ),
          ],
        ),
      ),
    );
    if (v == null || !mounted) return;
    if (v == _Period.custom) {
      final now = DateTime.now();
      final r = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2025),
        lastDate: DateTime(now.year, now.month, now.day),
        initialDateRange: _range,
        helpText: 'اختر يوماً أو من–إلى',
      );
      if (r == null) return;
      setState(() {
        _period = v;
        _range = r;
      });
    } else {
      setState(() => _period = v);
    }
  }

  Future<void> _pickSpecialist(MishwarStore s) async {
    final v = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.7),
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(title: const Text('كل المختصين'), onTap: () => Navigator.pop(c, '')),
              for (final x in s.specialists.where((x) => x.name.isNotEmpty))
                ListTile(
                  title: Text(x.name),
                  trailing: _sid == x.id ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.pop(c, x.id),
                ),
            ],
          ),
        ),
      ),
    );
    if (v == null) return;
    setState(() => _sid = v.isEmpty ? null : v);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    final app = context.watch<AppState>();
    final theme = Theme.of(context);
    final shown = [
      for (final t in s.finished)
        if (_inPeriod(t) &&
            (_sid == null || t.specs.any((x) => x.sid == _sid)) &&
            (_transfer == null || (_transfer! ? t.anyPrepaid : t.collected > 0)) &&
            _hasState(app, t) &&
            (_q.trim().isEmpty || _matches(_words(s, t), _q)))
          t,
    ];
    int sum(int Function(Trip) f) => shown.fold(0, (a, t) => a + f(t));
    // Week by week, newest first.
    final byWeek = <DateTime, List<Trip>>{};
    for (final t in shown) {
      (byWeek[TripMoney.weekOfMoment(t.doneAt ?? t.createdAt)] ??= []).add(t);
    }
    final weeks = {for (final w in app.freelanceWeeks()) w.start: w};
    final spName = _sid == null ? null : s.specialist(_sid!)?.name;
    Widget chip(String label, bool on, VoidCallback tap, {VoidCallback? clear}) => Padding(
      padding: const EdgeInsetsDirectional.only(end: 6),
      child: on && clear != null
          ? InputChip(label: Text(label), selected: true, onPressed: tap, onDeleted: clear)
          : FilterChip(label: Text(label), selected: on, onSelected: (_) => tap()),
    );
    List<Widget> week(List<MapEntry<DateTime, List<Trip>>> entries) => [
      for (final e in entries) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(weekLabel(e.key), style: theme.textTheme.titleSmall),
              Text(
                [
                  '${e.value.length} مشوار',
                  'للعمل الحر ${formatMoney(e.value.fold(0, (a, t) => a + t.remaining))}',
                  if (!_filtered && weeks[e.key] != null) ...[
                    'سددت ${formatMoney(weeks[e.key]!.covered - app.freelanceWeekCosts(e.key))}',
                    'المتبقي ${formatMoney(weeks[e.key]!.left)}',
                  ],
                ].join(' · '),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Column(
            children: [for (final t in e.value) TripRow(trip: t, shared: _sid != null)],
          ),
        ),
      ],
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('سجل المشاوير')),
      body: ListView(
        padding: const EdgeInsets.only(top: 6, bottom: 32),
        children: [
          Section(
            title: 'مستحق ${forName(app.tripWeeklyName)} الآن',
            children: [
              Text(
                formatMoney(app.freelanceOwed),
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: const Color(0xFF9A5F06),
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Text('يشمل كل المشاوير وكل ما في العمل الحر. السداد الأسبوعي من صفحة «العمل الحر».'),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: SearchBox(
              controller: _search,
              hint: 'ابحث: رقم المشوار، الحي، المختص، جوال العميل، الخدمة…',
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
          // Specialists whose name starts with what is typed: one tap filters by them exactly.
          if (_q.trim().isNotEmpty)
            if ([
                  for (final x in s.specialists)
                    if (x.name.isNotEmpty && x.id != _sid && _matches(x.name, _q)) x,
                ]
                case final hits when hits.isNotEmpty)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                child: Row(
                  children: [
                    for (final x in hits.take(8))
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: ActionChip(
                          avatar: const Icon(Icons.person_outline, size: 18),
                          label: Text(x.name),
                          onPressed: () => setState(() {
                            _sid = x.id;
                            _q = '';
                            _search.clear();
                          }),
                        ),
                      ),
                  ],
                ),
              ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            child: Row(
              children: [
                chip(
                  _periodLabel,
                  _period != _Period.all,
                  _pickPeriod,
                  clear: () => setState(() {
                    _period = _Period.all;
                    _range = null;
                  }),
                ),
                chip(
                  spName ?? 'المختص',
                  _sid != null,
                  () => _pickSpecialist(s),
                  clear: () => setState(() => _sid = null),
                ),
                for (final (st, l) in const [
                  (_State.late, 'متأخرة'),
                  (_State.noDistance, 'بلا مسافة'),
                  (_State.open, 'جلسة لم تنتهِ'),
                  (_State.mismatch, 'غير مطابقة'),
                ])
                  chip(l, _state == st, () => setState(() => _state = _state == st ? null : st)),
                chip('كاش', _transfer == false, () => setState(() => _transfer = _transfer == false ? null : false)),
                chip('تحويل', _transfer == true, () => setState(() => _transfer = _transfer == true ? null : true)),
              ],
            ),
          ),
          if (_filtered)
            Section(
              title: 'النتائج: ${shown.length} مشوار',
              children: [
                _line('الكاش', sum((t) => t.collected)),
                if (sum((t) => t.transferred) > 0) _line('التحويل', sum((t) => t.transferred)),
                _line('للعمل الحر', sum((t) => t.remaining), bold: true),
                _line('حصتي', sum(tripMine)),
                // A specialist's filter: the amounts are of whole sessions, some shared with others.
                if (shown.where((t) => t.specs.length > 1).length case final n when n > 0 && _sid != null)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF9A5F06).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.info_outline, size: 18, color: Color(0xFF9A5F06)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '$n من هذه المشاوير مشتركة مع مختصين آخرين (معلَّمة «مشتركة»)، والمبالغ أعلاه للجلسة كاملة لا لـ${spName ?? 'المختص'} وحده.',
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                s.finished.isEmpty
                    ? 'لا توجد مشاوير منتهية بعد. عند الضغط على «وصلت» يُحفظ المشوار هنا.'
                    : 'لا مشاوير بهذا البحث.',
                textAlign: TextAlign.center,
              ),
            ),
          // A search shows every match together; otherwise finished months are archived.
          ...(_filtered
              ? week(byWeek.entries.toList())
              : monthArchive<MapEntry<DateTime, List<Trip>>>(
                  context,
                  byWeek.entries.toList(),
                  // The running week stays open, even when it began last month.
                  (e) => e.key == TripMoney.weekOfMoment(DateTime.now()) ? DateTime.now() : e.key,
                  week,
                  summary: (l) => '${l.fold(0, (a, e) => a + e.value.length)} مشوار',
                )),
        ],
      ),
    );
  }

  Widget _line(String a, int v, {bool bold = false}) {
    final st = TextStyle(fontWeight: bold ? FontWeight.w700 : null);
    return Row(
      children: [
        Expanded(child: Text(a, style: st)),
        Text(formatMoney(v), style: st),
      ],
    );
  }
}
