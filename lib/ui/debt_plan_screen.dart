import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../util/format.dart';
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

  /// Installments of scheduled debts falling in [m] (still unpaid).
  List<(Debt, int)> _scheduledIn(AppState s, DateTime m) {
    final out = <(Debt, int)>[];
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
    final theme = Theme.of(context);
    final months = _monthsFor(s);
    if (_month >= months.length) _month = 0;
    final month = months[_month];
    final free = s.openDebts(_dir).where((d) => d.mode != DebtMode.scheduled).toList();
    final scheduled = _scheduledIn(s, month);
    final isNow = _month == 0;
    return Scaffold(
      appBar: AppBar(title: const Text('خطة السداد')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 48),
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
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              children: [
                for (var k = 0; k < months.length; k++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      selected: k == _month,
                      onSelected: (_) => setState(() => _month = k),
                      label: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            DateFormat(
                              months[k].year == DateTime.now().year ? 'MMMM' : 'MMMM y',
                              'ar',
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
          if (free.isEmpty && scheduled.isEmpty)
            const Padding(padding: EdgeInsets.all(24), child: Text('لا توجد ديون مفتوحة.')),
          if (free.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text(
                _dir == DebtDirection.iOwe
                    ? 'اكتب كم ستسدد لكل شخص في هذا الشهر. زر ⟳ يكرر المبلغ على الأشهر التالية حتى يكتمل السداد. '
                          'الديون التي لها تاريخ تظهر تلقائياً في شهرها.'
                    : 'اكتب كم سيسدد لك كل شخص في هذا الشهر. زر ⟳ يكرر المبلغ على الأشهر التالية حتى يكتمل السداد. '
                          'الديون التي لها تاريخ تظهر تلقائياً في شهرها.',
                style: theme.textTheme.bodySmall,
              ),
            ),
          for (final d in free)
            _PlanRow(key: ValueKey('${d.id}-${FinanceQueries.monthKey(month)}'), debt: d, month: month),
          if (scheduled.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text('أقساط مجدولة في هذا الشهر', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
            for (final x in scheduled) ListTile(dense: true, title: Text(x.$1.person), trailing: AmountText(x.$2)),
          ],
        ],
      ),
    );
  }
}

class _PlanRow extends StatefulWidget {
  final Debt debt;
  final DateTime month;
  const _PlanRow({super.key, required this.debt, required this.month});

  @override
  State<_PlanRow> createState() => _PlanRowState();
}

class _PlanRowState extends State<_PlanRow> {
  late final _c = TextEditingController(text: _initial());
  final _focus = FocusNode();

  String get _key => FinanceQueries.monthKey(widget.month);

  String _initial() {
    final v = context.read<AppState>().planOf(widget.debt)[_key];
    return v == null ? '' : formatMoney(v, withCurrency: false);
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

  int? get _value => _c.text.trim().isEmpty ? 0 : parseMoney(_c.text);

  Future<void> _save() async {
    final v = _value;
    final s = context.read<AppState>();
    final d = s.debt(widget.debt.id) ?? widget.debt;
    if (v == null || v == (s.planOf(d)[_key] ?? 0)) return;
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
    return ListTile(
      title: Text(d.person),
      subtitle: Text.rich(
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
      isThreeLine: true,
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
              tooltip: 'كرر على الأشهر التالية',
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
