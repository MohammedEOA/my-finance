import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';

import 'package:intl/intl.dart' show DateFormat;
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../state/forecast.dart';
import '../util/format.dart';
import 'debt_detail_screen.dart';
import 'debt_due_date.dart';
import 'widgets.dart';

/// A month-by-month payment plan for debts that have no fixed schedule:
/// pick a month, type how much goes to each person, and see the month's total.
class DebtPlanScreen extends StatefulWidget {
  final DebtDirection direction;
  const DebtPlanScreen({super.key, this.direction = DebtDirection.iOwe});

  @override
  State<DebtPlanScreen> createState() => _DebtPlanScreenState();
}

class _DebtPlanScreenState extends State<DebtPlanScreen> {
  late DebtDirection _dir = widget.direction;
  int _month = 0;
  final _chipKeys = <int, GlobalKey>{};

  void _go(int k, int count) {
    if (k < 0 || k >= count) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _month = k);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _chipKeys[k]?.currentContext;
      if (c != null) Scrollable.ensureVisible(c, alignment: 0.5, duration: const Duration(milliseconds: 250));
    });
  }

  /// From this month to a year after the last planned or scheduled payment (at least two years).
  List<DateTime> _monthsFor(AppState s) {
    final now = DateTime.now();
    var last = DateTime(now.year + 2, now.month - 1);
    for (final d in s.openDebts(_dir)) {
      for (final k in s.planOf(d).keys) {
        final p = k.split('-');
        final m = DateTime(int.parse(p[0]), int.parse(p[1]) + 12);
        if (m.isAfter(last)) last = m;
      }
      if (d.mode == DebtMode.scheduled) {
        for (final i in s.scheduleOf(d)) {
          if (i.dueDate.isAfter(last)) last = DateTime(i.dueDate.year, i.dueDate.month);
        }
      }
    }
    return [for (var m = DateTime(now.year, now.month); !m.isAfter(last); m = DateTime(m.year, m.month + 1)) m];
  }

  /// A debt paid in full on a set date (no plan of its own): fixed in its month, like an installment.
  static bool _onDate(Debt d) => d.hasFullDueDate && d.plan.isEmpty;

  /// Installments of scheduled debts falling in [m] (still unpaid), and debts due in full then.
  List<(Debt, int)> _scheduledIn(AppState s, DateTime m) {
    final out = <(Debt, int)>[];
    for (final d in s.openDebts(_dir).where(_onDate)) {
      final left = s.plannedLeft(d, m);
      if (left > 0) out.add((d, left));
    }
    for (final d in s.openDebts(_dir).where((d) => d.mode == DebtMode.scheduled)) {
      final cov = s.installmentCoverage(d);
      final sum = s
          .scheduleOf(d)
          .where((i) => i.dueDate.year == m.year && i.dueDate.month == m.month)
          .fold(0, (a, i) => a + (i.amount - (cov[i.id] ?? 0)));
      if (sum > 0) out.add((d, sum));
    }
    return out;
  }

  int _total(AppState s, List<Debt> free, DateTime m) =>
      free.fold(0, (a, d) => a + s.plannedLeft(d, m)) + _scheduledIn(s, m).fold(0, (a, x) => a + x.$2);

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final theme = Theme.of(context);
    final months = _monthsFor(s);
    if (_month >= months.length) _month = 0;
    final month = months[_month];
    final free = s.openDebts(_dir).where((d) => d.mode != DebtMode.scheduled && !_onDate(d)).toList();
    final scheduled = _scheduledIn(s, month);
    final isNow = _month == 0;
    return Scaffold(
      appBar: AppBar(title: const Text('خطة السداد')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: SegmentedButton<DebtDirection>(
              segments: const [
                ButtonSegment(value: DebtDirection.iOwe, label: Text('ما عليّ')),
                ButtonSegment(value: DebtDirection.owedToMe, label: Text('ما لي')),
              ],
              selected: {_dir},
              onSelectionChanged: (v) => setState(() => _dir = v.first),
            ),
          ),
          SizedBox(
            height: 76,
            child: ListView(
              key: const PageStorageKey('plan-months'),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              children: [
                for (var k = 0; k < months.length; k++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      key: _chipKeys.putIfAbsent(k, GlobalKey.new),
                      selected: k == _month,
                      onSelected: (_) => _go(k, months.length),
                      label: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            DateFormat(
                              months[k].year == DateTime.now().year ? 'MMMM' : 'MMMM y',
                              uiLocale,
                            ).format(months[k]),
                          ),
                          Text(
                            formatMoney(_total(s, free, months[k]), withCurrency: false),
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            // Swipe sideways to move between months (right = next, as in Arabic).
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragEnd: (e) {
                final v = e.primaryVelocity ?? 0;
                if (v.abs() < 300) return;
                _go(_month + (v > 0 ? 1 : -1), months.length);
              },
              child: ListView(
                padding: const EdgeInsets.only(bottom: 48),
                children: [
                  Card(
                    margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: ListTile(
                      title: Text('مجموع ${formatMonth(month)}'),
                      subtitle: isNow ? const Text('بعد خصم ما سُدّد هذا الشهر') : null,
                      trailing: Text(
                        formatMoney(_total(s, free, month)),
                        style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  _BudgetCard(month: month, index: _month),
                  if (free.isEmpty && scheduled.isEmpty)
                    const Padding(padding: EdgeInsets.all(24), child: Text('لا توجد ديون مفتوحة.')),
                  if (free.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                      child: Text(
                        _dir == DebtDirection.iOwe
                            ? 'اكتب كم ستسدد لكل شخص في هذا الشهر. زر ⟳ يكرر المبلغ على الأشهر التالية حتى يكتمل السداد. '
                                  'الديون التي لها موعد سداد تظهر في شهرها بالأسفل مع الأقساط المجدولة.'
                            : 'اكتب كم سيسدد لك كل شخص في هذا الشهر. زر ⟳ يكرر المبلغ على الأشهر التالية حتى يكتمل السداد. '
                                  'الديون التي لها موعد سداد تظهر في شهرها بالأسفل مع الأقساط المجدولة.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  for (final d in free) ...[
                    _PlanRow(key: ValueKey('${d.id}-${FinanceQueries.monthKey(month)}'), debt: d, month: month),
                    if (d.hasFullDueDate && d.plan.isNotEmpty)
                      ListTile(
                        dense: true,
                        title: Text('موعد ${d.person} · ${formatShortDate(d.dueDate!)}'),
                        subtitle: const Text('يوجد توزيع شهري لهذا الدين'),
                        trailing: IconButton(
                          tooltip: tr('تعديل الموعد'),
                          onPressed: () => editFullDebtDueDate(context, d),
                          icon: const Icon(Icons.edit_calendar_outlined),
                        ),
                      ),
                  ],
                  if (scheduled.isNotEmpty) ...[
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
                      child: Text('أقساط مجدولة في هذا الشهر', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    for (final x in scheduled)
                      ListTile(
                        dense: true,
                        title: Text(x.$1.person),
                        subtitle: _onDate(x.$1)
                            ? Text(
                                x.$1.dueDate!.isBefore(today)
                                    ? 'سداد كامل · متأخر منذ ${formatShortDate(x.$1.dueDate!)}'
                                    : 'سداد كامل · موعده ${formatShortDate(x.$1.dueDate!)}',
                              )
                            : null,
                        trailing: _onDate(x.$1)
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  AmountText(x.$2),
                                  IconButton(
                                    tooltip: tr('تعديل الموعد'),
                                    onPressed: () => editFullDebtDueDate(context, x.$1),
                                    icon: const Icon(Icons.edit_calendar_outlined),
                                  ),
                                ],
                              )
                            : AmountText(x.$2),
                        onTap: () =>
                            Navigator.of(context)
                                .push(MaterialPageRoute(builder: (_) => DebtDetailScreen(debtId: x.$1.id))),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One person's plan, month by month, editable.
class DebtPlanPersonScreen extends StatelessWidget {
  final String debtId;
  const DebtPlanPersonScreen({super.key, required this.debtId});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final d = s.debt(debtId);
    if (d == null) return const Scaffold(body: SizedBox());
    final theme = Theme.of(context);
    final now = DateTime.now();
    var last = DateTime(now.year + 2, now.month - 1);
    for (final k in s.planOf(d).keys) {
      final p = k.split('-');
      final m = DateTime(int.parse(p[0]), int.parse(p[1]) + 12);
      if (m.isAfter(last)) last = m;
    }
    final months = [for (var m = DateTime(now.year, now.month); !m.isAfter(last); m = DateTime(m.year, m.month + 1)) m];
    final after = s.leftAfterPlan(d);
    final owed = d.direction == DebtDirection.owedToMe;
    return Scaffold(
      appBar: AppBar(
        title: Text('خطة ${d.person}'),
        actions: [
          IconButton(
            tooltip: tr('تفاصيل الدين'),
            icon: const Icon(Icons.receipt_long_outlined),
            onPressed: () =>
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => DebtDetailScreen(debtId: d.id))),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 48),
        children: [
          Card(
            margin: const EdgeInsets.all(16),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('المتبقي ${formatMoney(s.remainingOf(d))}', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text(
                    after > 0
                        ? 'بعد الخطة يبقى ${formatMoney(after)}'
                        : (after < 0 ? 'الخطة أكثر من المتبقي بـ ${formatMoney(-after)}' : 'تكتمل بالخطة ✓'),
                    style: TextStyle(color: after == 0 ? incomeColor : expenseColor, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    owed
                        ? 'اكتب كم سيسدد لك في كل شهر. زر ⟳ يكرر المبلغ على الأشهر التالية.'
                        : 'اكتب كم ستسدد في كل شهر. زر ⟳ يكرر المبلغ على الأشهر التالية.',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          for (final m in months)
            _PlanRow(key: ValueKey('${d.id}-m-${FinanceQueries.monthKey(m)}'), debt: d, month: m, byMonth: true),
        ],
      ),
    );
  }
}

class _PlanRow extends StatefulWidget {
  final Debt debt;
  final DateTime month;
  final bool byMonth; // on a person's page: one row per month
  const _PlanRow({super.key, required this.debt, required this.month, this.byMonth = false});

  @override
  State<_PlanRow> createState() => _PlanRowState();
}

class _PlanRowState extends State<_PlanRow> {
  late final _c = TextEditingController(text: _initial());
  final _focus = FocusNode();

  String get _key => FinanceQueries.monthKey(widget.month);

  String _initial() => _textFor(context.read<AppState>(), widget.debt);

  String _textFor(AppState s, Debt d) {
    final v = s.planOf(d)[_key];
    return v == null ? '' : (v == 0 ? '0' : formatMoney(v, withCurrency: false));
  }

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _save();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    _c.dispose();
    super.dispose();
  }

  int? get _value {
    final t = _c.text.trim();
    // Empty or a typed 0 (any digits) clears that month.
    if (t.isEmpty || RegExp(r'^[0٠.,٫]+$').hasMatch(t)) return 0;
    return parseMoney(t);
  }

  Future<void> _save() async {
    final v = _value;
    final s = context.read<AppState>();
    final d = s.debt(widget.debt.id) ?? widget.debt;
    if ((d.hasFullDueDate && d.plan.isEmpty) || v == null || v == (s.planOf(d)[_key] ?? 0)) return;
    await s.setDebtPlan(d, _key, v);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final d = s.debt(widget.debt.id) ?? widget.debt;
    final theme = Theme.of(context);
    final after = s.leftAfterPlan(d);
    final now = DateTime.now();
    final paid = widget.month.year == now.year && widget.month.month == now.month ? s.paidInMonth(d, widget.month) : 0;
    // Show changes made elsewhere (e.g. ⟳ on another month) unless this field is being typed in.
    final want = _textFor(s, d);
    if (!_focus.hasFocus && _c.text != want) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_focus.hasFocus) _c.text = want;
      });
    }
    return ListTile(
      title: Text(widget.byMonth ? formatMonth(widget.month) : d.person),
      onTap: widget.byMonth
          ? null
          : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => DebtPlanPersonScreen(debtId: d.id))),
      subtitle: widget.byMonth
          ? (paid > 0 ? Text('سُدّد هذا الشهر ${formatMoney(paid)}', style: theme.textTheme.bodySmall) : null)
          : Text.rich(
              TextSpan(
                style: theme.textTheme.bodySmall,
                children: [
                  TextSpan(text: 'المتبقي ${formatMoney(s.remainingOf(d))}\n'),
                  if (paid > 0) TextSpan(text: 'سُدّد هذا الشهر ${formatMoney(paid)}\n'),
                  TextSpan(
                    text: after > 0
                        ? 'بعد الخطة يبقى ${formatMoney(after)}'
                        : (after < 0 ? 'الخطة أكثر من المتبقي بـ ${formatMoney(-after)}' : 'تكتمل بالخطة ✓'),
                    style: TextStyle(color: after == 0 ? incomeColor : expenseColor, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
      isThreeLine: !widget.byMonth,
      trailing: SizedBox(
        width: 150,
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _c,
                focusNode: _focus,
                textAlign: TextAlign.center,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onSubmitted: (_) => _save(),
                decoration: const InputDecoration(isDense: true, hintText: '0'),
              ),
            ),
            IconButton(
              tooltip: tr('كرر على الأشهر التالية'),
              icon: const Icon(Icons.repeat),
              onPressed: () async {
                await _save();
                final v = _value ?? 0;
                if (v <= 0 || !context.mounted) return;
                await context.read<AppState>().fillDebtPlan(d, widget.month, v);
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text('كُرر ${formatMoney(v)} لـ${d.person} حتى اكتمال السداد')));
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// The month's budget beside the plan: what comes in, what goes out, what the
/// debts take and what is left, so payments are spread to fit. It is the
/// budget itself, so a change in the plan shows here and there at once.
class _BudgetCard extends StatelessWidget {
  final DateTime month;
  final int index; // months after this one
  const _BudgetCard({required this.month, required this.index});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final p = s.plans(count: index + 1).last;
    int sum(List<PlanLine> l) => l.fold(0, (a, x) => a + x.actual);
    final income = p.incomeTotal;
    final spend = sum(p.expenses);
    final debts = sum(p.ownDebts);
    final freelance = sum(p.debtsOut) - debts;
    final end = p.endBalance;
    final share = income > 0 ? (debts * 100 / income).round() : null;
    Widget row(String label, int v, {Color? color, bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          Text(
            formatMoney(v),
            style: TextStyle(color: color, fontWeight: bold ? FontWeight.bold : null),
          ),
        ],
      ),
    );
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('ميزانية ${formatMonth(month)}', style: theme.textTheme.titleSmall),
            const SizedBox(height: 6),
            if (index > 0) row('الرصيد أول الشهر', p.startBalance),
            row('الدخل المتوقع', income, color: incomeColor),
            row('المصروفات والفواتير', spend, color: expenseColor),
            row('سداد الديون', debts, color: expenseColor),
            if (freelance > 0) row('مستحق العمل الحر (الأسبوعي)', freelance, color: expenseColor),
            const Divider(height: 12),
            row(
              index == 0 ? 'يتبقى في نهاية الشهر' : 'يتبقى في نهاية الشهر (مع ما قبله)',
              end,
              color: end < 0 ? expenseColor : incomeColor,
              bold: true,
            ),
            if (share != null && debts > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  share > 40 ? 'الديون $share% من الدخل، والأفضل ألا تتجاوز 40%' : 'الديون $share% من الدخل',
                  style: theme.textTheme.bodySmall?.copyWith(color: share > 40 ? expenseColor : null),
                ),
              ),
            if (end < 0)
              Text(
                'لا يكفي هذا الشهر: خفّف سداد بعض الديون أو انقله لشهر لاحق.',
                style: theme.textTheme.bodySmall?.copyWith(color: expenseColor),
              ),
          ],
        ),
      ),
    );
  }
}
