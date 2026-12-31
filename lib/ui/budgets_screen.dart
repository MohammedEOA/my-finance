import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';

import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../state/forecast.dart';
import '../util/format.dart';
import 'feedback.dart';
import 'plan_edit_screen.dart';
import 'wish_plan_screen.dart';
import 'widgets.dart';
import 'unsaved_guard.dart';

/// «الميزانية»: the expected budget of this month and the months after
/// (bills, recurring income, debt plans, each category's usual or its
/// limit), hints to make it better, and the limits per category.
class BudgetsScreen extends StatefulWidget {
  const BudgetsScreen({super.key});

  @override
  State<BudgetsScreen> createState() => _BudgetsScreenState();
}

class _BudgetsScreenState extends State<BudgetsScreen> {
  int _at = 0;
  final _chipKeys = <int, GlobalKey>{};

  /// The finished month shown (an index in [_pastMonths], newest first), or null.
  int? _pastAt;
  Map<String, MonthPlan> _saved = const {};
  final _pastKeys = <int, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    context.read<AppState>().planHistory().then((h) {
      if (mounted) setState(() => _saved = h);
    });
    // The finished months sit before this month: start on this month.
    WidgetsBinding.instance.addPostFrameCallback((_) => _go(0, 1));
  }

  void _goPast(int? k, int count) {
    if (k != null && (k < 0 || k >= count)) return;
    setState(() => _pastAt = k);
    final c = (k == null ? _chipKeys[_at] : _pastKeys[k])?.currentContext;
    if (c != null) Scrollable.ensureVisible(c, alignment: 0.5, duration: const Duration(milliseconds: 250));
  }

  void _go(int k, int count) {
    if (k < 0 || k >= count) return;
    setState(() => _at = k);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _chipKeys[k]?.currentContext;
      if (c != null) Scrollable.ensureVisible(c, alignment: 0.5, duration: const Duration(milliseconds: 250));
    });
  }

  /// As in the debt plan: from this month to a year after the last planned or
  /// scheduled debt payment, two years at least.
  static int _monthCount(AppState s) {
    final now = DateTime.now();
    var last = DateTime(now.year + 2, now.month - 1);
    for (final dir in DebtDirection.values) {
      for (final d in s.openDebts(dir)) {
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
    }
    return (last.year - now.year) * 12 + last.month - now.month + 1;
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final months = s.plans(count: _monthCount(s));
    if (_at >= months.length) _at = 0;
    final past = s.pastBudgetMonths(_saved);
    if (_pastAt != null && _pastAt! >= past.length) _pastAt = null;
    final p = months[_at];
    final current = _at == 0;
    final hints = s.budgetHints(months);
    Widget row(String a, int v, {bool bold = false, Color? color}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(a, style: bold ? const TextStyle(fontWeight: FontWeight.w700) : null),
          ),
          Text(
            formatMoney(v),
            style: TextStyle(fontWeight: bold ? FontWeight.w700 : null, color: color),
          ),
        ],
      ),
    );
    // The freelance weekly party's money is apart from the debts: it is theirs, paid week by week.
    final debtOut = p.debtsOut.where((x) => x.key != 'f').fold(0, (a, x) => a + x.actual);
    final freelance = p.debtsOut.where((x) => x.key == 'f').fold(0, (a, x) => a + x.actual);
    final debtIn = p.debtsIn.fold(0, (a, x) => a + x.actual);
    final inc = p.income.fold(0, (a, x) => a + x.expected);
    final exp = p.expenses.fold(0, (a, x) => a + x.actual);
    return Scaffold(
      appBar: AppBar(
        title: const Text('الميزانية'),
        actions: [
          IconButton(
            tooltip: tr('عدّل المتوقع لكل التصنيفات'),
            icon: const Icon(Icons.edit_note),
            onPressed: () => openPlanEdit(context, p.month),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-budget',
        onPressed: () => editBudget(context, null),
        icon: const Icon(Icons.add),
        label: const Text('حد لتصنيف'),
      ),
      // The months stay on top while the page scrolls, as in the debt plan.
      body: Column(
        children: [
          SizedBox(
            height: 76,
            child: ListView(
              key: const PageStorageKey('budget-months'),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              children: [
                // Finished months, oldest first, before this month.
                for (var i = past.length - 1; i >= 0; i--)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      key: _pastKeys.putIfAbsent(i, GlobalKey.new),
                      selected: _pastAt == i,
                      onSelected: (_) => _goPast(i, past.length),
                      label: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            DateFormat(
                              past[i].year == DateTime.now().year ? 'MMMM' : 'MMMM y',
                              uiLocale,
                            ).format(past[i]),
                          ),
                          Text('منتهٍ', style: theme.textTheme.bodySmall),
                        ],
                      ),
                    ),
                  ),
                for (var i = 0; i < months.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      key: _chipKeys.putIfAbsent(i, GlobalKey.new),
                      selected: _pastAt == null && _at == i,
                      onSelected: (_) {
                        setState(() => _pastAt = null);
                        _go(i, months.length);
                      },
                      label: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            i == 0
                                ? 'هذا الشهر'
                                : DateFormat(
                                    months[i].month.year == DateTime.now().year ? 'MMMM' : 'MMMM y',
                                    uiLocale,
                                  ).format(months[i].month),
                          ),
                          Text(
                            formatMoney(months[i].endBalance, withCurrency: false),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: months[i].endBalance < 0 ? expenseColor : null,
                            ),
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
            child: _pastAt != null
                ? GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onHorizontalDragEnd: (e) {
                      final v = e.primaryVelocity ?? 0;
                      if (v.abs() < 300) return;
                      // Next: a newer month (or this month after the newest finished one).
                      if (v > 0) {
                        _goPast(_pastAt == 0 ? null : _pastAt! - 1, past.length);
                      } else {
                        _goPast(_pastAt! + 1, past.length);
                      }
                    },
                    child: _PastMonth(b: s.pastBudget(past[_pastAt!], _saved)),
                  )
                : GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onHorizontalDragEnd: (e) {
                      final v = e.primaryVelocity ?? 0;
                      if (v.abs() < 300) return;
                      if (v < 0 && _at == 0 && past.isNotEmpty) return _goPast(0, past.length);
                      _go(_at + (v > 0 ? 1 : -1), months.length);
                    },
                    child: ListView(
                      key: const PageStorageKey('budget-page'),
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                      children: [
                        Card(
                          color: theme.colorScheme.secondaryContainer,
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  'الموازنة المتوقعة لشهر ${formatMonth(p.month)}',
                                  style: theme.textTheme.titleMedium,
                                ),
                                const SizedBox(height: 8),
                                row('الدخل المتوقع لكامل الشهر', inc, color: incomeColor),
                                if (debtIn > 0) row('ديون تُسدَّد لك', debtIn, color: incomeColor),
                                row('المصروفات المتوقعة لكامل الشهر', exp, color: expenseColor),
                                if (debtOut > 0) row('أقساط وديون عليك', debtOut, color: expenseColor),
                                if (freelance > 0) row('مستحق العمل الحر (الأسبوعي)', freelance, color: expenseColor),
                                const Divider(),
                                row(
                                  p.net >= 0 ? 'يتبقى لك من هذا الشهر' : 'العجز في هذا الشهر',
                                  p.net.abs(),
                                  bold: true,
                                  color: p.net >= 0 ? incomeColor : expenseColor,
                                ),
                                const SizedBox(height: 10),
                                // The end of the month, step by step (this month: only what is still to come,
                                // since what already happened is in the balance now).
                                Text('الرصيد نهاية الشهر', style: theme.textTheme.titleSmall),
                                row(current ? 'رصيدك الآن (كل الحسابات)' : 'الرصيد أول الشهر', p.startBalance),
                                row(current ? '+ الدخل القادم المتوقع' : '+ الدخل', p.incomeLeft, color: incomeColor),
                                row(
                                  current ? '− المصروفات القادمة المتوقعة' : '− المصروفات',
                                  p.expensesLeft,
                                  color: expenseColor,
                                ),
                                if (p.debtsOutLeft > 0)
                                  row(
                                    current ? '− الأقساط القادمة المتوقعة' : '− الأقساط',
                                    p.debtsOutLeft,
                                    color: expenseColor,
                                  ),
                                const Divider(),
                                row(
                                  '= الرصيد المتوقع في نهاية الشهر',
                                  p.endBalance,
                                  bold: true,
                                  color: p.endBalance < 0 ? expenseColor : null,
                                ),
                              ],
                            ),
                          ),
                        ),
                        _MonthCharts(p, current: current),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text('الرصيد المتوقع نهاية كل شهر', style: theme.textTheme.titleSmall),
                                const SizedBox(height: 6),
                                _EndBalanceChart(months.skip(_at).take(6).toList()),
                                const SizedBox(height: 6),
                                for (final m in months.skip(_at).take(6))
                                  row(
                                    formatMonth(m.month),
                                    m.endBalance,
                                    bold: m == p,
                                    color: m.endBalance < 0 ? expenseColor : null,
                                  ),
                              ],
                            ),
                          ),
                        ),
                        if (hints.isNotEmpty)
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text('مؤشرات لتحسين ميزانيتك', style: theme.textTheme.titleSmall),
                                  for (final h in hints)
                                    ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      leading: Icon(
                                        switch (h.level) {
                                          'warn' => Icons.warning_amber_rounded,
                                          'good' => Icons.check_circle_outline,
                                          _ => Icons.lightbulb_outline,
                                        },
                                        color: switch (h.level) {
                                          'warn' => expenseColor,
                                          'good' => incomeColor,
                                          _ => Colors.orange,
                                        },
                                      ),
                                      title: Text(h.text),
                                      subtitle: h.setLimit == null
                                          ? null
                                          : Align(
                                              alignment: AlignmentDirectional.centerStart,
                                              child: TextButton(
                                                onPressed: () async {
                                                  final (cat, amount) = h.setLimit!;
                                                  final old = s.budgetFor(cat);
                                                  await s.saveBudget(
                                                    Budget(id: old?.id ?? newId(), categoryId: cat, amount: amount),
                                                  );
                                                  showMessage(
                                                    'حُدّد حد ${s.category(cat)?.name ?? ''}: ${formatMoney(amount)}',
                                                  );
                                                },
                                                child: Text('اعتمد الحد ${formatMoney(h.setLimit!.$2)}'),
                                              ),
                                            ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        _Lines(
                          title: 'الدخل',
                          lines: p.income,
                          current: current,
                          color: incomeColor,
                          month: p.month,
                          kind: TxnKind.income,
                        ),
                        _Lines(
                          title: 'المصروفات حسب التصنيف',
                          lines: p.expenses,
                          current: current,
                          color: expenseColor,
                          limits: true,
                          month: p.month,
                          kind: TxnKind.expense,
                        ),
                        if (p.debtsOut.any((x) => x.key != 'f'))
                          _Lines(
                            title: 'أقساط وديون عليك',
                            lines: p.debtsOut.where((x) => x.key != 'f').toList(),
                            current: current,
                            color: expenseColor,
                            month: p.month,
                          ),
                        if (p.debtsOut.any((x) => x.key == 'f'))
                          _Lines(
                            title: 'العمل الحر (يُسلَّم أسبوعياً)',
                            lines: p.debtsOut.where((x) => x.key == 'f').toList(),
                            current: current,
                            color: expenseColor,
                            month: p.month,
                          ),
                        if (p.debtsIn.isNotEmpty)
                          _Lines(
                            title: 'ديون تُسدَّد لك',
                            lines: p.debtsIn,
                            current: current,
                            color: incomeColor,
                            month: p.month,
                          ),
                        const SizedBox(height: 8),
                        Text(
                          'كيف يُحسب المتوقع: الفواتير والعمليات المتكررة بمواعيدها، وأقساط الديون حسب خطط السداد، '
                          'وكل تصنيف بحدّه إن حدّدت له حداً، وإلا بمتوسط آخر 3 أشهر. '
                          'اضغط أي بند لتكتب مبلغه المتوقع بنفسك (لهذا الشهر فقط أو معه كل الأشهر القادمة).',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// One part of the plan: its lines with what each stands on; an expense
/// category opens its limit.
class _Lines extends StatelessWidget {
  final String title;
  final List<PlanLine> lines;
  final bool current;
  final Color color;
  final bool limits;
  final DateTime month;

  /// Categories of this kind can be added by hand (null: none).
  final TxnKind? kind;
  const _Lines({
    required this.title,
    required this.lines,
    required this.current,
    required this.color,
    required this.month,
    this.limits = false,
    this.kind,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = lines.fold(0, (a, x) => a + x.actual);
    final isIncome = kind == TxnKind.income;
    return Card(
      child: ExpansionTile(
        key: PageStorageKey('budget-lines-$title'),
        title: Text(title),
        trailing: Text(
          formatMoney(total),
          style: TextStyle(color: color, fontWeight: FontWeight.w600),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        children: [
          if (lines.isEmpty) const Text('لا شيء متوقع.'),
          for (final l in lines)
            InkWell(
              onTap: l.key.isEmpty
                  ? null
                  : l.key == 'w'
                  ? () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WishPlanScreen()))
                  : () => _editLine(context, l, month, limit: limits && l.key.startsWith('c:')),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(l.name)),
                        Text(formatMoney(l.expected)),
                      ],
                    ),
                    Text(
                      [
                        switch (l.basis) {
                          'حد' => 'حدّك',
                          'متوسط' => 'متوسط آخر 3 أشهر',
                          'متكرر' => 'عملية متكررة',
                          'مقتنيات' => 'حسب جدولة المقتنيات',
                          'يدوي' => 'كتبته بنفسك (التلقائي ${formatMoney(l.auto)})',
                          _ => 'حسب خطة السداد',
                        },
                        if (l.limit != null && l.average > 0) 'المتوسط ${formatMoney(l.average)}',
                        if (current && l.done > 0) 'حتى الآن ${formatMoney(l.done)}',
                        if (current && l.done > 0 && l.left > 0) 'الباقي ${formatMoney(l.left)}',
                        if (current &&
                            l.done > 0 &&
                            l.left == 0 &&
                            !(isIncome && l.done > l.expected) &&
                            !(l.limit != null && l.done > l.limit!))
                          'مكتمل ✓',
                        if (current && l.limit != null && l.done > l.limit!)
                          'تجاوزت الحد بـ ${formatMoney(l.done - l.limit!)}',
                        if (l.key == 'w')
                          context.read<AppState>().wishPlannedIn(month).map((x) => x.$1.name).join('، '),
                      ].join(' · '),
                      style: theme.textTheme.bodySmall,
                    ),
                    if (current && isIncome && l.done > l.expected)
                      Text(
                        'زيادة عن المتوقع ${formatMoney(l.done - l.expected)}',
                        style: theme.textTheme.bodySmall?.copyWith(color: _incomeSurplusColor(context)),
                      ),
                    if (current && (l.expected > 0 || (isIncome && l.done > 0)))
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: ProgressSplit(done: l.done, total: l.limit ?? l.expected, income: isIncome),
                      ),
                  ],
                ),
              ),
            ),
          if (kind != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => openPlanEdit(context, month),
                icon: const Icon(Icons.edit_note, size: 18),
                label: const Text('عدّل المتوقع لكل التصنيفات'),
              ),
            ),
        ],
      ),
    );
  }
}

/// Every category's expected amount of [month] on one page.
void openPlanEdit(BuildContext context, DateTime month) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => PlanEditScreen(month: month)));

/// A line's expected amount written by hand, for this month or every month; or back to the worked-out one.
Future<void> _editLine(
  BuildContext context,
  PlanLine l,
  DateTime month, {
  bool limit = false,
  bool adding = false,
}) async {
  final s = context.read<AppState>();
  final fixed = l.basis == 'يدوي';
  // A category: its monthly average since the first record, and last month (two amounts to weigh).
  final kind = l.key.startsWith('c:') ? s.category(l.categoryId)?.kind : null;
  final (avg, last) = kind == null ? (0, 0) : s.suggestFor(l.categoryId!, kind);
  final amount = TextEditingController(text: formatMoney(adding ? avg : l.expected, withCurrency: false, mask: false));
  void use(int v) {
    amount.text = formatMoney(v, withCurrency: false, mask: false);
    cursorToEnd(amount);
  }

  var onlyThis = fixed && s.planFixedMonthOnly(l.key, month);
  String? error;
  var saving = false;
  await showFormSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(c).bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Text('المتوقع: ${l.name}', style: Theme.of(c).textTheme.titleMedium),
              if (!adding)
                Text('التلقائي ${formatMoney(fixed ? l.auto : l.expected)}', style: Theme.of(c).textTheme.bodySmall),
              if (kind != null)
                Wrap(
                  spacing: 8,
                  children: [
                    ActionChip(
                      label: Text(
                        'المتوسط الشهري منذ البداية ${formatMoney(avg)}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      onPressed: () => use(avg),
                    ),
                    ActionChip(
                      label: Text('الشهر السابق ${formatMoney(last)}', style: const TextStyle(fontSize: 12)),
                      onPressed: () => use(last),
                    ),
                  ],
                ),
              TextField(
                controller: amount,
                autofocus: true,
                onTap: () => cursorToEnd(amount),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                enabled: !saving,
                decoration: InputDecoration(labelText: 'المبلغ المتوقع في الشهر', suffixText: 'ر.س', errorText: error),
                onChanged: (_) {
                  if (error != null) set(() => error = null);
                },
              ),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: true, label: Text('${formatMonth(month)} فقط')),
                  const ButtonSegment(value: false, label: Text('وكل الأشهر القادمة')),
                ],
                selected: {onlyThis},
                onSelectionChanged: saving ? null : (v) => set(() => onlyThis = v.first),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        if (saving) return;
                        final input = normalizeMoneyInput(amount.text);
                        final value = RegExp(r'^0+(?:\.0+)?$').hasMatch(input) ? 0 : parseMoney(amount.text);
                        if (value == null) {
                          set(() => error = 'أدخل صفراً أو مبلغاً صحيحاً أكبر منه');
                          return;
                        }
                        set(() {
                          saving = true;
                          error = null;
                        });
                        try {
                          await s.setPlanFixed(l.key, value, month: month, onlyThis: onlyThis);
                          if (c.mounted) {
                            Navigator.pop(c);
                            showMessage(
                              onlyThis ? 'حُفظ المتوقع لهذا الشهر' : 'حُفظ المتوقع لهذا الشهر والأشهر القادمة',
                            );
                          }
                        } catch (_) {
                          if (c.mounted) {
                            set(() {
                              saving = false;
                              error = 'تعذّر إكمال الحفظ. راجع الميزانية قبل إعادة المحاولة.';
                            });
                          }
                        }
                      },
                child: Text(saving ? 'جارٍ الحفظ…' : 'حفظ المتوقع'),
              ),
              if (fixed)
                OutlinedButton(
                  onPressed: saving
                      ? null
                      : () async {
                          if (saving) return;
                          set(() => saving = true);
                          try {
                            await s.setPlanFixed(l.key, null, month: month, onlyThis: true);
                            if (!onlyThis) await s.setPlanFixed(l.key, null, month: month);
                            if (c.mounted) {
                              Navigator.pop(c);
                              showMessage('أُعيد حساب المتوقع تلقائيًا');
                            }
                          } catch (_) {
                            if (c.mounted) {
                              set(() {
                                saving = false;
                                error = 'تعذّر تغيير طريقة الحساب. راجع الميزانية قبل إعادة المحاولة.';
                              });
                            }
                          }
                        },
                  child: const Text('رجوع للتلقائي'),
                ),
              if (limit && l.categoryId != null)
                TextButton(
                  onPressed: saving
                      ? null
                      : () {
                          Navigator.pop(c);
                          editBudget(context, s.budgetFor(l.categoryId), categoryId: l.categoryId, amount: l.average);
                        },
                  child: Text(s.budgetFor(l.categoryId) == null ? 'ضع حداً لهذا التصنيف' : 'عدّل حد هذا التصنيف'),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The limit of a category: new ([categoryId]/[amount] filled in) or to change.
void editBudget(BuildContext context, Budget? b, {String? categoryId, int? amount}) => showFormSheet(
  context: context,
  isScrollControlled: true,
  builder: (_) => _BudgetForm(existing: b, categoryId: categoryId, amount: amount),
);

class BudgetTile extends StatelessWidget {
  final Budget budget;
  final VoidCallback? onTap;
  const BudgetTile(this.budget, {super.key, this.onTap});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final c = s.category(budget.categoryId);
    final spent = s.spentIn(budget.categoryId, DateTime.now());
    final limit = s.limitIn(budget.categoryId, DateTime.now()) ?? budget.amount;
    final ratio = limit > 0 ? spent / limit : (spent > 0 ? 2.0 : 0.0);
    final color = ratio > 1
        ? expenseColor
        : ratio >= 0.8
        ? Colors.orange
        : incomeColor;
    final left = limit - spent;
    return Card(
      child: ListTile(
        onTap: onTap,
        leading: CategoryAvatar(icon: c?.icon ?? 'other_out', color: c?.color ?? 0xFF9E9E9E),
        title: Text(c?.name ?? 'تصنيف محذوف'),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: ratio.clamp(0, 1).toDouble(),
              color: color,
              backgroundColor: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(4),
            ),
            const SizedBox(height: 4),
            Text(
              left >= 0 ? 'متبقٍ ${formatMoney(left)}' : 'تجاوزت بـ ${formatMoney(-left)}',
              style: TextStyle(color: left >= 0 ? null : expenseColor),
            ),
          ],
        ),
        trailing: Text(
          '${formatMoney(spent, withCurrency: false)}\nمن ${formatMoney(limit, withCurrency: false)}',
          textAlign: TextAlign.end,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    );
  }
}

class _BudgetForm extends StatefulWidget {
  final Budget? existing;
  final String? categoryId;
  final int? amount;
  const _BudgetForm({this.existing, this.categoryId, this.amount});

  @override
  State<_BudgetForm> createState() => _BudgetFormState();
}

class _BudgetFormState extends State<_BudgetForm> {
  late String? _categoryId = widget.existing?.categoryId ?? widget.categoryId;
  late final _amount = TextEditingController(
    text: widget.existing != null
        ? formatMoney(
            context.read<AppState>().standingLimit(widget.existing!.categoryId, DateTime.now()) ??
                widget.existing!.amount,
            withCurrency: false,
          )
        : (widget.amount ?? 0) > 0
        ? formatMoney(widget.amount!, withCurrency: false)
        : '',
  );
  String? _error;

  Future<void> _save() async {
    final s = context.read<AppState>();
    final amount = parseMoney(_amount.text);
    if (_categoryId == null || amount == null) {
      setState(() => _error = 'اختر التصنيف واكتب المبلغ');
      return;
    }
    final other = s.budgetFor(_categoryId);
    if (other != null && other.id != widget.existing?.id) {
      setState(() => _error = 'لهذا التصنيف ميزانية من قبل');
      return;
    }
    await s.saveBudget(Budget(id: widget.existing?.id ?? newId(), categoryId: _categoryId!, amount: amount));
    if (mounted) {
      Navigator.pop(context);
      showMessage('حُفظ الحد الشهري');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.existing == null ? 'حد شهري لتصنيف' : 'تعديل الحد',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _categoryId,
              decoration: const InputDecoration(labelText: 'التصنيف'),
              items: [
                for (final c in s.categoriesOf(TxnKind.expense)) DropdownMenuItem(value: c.id, child: Text(c.name)),
              ],
              onChanged: (v) => setState(() => _categoryId = v),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amount,
              onTap: () => cursorToEnd(_amount),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'الحد الشهري', suffixText: 'ر.س'),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: const TextStyle(color: expenseColor)),
              ),
            const SizedBox(height: 16),
            Row(
              children: [
                if (widget.existing != null)
                  TextButton.icon(
                    onPressed: () async {
                      final s = context.read<AppState>();
                      final id = widget.existing!.id;
                      await s.deleteBudget(id);
                      showUndo('حُذفت الميزانية', () => s.restoreRow('budgets', id));
                      if (context.mounted) Navigator.pop(context);
                    },
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('حذف'),
                  ),
                const Spacer(),
                FilledButton(onPressed: _save, child: const Text('حفظ')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Color _incomeSurplusColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark ? const Color(0xFF81C784) : const Color(0xFF1B5E20);

/// A bar showing actual progress, the remainder and any amount above the target.
class ProgressSplit extends StatelessWidget {
  final int done, total;
  final bool income;
  const ProgressSplit({super.key, required this.done, required this.total, this.income = false});

  @override
  Widget build(BuildContext context) {
    final inside = done > total ? total : done;
    final left = total - inside;
    final over = done > total ? done - total : 0;
    Widget part(int flex, Color c) => Expanded(
      flex: flex,
      child: Container(height: 8, color: c),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: Row(
        spacing: 1,
        children: [
          if (inside > 0) part(inside, incomeColor),
          if (left > 0) part(left, Theme.of(context).colorScheme.outlineVariant),
          if (over > 0) part(over, income ? _incomeSurplusColor(context) : expenseColor),
        ],
      ),
    );
  }
}

/// The month in pictures: this month, how far each part has gone (green done,
/// red left); and where the expected spending goes, by category.
class _MonthCharts extends StatelessWidget {
  final MonthPlan p;
  final bool current;
  const _MonthCharts(this.p, {required this.current});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final theme = Theme.of(context);
    int done(List<PlanLine> l) => l.fold(0, (a, x) => a + x.done);
    int all(List<PlanLine> l) => l.fold(0, (a, x) => a + x.expected);
    final debts = p.debtsOut.where((x) => x.key != 'f').toList();
    Widget bar(String label, List<PlanLine> l, String verb) {
      final d = done(l), t = all(l);
      final isIncome = verb == 'وصل';
      if (t == 0 && !(isIncome && d > 0)) return const SizedBox();
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(label)),
                Text(
                  d > t && isIncome
                      ? 'زيادة عن المتوقع ${formatMoney(d - t)}'
                      : d > t && verb == 'صُرف'
                      ? 'صُرف ${formatMoney(d)}، زاد ${formatMoney(d - t)}'
                      : d >= t
                      ? 'مكتمل ✓'
                      : '$verb ${formatMoney(d)} من ${formatMoney(t)}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: isIncome && d > t ? _incomeSurplusColor(context) : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            ProgressSplit(done: d, total: t, income: isIncome),
          ],
        ),
      );
    }

    // Where the spending goes: the biggest lines, the rest together.
    final lines = [...p.expenses.where((l) => l.actual > 0)]..sort((a, b) => b.actual.compareTo(a.actual));
    final top = lines.take(6).toList();
    final rest = lines.skip(6).fold(0, (a, l) => a + l.actual);
    const palette = [0xFFE53935, 0xFF1E88E5, 0xFFFB8C00, 0xFF8E24AA, 0xFF00897B, 0xFF6D4C41, 0xFF9E9E9E];
    Color colorOf(int i, PlanLine? l) {
      final c = l?.categoryId == null ? null : s.category(l!.categoryId)?.color;
      return Color(c ?? palette[i % palette.length]);
    }

    final slices = [
      for (var i = 0; i < top.length; i++) (top[i].name, top[i].actual, colorOf(i, top[i])),
      if (rest > 0) ('غيرها', rest, Color(palette.last)),
    ];
    final total = slices.fold(0, (a, x) => a + x.$2);
    if (total == 0 && !current) return const SizedBox();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (current) ...[
              Text('وضعك هذا الشهر', style: theme.textTheme.titleSmall),
              bar('الدخل', [...p.income, ...p.debtsIn], 'وصل'),
              bar('المصروفات', p.expenses, 'صُرف'),
              bar('الأقساط والديون', debts, 'سُدّد'),
              const SizedBox(height: 16),
            ],
            if (total > 0) ...[
              Text('أين يذهب المصروف المتوقع', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              Row(
                children: [
                  SizedBox(
                    width: 120,
                    height: 120,
                    child: PieChart(
                      PieChartData(
                        centerSpaceRadius: 30,
                        sectionsSpace: 2,
                        sections: [
                          for (final x in slices)
                            PieChartSectionData(value: x.$2.toDouble(), color: x.$3, radius: 28, showTitle: false),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final x in slices)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              children: [
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(color: x.$3, shape: BoxShape.circle),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(x.$1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
                                ),
                                Text(
                                  '${(x.$2 * 100 / total).round()}%',
                                  style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The expected balance at each month's end, as bars (below zero in red).
class _EndBalanceChart extends StatelessWidget {
  final List<MonthPlan> months;
  const _EndBalanceChart(this.months);

  @override
  Widget build(BuildContext context) {
    if (months.length < 2) return const SizedBox();
    final theme = Theme.of(context);
    // Right to left, as Arabic reads: this month on the right.
    final order = months.reversed.toList();
    final values = order.map((m) => m.endBalance / 100).toList();
    final hi = values.fold<double>(0, (a, v) => v > a ? v : a);
    final lo = values.fold<double>(0, (a, v) => v < a ? v : a);
    final pad = (hi - lo) * 0.1 + 1;
    return SizedBox(
      height: 170,
      child: BarChart(
        BarChartData(
          maxY: hi + pad,
          minY: lo < 0 ? lo - pad : 0,
          gridData: const FlGridData(show: false),
          borderData: FlBorderData(show: false),
          barTouchData: BarTouchData(enabled: false),
          titlesData: FlTitlesData(
            leftTitles: const AxisTitles(),
            rightTitles: const AxisTitles(),
            topTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                interval: 1,
                reservedSize: 28,
                getTitlesWidget: (v, meta) => SideTitleWidget(
                  meta: meta,
                  child: Text(
                    formatCompact(values[v.toInt()]),
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 10),
                  ),
                ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                interval: 1,
                reservedSize: 28,
                getTitlesWidget: (v, meta) => SideTitleWidget(
                  meta: meta,
                  child: Text(
                    DateFormat('MMM', uiLocale).format(order[v.toInt()].month),
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 10),
                  ),
                ),
              ),
            ),
          ),
          barGroups: [
            for (var i = 0; i < values.length; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: values[i],
                    width: 18,
                    color: values[i] < 0 ? expenseColor : incomeColor,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// A finished month: what was expected against what really happened.
class _PastMonth extends StatelessWidget {
  final PastBudget b;
  const _PastMonth({required this.b});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = b.plan;
    int exp(List<PlanLine> l) => l.fold(0, (a, x) => a + x.expected);
    int done(List<PlanLine> l) => l.fold(0, (a, x) => a + x.done);
    final inDone = done(p.income) + done(p.debtsIn);
    final outDone = done(p.expenses) + done(p.debtsOut);
    final net = inDone - outDone;
    Widget head(String a, {bool bold = false}) => Expanded(
      child: Text(a, style: bold ? const TextStyle(fontWeight: FontWeight.w700) : null),
    );
    Widget money(int v, {Color? color, bool bold = false}) => SizedBox(
      width: 92,
      child: Text(
        formatMoney(v, withCurrency: false),
        textAlign: TextAlign.end,
        style: TextStyle(color: color, fontWeight: bold ? FontWeight.w700 : null),
      ),
    );
    Widget total(String a, int expected, int actual, {required bool income}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          head(a),
          money(expected),
          money(actual, color: income ? incomeColor : expenseColor, bold: true),
        ],
      ),
    );
    Widget section(String title, List<PlanLine> lines, {required bool income}) {
      if (lines.isEmpty) return const SizedBox.shrink();
      final sorted = [...lines]..sort((a, b) => b.done.compareTo(a.done));
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    head(title, bold: true),
                    SizedBox(
                      width: 92,
                      child: Text('المتوقع', textAlign: TextAlign.end, style: theme.textTheme.bodySmall),
                    ),
                    SizedBox(
                      width: 92,
                      child: Text('الفعلي', textAlign: TextAlign.end, style: theme.textTheme.bodySmall),
                    ),
                  ],
                ),
                const Divider(),
                for (final x in sorted)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        head(x.name),
                        money(x.expected),
                        money(
                          x.done,
                          // Spending above what was expected, or income below it, shows red.
                          color: (income ? x.done < x.expected : x.done > x.expected)
                              ? expenseColor
                              : (x.done != x.expected ? incomeColor : null),
                          bold: true,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
      children: [
        Card(
          color: theme.colorScheme.secondaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('ميزانية ${formatMonth(p.month)} (منتهٍ)', style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                Row(
                  children: [
                    head(''),
                    SizedBox(
                      width: 92,
                      child: Text('المتوقع', textAlign: TextAlign.end, style: theme.textTheme.bodySmall),
                    ),
                    SizedBox(
                      width: 92,
                      child: Text('الفعلي', textAlign: TextAlign.end, style: theme.textTheme.bodySmall),
                    ),
                  ],
                ),
                total('الدخل', exp(p.income) + exp(p.debtsIn), inDone, income: true),
                total('المصروفات', exp(p.expenses), done(p.expenses), income: false),
                if (p.debtsOut.isNotEmpty) total('الأقساط والديون', exp(p.debtsOut), done(p.debtsOut), income: false),
                const Divider(),
                Row(
                  children: [
                    head(net >= 0 ? 'بقي لك من الشهر' : 'العجز في الشهر', bold: true),
                    money(net.abs(), color: net >= 0 ? incomeColor : expenseColor, bold: true),
                  ],
                ),
                if (!b.saved) ...[
                  const SizedBox(height: 8),
                  Text(
                    'لم تُحفظ ميزانية هذا الشهر (كان ذلك قبل حفظها)، فالمعروض ما حدث فعلاً، '
                    'والمتوقع هو حد التصنيف إن وُضع. من الآن تُحفظ ميزانية كل شهر عند انتهائه.',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
        ),
        section('المصروفات', p.expenses, income: false),
        section('الأقساط والديون', p.debtsOut, income: false),
        section('الدخل', [...p.income, ...p.debtsIn], income: true),
      ],
    );
  }
}
