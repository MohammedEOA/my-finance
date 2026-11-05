import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'widgets.dart';

class RecurringScreen extends StatelessWidget {
  const RecurringScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('العمليات المتكررة')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-recurring',
        onPressed: () => _open(context, null),
        icon: const Icon(Icons.add),
        label: const Text('عملية متكررة'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        children: [
          Text(
            'مثل الإيجار والفواتير والاشتراكات: تُذكَّر بها في موعدها وتضغط «تم السداد»، أو تُسجَّل تلقائياً إن اخترت ذلك.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          if (s.recurring.isEmpty) const EmptyHint(icon: Icons.event_repeat, text: 'لا توجد عمليات متكررة بعد'),
          for (final r in s.recurring.where((r) => r.confirm && r.active)) BillTile(r, onEdit: () => _open(context, r)),
          for (final r in s.recurring.where((r) => !r.confirm || !r.active))
            Card(
              child: ListTile(
                leading: r.kind == TxnKind.transfer
                    ? const CircleAvatar(child: Icon(Icons.swap_horiz))
                    : CategoryAvatar(
                        icon: s.category(r.categoryId)?.icon ?? 'other_out',
                        color: s.category(r.categoryId)?.color ?? 0xFF9E9E9E,
                      ),
                title: Text(
                  r.note.isNotEmpty
                      ? r.note
                      : r.kind == TxnKind.transfer
                      ? 'تحويل'
                      : s.category(r.categoryId)?.name ?? '',
                ),
                subtitle: Text(
                  r.active
                      ? '${frequencyLabels[r.frequency]} · القادم ${formatShortDate(r.nextDate)}'
                      : '${frequencyLabels[r.frequency]} · موقوف',
                ),
                trailing: AmountText(r.amount, kind: r.kind),
                onTap: () => _open(context, r),
              ),
            ),
        ],
      ),
    );
  }

  void _open(BuildContext context, Recurring? r) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => RecurringForm(existing: r)));
}

class RecurringForm extends StatefulWidget {
  final Recurring? existing;
  const RecurringForm({super.key, this.existing});

  @override
  State<RecurringForm> createState() => _RecurringFormState();
}

class _RecurringFormState extends State<RecurringForm> {
  late TxnKind _kind;
  final _amount = TextEditingController();
  final _note = TextEditingController();
  String? _categoryId, _accountId, _toAccountId;
  late Frequency _frequency;
  late DateTime _start;
  late bool _active;
  late bool _confirm;
  String? _error;

  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>();
    final e = widget.existing;
    _kind = e?.kind ?? TxnKind.expense;
    _frequency = e?.frequency ?? Frequency.monthly;
    _start = e?.nextDate ?? DateTime.now();
    _active = e?.active ?? true;
    _confirm = e?.confirm ?? true;
    _categoryId = e?.categoryId;
    _accountId = e?.accountId ?? (s.activeAccounts.isNotEmpty ? s.activeAccounts.first.id : null);
    _toAccountId = e?.toAccountId;
    if (e != null) {
      _amount.text = formatMoney(e.amount, withCurrency: false);
      _note.text = e.note;
    }
  }

  Future<void> _save() async {
    final amount = parseMoney(_amount.text);
    String? error;
    if (amount == null) {
      error = 'اكتب مبلغاً صحيحاً';
    } else if (_accountId == null) {
      error = 'اختر الحساب';
    } else if (_kind == TxnKind.transfer && (_toAccountId == null || _toAccountId == _accountId)) {
      error = 'اختر حساباً مختلفاً للتحويل إليه';
    } else if (_kind != TxnKind.transfer && _categoryId == null) {
      error = 'اختر التصنيف';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    final e = widget.existing;
    await context.read<AppState>().saveRecurring(
      Recurring(
        id: e?.id ?? newId(),
        kind: _kind,
        amount: amount!,
        accountId: _accountId!,
        toAccountId: _kind == TxnKind.transfer ? _toAccountId : null,
        categoryId: _kind == TxnKind.transfer ? null : _categoryId,
        note: _note.text.trim(),
        frequency: _frequency,
        startDate: e?.startDate ?? _start,
        nextDate: _start,
        active: _active,
        confirm: _confirm,
        snoozeDate: e != null && dayString(e.nextDate) == dayString(_start) ? e.snoozeDate : null,
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final cats = _kind == TxnKind.transfer ? <Category>[] : s.categoriesOf(_kind);
    final today = DateTime.now();
    final startsPast = _start.isBefore(DateTime(today.year, today.month, today.day));
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? 'عملية متكررة جديدة' : 'تعديل العملية المتكررة'),
        actions: [
          if (widget.existing != null)
            IconButton(
              tooltip: 'حذف',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                await context.read<AppState>().deleteRecurring(widget.existing!.id);
                if (context.mounted) Navigator.pop(context);
              },
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<TxnKind>(
            segments: const [
              ButtonSegment(value: TxnKind.expense, label: Text('مصروف')),
              ButtonSegment(value: TxnKind.income, label: Text('دخل')),
              ButtonSegment(value: TxnKind.transfer, label: Text('تحويل')),
            ],
            selected: {_kind},
            onSelectionChanged: (v) => setState(() {
              _kind = v.first;
              _categoryId = null;
            }),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'المبلغ', suffixText: 'ر.س'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: 'الاسم (مثلاً: إيجار الشقة)'),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _accountId,
            decoration: InputDecoration(labelText: _kind == TxnKind.transfer ? 'من حساب' : 'الحساب'),
            items: [for (final a in s.activeAccounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
            onChanged: (v) => setState(() => _accountId = v),
          ),
          if (_kind == TxnKind.transfer) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _toAccountId,
              decoration: const InputDecoration(labelText: 'إلى حساب'),
              items: [for (final a in s.activeAccounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
              onChanged: (v) => setState(() => _toAccountId = v),
            ),
          ],
          if (cats.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in cats)
                  ChoiceChip(
                    avatar: Icon(iconFor(c.icon), color: Color(c.color), size: 18),
                    label: Text(c.name),
                    selected: _categoryId == c.id,
                    onSelected: (_) => setState(() => _categoryId = c.id),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          DropdownButtonFormField<Frequency>(
            initialValue: _frequency,
            decoration: const InputDecoration(labelText: 'التكرار'),
            items: [for (final f in Frequency.values) DropdownMenuItem(value: f, child: Text(frequencyLabels[f]!))],
            onChanged: (v) => setState(() => _frequency = v!),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event),
            title: Text(formatShortDate(_start)),
            subtitle: Text(widget.existing == null ? 'تاريخ أول مرة' : 'الموعد القادم'),
            onTap: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: _start,
                firstDate: DateTime(2000),
                lastDate: DateTime(2100),
              );
              if (d != null) setState(() => _start = d);
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('تذكيري وأؤكد السداد بنفسي'),
            subtitle: Text(
              _confirm
                  ? 'يصلك تذكير في الموعد، وتضغط «تم السداد» أو تؤجّلها لتاريخ آخر'
                  : 'تُسجَّل تلقائياً في موعدها دون سؤال (مناسب للراتب والاستقطاع الآلي)',
            ),
            value: _confirm,
            onChanged: (v) => setState(() => _confirm = v),
          ),
          if (startsPast && !_confirm)
            Text(
              'التاريخ في الماضي: ستُسجَّل كل المرات الفائتة حتى اليوم.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (widget.existing != null)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('مفعّلة'),
              value: _active,
              onChanged: (v) => setState(() => _active = v),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_error!, style: const TextStyle(color: expenseColor)),
            ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.check),
            label: const Padding(padding: EdgeInsets.all(12), child: Text('حفظ')),
          ),
        ],
      ),
    );
  }
}

String billName(AppState s, Recurring r) => r.note.isNotEmpty
    ? r.note
    : r.kind == TxnKind.transfer
    ? 'تحويل'
    : s.category(r.categoryId)?.name ?? '';

/// A bill that waits for confirmation, with pay / postpone actions.
class BillTile extends StatelessWidget {
  final Recurring bill;
  final VoidCallback? onEdit;
  const BillTile(this.bill, {super.key, this.onEdit});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final r = bill;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final late = r.dueDate.isBefore(today);
    final isToday = dayString(r.dueDate) == dayString(today);
    final when = late
        ? 'متأخرة منذ ${formatShortDate(r.dueDate)}'
        : isToday
        ? 'اليوم'
        : formatShortDate(r.dueDate);
    return Card(
      child: Column(
        children: [
          ListTile(
            leading: r.kind == TxnKind.transfer
                ? const CircleAvatar(child: Icon(Icons.swap_horiz))
                : CategoryAvatar(
                    icon: s.category(r.categoryId)?.icon ?? 'other_out',
                    color: s.category(r.categoryId)?.color ?? 0xFF9E9E9E,
                  ),
            title: Text(billName(s, r)),
            subtitle: Text(
              '${frequencyLabels[r.frequency]} · $when${r.snoozeDate != null ? ' (مؤجلة)' : ''}',
              style: late ? const TextStyle(color: expenseColor) : null,
            ),
            trailing: AmountText(r.amount, kind: r.kind),
            onTap: onEdit,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => _pay(context, r),
                    icon: const Icon(Icons.check),
                    label: Text(r.kind == TxnKind.income ? 'تم الاستلام' : 'تم السداد'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _postpone(context, r),
                    icon: const Icon(Icons.schedule),
                    label: const Text('تأجيل'),
                  ),
                ),
                PopupMenuButton<String>(
                  onSelected: (v) async {
                    if (v == 'skip') await context.read<AppState>().skipBill(r);
                  },
                  itemBuilder: (_) => const [PopupMenuItem(value: 'skip', child: Text('تخطّي هذه المرة'))],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pay(BuildContext context, Recurring r) async {
    final s = context.read<AppState>();
    final amount = TextEditingController(text: formatMoney(r.amount, withCurrency: false));
    var accountId = s.account(r.accountId) != null ? r.accountId : s.activeAccounts.firstOrNull?.id;
    var date = DateTime.now();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(billName(s, r)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: amount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'المبلغ المدفوع', suffixText: 'ر.س'),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: accountId,
                decoration: const InputDecoration(labelText: 'من حساب'),
                items: [for (final a in s.activeAccounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
                onChanged: (v) => set(() => accountId = v),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event),
                title: Text(formatShortDate(date)),
                subtitle: const Text('تاريخ السداد'),
                onTap: () async {
                  final d = await showDatePicker(
                    context: c,
                    initialDate: date,
                    firstDate: DateTime(2000),
                    lastDate: DateTime.now(),
                  );
                  if (d != null) set(() => date = d);
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('تسجيل')),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    final value = parseMoney(amount.text);
    if (value == null || accountId == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اكتب مبلغاً صحيحاً واختر الحساب')));
      return;
    }
    await s.markBillPaid(r, amount: value, paidOn: date, accountId: accountId);
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('تم التسجيل. الموعد القادم ${formatShortDate(r.after(r.nextDate))}')));
    }
  }

  Future<void> _postpone(BuildContext context, Recurring r) async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      helpText: 'التأجيل إلى',
      initialDate: DateTime(now.year, now.month, now.day + 3),
      firstDate: DateTime(now.year, now.month, now.day + 1),
      lastDate: DateTime(now.year, now.month + 3, now.day),
    );
    if (d == null || !context.mounted) return;
    await context.read<AppState>().postponeBill(r, d);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('أُجّلت إلى ${formatShortDate(d)} وسنذكّرك')));
    }
  }
}
