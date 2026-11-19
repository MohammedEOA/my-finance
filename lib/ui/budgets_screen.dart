import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'feedback.dart';
import 'widgets.dart';

class BudgetsScreen extends StatelessWidget {
  const BudgetsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final now = DateTime.now();
    final theme = Theme.of(context);
    final totalLimit = s.budgets.fold(0, (a, b) => a + b.amount);
    final totalSpent = s.budgets.fold(0, (a, b) => a + s.spentIn(b.categoryId, now));
    return Scaffold(
      appBar: AppBar(title: const Text('الميزانيات الشهرية')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-budget',
        onPressed: () => _edit(context, null),
        icon: const Icon(Icons.add),
        label: const Text('ميزانية جديدة'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        children: [
          Text(
            'حدّد سقفاً شهرياً لأي تصنيف مصروف، ويصلك تنبيه عند الوصول إلى 80% منه وعند تجاوزه.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          if (s.budgets.isEmpty)
            const EmptyHint(icon: Icons.pie_chart_outline, text: 'لا توجد ميزانيات بعد')
          else ...[
            Card(
              color: theme.colorScheme.secondaryContainer,
              child: ListTile(
                title: Text('المجموع لشهر ${formatMonth(now)}'),
                subtitle: Text('صرفت ${formatMoney(totalSpent)} من ${formatMoney(totalLimit)}'),
              ),
            ),
            for (final b in s.budgets) BudgetTile(b, onTap: () => _edit(context, b)),
          ],
        ],
      ),
    );
  }

  void _edit(BuildContext context, Budget? b) => showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (_) => _BudgetForm(existing: b),
  );
}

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
  const _BudgetForm({this.existing});

  @override
  State<_BudgetForm> createState() => _BudgetFormState();
}

class _BudgetFormState extends State<_BudgetForm> {
  late String? _categoryId = widget.existing?.categoryId;
  late final _amount = TextEditingController(
    text: widget.existing == null ? '' : formatMoney(widget.existing!.amount, withCurrency: false),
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
              widget.existing == null ? 'ميزانية جديدة' : 'تعديل الميزانية',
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
