import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'widgets.dart';

class AddTxnScreen extends StatefulWidget {
  final Txn? existing;
  const AddTxnScreen({super.key, this.existing});

  @override
  State<AddTxnScreen> createState() => _AddTxnScreenState();
}

class _AddTxnScreenState extends State<AddTxnScreen> {
  late TxnKind _kind;
  final _amount = TextEditingController();
  final _note = TextEditingController();
  String? _categoryId;
  String? _accountId;
  String? _toAccountId;
  late DateTime _date;
  String? _error;

  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>();
    final e = widget.existing;
    _kind = e?.kind ?? TxnKind.expense;
    _date = e?.date ?? DateTime.now();
    _categoryId = e?.categoryId;
    _accountId = e?.accountId ?? (s.activeAccounts.isNotEmpty ? s.activeAccounts.first.id : null);
    _toAccountId = e?.toAccountId;
    if (e != null) {
      _amount.text = formatMoney(e.amount, withCurrency: false);
      _note.text = e.note;
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final s = context.read<AppState>();
    final amount = parseMoney(_amount.text);
    String? error;
    if (amount == null) {
      error = 'اكتب مبلغاً صحيحاً أكبر من صفر';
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
    await s.saveTxn(
      Txn(
        id: widget.existing?.id ?? newId(),
        kind: _kind,
        amount: amount!,
        accountId: _accountId!,
        toAccountId: _kind == TxnKind.transfer ? _toAccountId : null,
        categoryId: _kind == TxnKind.transfer ? null : _categoryId,
        date: _date,
        note: _note.text.trim(),
      ),
    );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('حذف العملية؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await context.read<AppState>().deleteTxn(widget.existing!.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final accounts = s.accounts.where((a) => !a.archived || a.id == _accountId || a.id == _toAccountId).toList();
    final cats = _kind == TxnKind.transfer ? <Category>[] : s.categoriesOf(_kind);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? 'عملية جديدة' : 'تعديل العملية'),
        actions: [
          if (widget.existing != null)
            IconButton(tooltip: 'حذف', icon: const Icon(Icons.delete_outline), onPressed: _delete),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<TxnKind>(
            segments: const [
              ButtonSegment(value: TxnKind.expense, label: Text('مصروف'), icon: Icon(Icons.arrow_upward)),
              ButtonSegment(value: TxnKind.income, label: Text('دخل'), icon: Icon(Icons.arrow_downward)),
              ButtonSegment(value: TxnKind.transfer, label: Text('تحويل'), icon: Icon(Icons.swap_horiz)),
            ],
            selected: {_kind},
            onSelectionChanged: (v) => setState(() {
              _kind = v.first;
              _categoryId = null;
              _error = null;
            }),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _amount,
            autofocus: widget.existing == null,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: Theme.of(context).textTheme.headlineMedium,
            decoration: const InputDecoration(labelText: 'المبلغ', suffixText: 'ر.س'),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _accountId,
            decoration: InputDecoration(labelText: _kind == TxnKind.transfer ? 'من حساب' : 'الحساب'),
            items: [for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
            onChanged: (v) => setState(() => _accountId = v),
          ),
          if (_kind == TxnKind.transfer) ...[
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _toAccountId,
              decoration: const InputDecoration(labelText: 'إلى حساب'),
              items: [for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
              onChanged: (v) => setState(() => _toAccountId = v),
            ),
          ],
          if (cats.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('التصنيف', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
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
          const SizedBox(height: 16),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event),
            title: Text(formatShortDate(_date)),
            subtitle: const Text('التاريخ'),
            onTap: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: _date,
                firstDate: DateTime(2000),
                lastDate: DateTime.now().add(const Duration(days: 365)),
              );
              if (d != null) setState(() => _date = d);
            },
          ),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: expenseColor)),
          ],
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
