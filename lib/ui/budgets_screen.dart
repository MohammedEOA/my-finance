import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../state/forecast.dart';
import '../util/format.dart';
import 'feedback.dart';
import 'plan_edit_screen.dart';
import 'runway_card.dart';
import 'wish_plan_screen.dart';
import 'widgets.dart';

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
    final debtOut = p.debtsOut.fold(0, (a, x) => a + x.expected);
    final debtIn = p.debtsIn.fold(0, (a, x) => a + x.expected);
    final inc = p.income.fold(0, (a, x) => a + x.expected);
    final exp = p.expenses.fold(0, (a, x) => a + x.expected);
    return Scaffold(
      appBar: AppBar(
        title: const Text('الميزانية'),
        actions: [
          IconButton(
            tooltip: 'عدّل المتوقع لكل التصنيفات',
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
                for (var i = 0; i < months.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      key: _chipKeys.putIfAbsent(i, GlobalKey.new),
                      selected: _at == i,
                      onSelected: (_) => _go(i, months.length),
                      label: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            i == 0
                                ? 'هذا الشهر'
                                : DateFormat(
                                    months[i].month.year == DateTime.now().year ? 'MMMM' : 'MMMM y',
                                    'ar',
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
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragEnd: (e) {
                final v = e.primaryVelocity ?? 0;
                if (v.abs() < 300) return;
                _go(_at + (v > 0 ? 1 : -1), months.length);
              },
              child: ListView(
                key: const PageStorageKey('budget-page'),
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                children: [
                  if (current) const RunwayCard(),
                  Card(
                    color: theme.colorScheme.secondaryContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('الموازنة المتوقعة لشهر ${formatMonth(p.month)}', style: theme.textTheme.titleMedium),
                          const SizedBox(height: 8),
                          row('الدخل المتوقع لكامل الشهر', inc, color: incomeColor),
                          if (debtIn > 0) row('ديون تُسدَّد لك', debtIn, color: incomeColor),
                          row('المصروفات المتوقعة لكامل الشهر', exp, color: expenseColor),
                          if (debtOut > 0) row('أقساط وديون عليك', debtOut, color: expenseColor),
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
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('الرصيد المتوقع نهاية كل شهر', style: theme.textTheme.titleSmall),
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
                  if (p.debtsOut.isNotEmpty)
                    _Lines(
                      title: 'أقساط وديون عليك',
                      lines: p.debtsOut,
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
    final total = lines.fold(0, (a, x) => a + x.expected);
    return Card(
      child: ExpansionTile(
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
                        if (current && l.done > 0) 'الباقي ${formatMoney(l.left)}',
                      ].join(' · '),
                      style: theme.textTheme.bodySmall,
                    ),
                    if (current && l.limit != null && l.limit! > 0 && l.key.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: LinearProgressIndicator(
                          value: (l.done / l.limit!).clamp(0, 1).toDouble(),
                          color: l.done > l.limit!
                              ? expenseColor
                              : l.done >= l.limit! * 0.8
                              ? Colors.orange
                              : incomeColor,
                          borderRadius: BorderRadius.circular(4),
                        ),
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
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(c).bottom),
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
                    label: Text('المتوسط الشهري منذ البداية ${formatMoney(avg)}', style: const TextStyle(fontSize: 12)),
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
              decoration: const InputDecoration(labelText: 'المبلغ المتوقع في الشهر', suffixText: 'ر.س'),
            ),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: true, label: Text('${formatMonth(month)} فقط')),
                const ButtonSegment(value: false, label: Text('وكل الأشهر القادمة')),
              ],
              selected: {onlyThis},
              onSelectionChanged: (v) => set(() => onlyThis = v.first),
            ),
            FilledButton(
              onPressed: () async {
                final v = parseMoney(amount.text);
                if (v == null || v < 0) return;
                await s.setPlanFixed(l.key, v, month: month, onlyThis: onlyThis);
                if (c.mounted) Navigator.pop(c);
              },
              child: const Text('حفظ'),
            ),
            if (fixed)
              OutlinedButton(
                onPressed: () async {
                  await s.setPlanFixed(l.key, null, month: month, onlyThis: true);
                  if (!onlyThis) await s.setPlanFixed(l.key, null, month: month);
                  if (c.mounted) Navigator.pop(c);
                },
                child: const Text('رجوع للتلقائي'),
              ),
            if (limit && l.categoryId != null)
              TextButton(
                onPressed: () {
                  Navigator.pop(c);
                  editBudget(context, s.budgetFor(l.categoryId), categoryId: l.categoryId, amount: l.average);
                },
                child: Text(s.budgetFor(l.categoryId) == null ? 'ضع حداً لهذا التصنيف' : 'عدّل حد هذا التصنيف'),
              ),
          ],
        ),
      ),
    ),
  );
}

/// The limit of a category: new ([categoryId]/[amount] filled in) or to change.
void editBudget(BuildContext context, Budget? b, {String? categoryId, int? amount}) => showModalBottomSheet(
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
    final ratio = spent / budget.amount;
    final color = ratio >= 1
        ? expenseColor
        : ratio >= 0.8
        ? Colors.orange
        : incomeColor;
    final left = budget.amount - spent;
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
          '${formatMoney(spent, withCurrency: false)}\nمن ${formatMoney(budget.amount, withCurrency: false)}',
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
        ? formatMoney(widget.existing!.amount, withCurrency: false)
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
    if (mounted) Navigator.pop(context);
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
