import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../state/forecast.dart';
import '../util/format.dart';
import 'feedback.dart';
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

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final months = s.plans();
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
      appBar: AppBar(title: const Text('الميزانية')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-budget',
        onPressed: () => editBudget(context, null),
        icon: const Icon(Icons.add),
        label: const Text('حد لتصنيف'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
        children: [
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (var i = 0; i < months.length; i++)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 6),
                    child: ChoiceChip(
                      label: Text(i == 0 ? 'هذا الشهر' : formatMonth(months[i].month)),
                      selected: _at == i,
                      onSelected: (_) => setState(() => _at = i),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Card(
            color: theme.colorScheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('الموازنة المتوقعة لشهر ${formatMonth(p.month)}', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  row('الدخل المتوقع', inc, color: incomeColor),
                  if (debtIn > 0) row('ديون تُسدَّد لك', debtIn, color: incomeColor),
                  row('المصروفات المتوقعة', exp, color: expenseColor),
                  if (debtOut > 0) row('أقساط وديون عليك', debtOut, color: expenseColor),
                  const Divider(),
                  row(
                    p.net >= 0 ? 'يتبقى لك' : 'العجز',
                    p.net.abs(),
                    bold: true,
                    color: p.net >= 0 ? incomeColor : expenseColor,
                  ),
                  row(current ? 'رصيدك الآن' : 'الرصيد أول الشهر', p.startBalance),
                  row(
                    'الرصيد المتوقع نهاية الشهر',
                    p.endBalance,
                    bold: true,
                    color: p.endBalance < 0 ? expenseColor : null,
                  ),
                  if (current)
                    Text(
                      'لهذا الشهر: نهايته = رصيدك الآن + ما بقي من الدخل − ما بقي من المصروفات والأقساط.',
                      style: theme.textTheme.bodySmall,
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
                  for (final m in months)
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
                                    await s.saveBudget(Budget(id: old?.id ?? newId(), categoryId: cat, amount: amount));
                                    showMessage('حُدّد حد ${s.category(cat)?.name ?? ''}: ${formatMoney(amount)}');
                                  },
                                  child: Text('اعتمد الحد ${formatMoney(h.setLimit!.$2)}'),
                                ),
                              ),
                      ),
                  ],
                ),
              ),
            ),
          _Lines(title: 'الدخل', lines: p.income, current: current, color: incomeColor),
          _Lines(
            title: 'المصروفات حسب التصنيف',
            lines: p.expenses,
            current: current,
            color: expenseColor,
            limits: true,
          ),
          if (p.debtsOut.isNotEmpty)
            _Lines(title: 'أقساط وديون عليك', lines: p.debtsOut, current: current, color: expenseColor),
          if (p.debtsIn.isNotEmpty)
            _Lines(title: 'ديون تُسدَّد لك', lines: p.debtsIn, current: current, color: incomeColor),
          const SizedBox(height: 8),
          Text(
            'كيف يُحسب المتوقع: الفواتير والعمليات المتكررة بمواعيدها، وأقساط الديون حسب خطط السداد، '
            'وكل تصنيف بحدّه إن حدّدت له حداً، وإلا بمتوسط آخر 3 أشهر.',
            style: theme.textTheme.bodySmall,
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
  const _Lines({
    required this.title,
    required this.lines,
    required this.current,
    required this.color,
    this.limits = false,
  });

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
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
              onTap: limits && l.categoryId != null
                  ? () => editBudget(context, s.budgetFor(l.categoryId), categoryId: l.categoryId, amount: l.average)
                  : null,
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
                          _ => 'حسب خطة السداد',
                        },
                        if (l.limit != null && l.average > 0) 'المتوسط ${formatMoney(l.average)}',
                        if (current && l.done > 0) 'حتى الآن ${formatMoney(l.done)}',
                        if (limits && l.categoryId != null && l.limit == null) 'اضغط لوضع حد',
                      ].join(' · '),
                      style: theme.textTheme.bodySmall,
                    ),
                    if (current && l.limit != null && l.limit! > 0)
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
        ],
      ),
    );
  }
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
