import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'pickers.dart';
import 'feedback.dart';
import 'widgets.dart';
import 'unsaved_guard.dart';

class GoalsScreen extends StatelessWidget {
  const GoalsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('أهداف الادخار')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-goal',
        onPressed: () => _edit(context, null),
        icon: const Icon(Icons.add),
        label: const Text('هدف جديد'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        children: [
          if (s.goals.isEmpty)
            const EmptyHint(icon: Icons.flag_outlined, text: 'لا توجد أهداف بعد.\nمثلاً: سيارة، سفر، صندوق طوارئ.'),
          for (final g in s.goals) GoalCard(g, onTap: () => _edit(context, g)),
        ],
      ),
    );
  }

  void _edit(BuildContext context, Goal? g) => showFormSheet(
    context: context,
    isScrollControlled: true,
    builder: (_) => _GoalForm(existing: g),
  );
}

class GoalCard extends StatelessWidget {
  final Goal goal;
  final VoidCallback? onTap;
  const GoalCard(this.goal, {super.key, this.onTap});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final progress = s.goalProgress(goal);
    final ratio = (progress / goal.target).clamp(0, 1).toDouble();
    final linked = goal.accountId != null ? s.account(goal.accountId) : null;
    String? perMonth;
    if (goal.targetDate != null && progress < goal.target) {
      final now = DateTime.now();
      final months = (goal.targetDate!.year - now.year) * 12 + goal.targetDate!.month - now.month;
      if (months > 0) perMonth = 'تحتاج ${formatMoney(((goal.target - progress) / months).ceil())} شهرياً';
    }
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CategoryAvatar(icon: goal.icon, color: goal.color),
                  const SizedBox(width: 12),
                  Expanded(child: Text(goal.name, style: theme.textTheme.titleMedium)),
                  Text('${(ratio * 100).toStringAsFixed(0)}٪', style: theme.textTheme.titleMedium),
                ],
              ),
              const SizedBox(height: 12),
              LinearProgressIndicator(
                value: ratio,
                color: Color(goal.color),
                minHeight: 8,
                borderRadius: BorderRadius.circular(4),
              ),
              const SizedBox(height: 8),
              Text('${formatMoney(progress)} من ${formatMoney(goal.target)}'),
              if (linked != null) Text('يتبع رصيد حساب «${linked.name}»', style: theme.textTheme.bodySmall),
              if (goal.targetDate != null)
                Text(
                  'الموعد: ${formatShortDate(goal.targetDate!)}${perMonth != null ? ' · $perMonth' : ''}',
                  style: theme.textTheme.bodySmall,
                ),
              if (linked == null && progress < goal.target)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Wrap(
                    spacing: 8,
                    children: [
                      TextButton.icon(
                        onPressed: () => _adjust(context, goal, -1),
                        icon: const Icon(Icons.remove),
                        label: const Text('سحب'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () => _adjust(context, goal, 1),
                        icon: const Icon(Icons.add),
                        label: const Text('إيداع'),
                      ),
                    ],
                  ),
                ),
              if (progress >= goal.target)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    '🎉 تحقق الهدف!',
                    style: TextStyle(color: incomeColor, fontWeight: FontWeight.bold),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _adjust(BuildContext context, Goal g, int sign) async {
    final c = TextEditingController();
    final v = await showFormDialog<int>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(sign > 0 ? 'إيداع في «${g.name}»' : 'سحب من «${g.name}»'),
        content: TextField(
          controller: c,
          onTap: () => cursorToEnd(c),
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'المبلغ', suffixText: 'ر.س'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(d, parseMoney(c.text)), child: const Text('تم')),
        ],
      ),
    );
    if (v == null || !context.mounted) return;
    final saved = (g.saved + sign * v).clamp(0, 1 << 40);
    await context.read<AppState>().saveGoal(
      Goal(
        id: g.id,
        name: g.name,
        target: g.target,
        saved: saved,
        targetDate: g.targetDate,
        accountId: g.accountId,
        icon: g.icon,
        color: g.color,
      ),
    );
  }
}

class _GoalForm extends StatefulWidget {
  final Goal? existing;
  const _GoalForm({this.existing});

  @override
  State<_GoalForm> createState() => _GoalFormState();
}

class _GoalFormState extends State<_GoalForm> {
  late final _name = TextEditingController(text: widget.existing?.name);
  late final _target = TextEditingController(
    text: widget.existing == null ? '' : formatMoney(widget.existing!.target, withCurrency: false),
  );
  late DateTime? _date = widget.existing?.targetDate;
  late String? _accountId = widget.existing?.accountId;
  late String _icon = widget.existing?.icon ?? 'savings';
  late int _color = widget.existing?.color ?? appColors[0];
  String? _error;

  Future<void> _save() async {
    final target = parseMoney(_target.text);
    if (_name.text.trim().isEmpty || target == null) {
      setState(() => _error = 'اكتب اسم الهدف والمبلغ المطلوب');
      return;
    }
    await context.read<AppState>().saveGoal(
      Goal(
        id: widget.existing?.id ?? newId(),
        name: _name.text.trim(),
        target: target,
        saved: widget.existing?.saved ?? 0,
        targetDate: _date,
        accountId: _accountId,
        icon: _icon,
        color: _color,
      ),
    );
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
            Text(widget.existing == null ? 'هدف جديد' : 'تعديل الهدف', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'اسم الهدف (مثلاً: سيارة)'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _target,
              onTap: () => cursorToEnd(_target),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'المبلغ المطلوب', suffixText: 'ر.س'),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event),
              title: Text(_date == null ? 'بدون موعد' : formatShortDate(_date!)),
              subtitle: const Text('موعد تحقيق الهدف (اختياري)'),
              trailing: _date == null
                  ? null
                  : IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _date = null)),
              onTap: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: _date ?? DateTime.now().add(const Duration(days: 365)),
                  firstDate: DateTime.now(),
                  lastDate: DateTime(2100),
                );
                if (d != null) setState(() => _date = d);
              },
            ),
            DropdownButtonFormField<String?>(
              initialValue: _accountId,
              decoration: const InputDecoration(
                labelText: 'ربط بحساب (اختياري)',
                helperText: 'لو ربطته بحساب ادخار، يتبع التقدم رصيد الحساب تلقائياً',
              ),
              items: [
                const DropdownMenuItem(value: null, child: Text('بدون، أسجّل الإيداع يدوياً')),
                for (final a in s.activeAccounts) DropdownMenuItem(value: a.id, child: Text(a.name)),
              ],
              onChanged: (v) => setState(() => _accountId = v),
            ),
            const SizedBox(height: 12),
            ColorPicker(value: _color, onChanged: (c) => setState(() => _color = c)),
            const SizedBox(height: 8),
            IconPicker(value: _icon, color: _color, onChanged: (i) => setState(() => _icon = i)),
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
                      await s.deleteGoal(id);
                      showUndo('حُذف الهدف', () => s.restoreRow('goals', id));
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
