import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../util/format.dart';

Future<bool> confirmReplaceDebtPlan(BuildContext context, Debt debt, DateTime date) async {
  final entries = debt.plan.entries.where((entry) => entry.value > 0).toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  return await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('استبدال التوزيع الشهري؟'),
          content: SingleChildScrollView(
            child: Text([
              'سيصبح كامل المبلغ المتبقي مستحقًا في ${formatShortDate(date)}.',
              if (entries.isNotEmpty) 'التوزيع الحالي:',
              for (final entry in entries) '${entry.key} · ${formatMoney(entry.value)}',
              'الدفعات المسجّلة تبقى في سجل الدين.',
            ].join('\n')),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('استبدال التوزيع')),
          ],
        ),
      ) ??
      false;
}

Future<bool> editFullDebtDueDate(BuildContext context, Debt debt) async {
  final state = context.read<AppState>();
  final first = DateTime(2000), last = DateTime(2100, 12, 31);
  final due = debt.dueDate!;
  final initial = due.isBefore(first) ? first : (due.isAfter(last) ? last : due);
  final date = await showDatePicker(context: context, initialDate: initial, firstDate: first, lastDate: last);
  if (date == null || !context.mounted) return false;
  final latest = state.debt(debt.id);
  if (latest == null || !latest.hasFullDueDate || state.isClosed(latest)) return false;
  final hasPlan = latest.plan.isNotEmpty;
  if (hasPlan && !await confirmReplaceDebtPlan(context, latest, date)) return false;
  if (!context.mounted) return false;
  if (!await state.setFullDebtDueDate(latest, date, replacePlan: hasPlan)) return false;
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('حُفظ موعد السداد')));
  }
  return true;
}
