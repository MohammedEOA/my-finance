import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'pickers.dart';
import 'widgets.dart';

class AccountsScreen extends StatelessWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('الحسابات')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(context, null),
        icon: const Icon(Icons.add),
        label: const Text('حساب جديد'),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          for (final a in s.accounts)
            ListTile(
              leading: CategoryAvatar(icon: accountTypeIcons[a.type]!, color: a.color),
              title: Text(a.name),
              subtitle: Text(a.archived ? '${accountTypeLabels[a.type]} · مؤرشف' : accountTypeLabels[a.type]!),
              trailing: AmountText(s.balanceOf(a.id)),
              onTap: () => _edit(context, a),
            ),
        ],
      ),
    );
  }

  void _edit(BuildContext context, Account? a) => showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (_) => _AccountForm(existing: a),
  );
}

class _AccountForm extends StatefulWidget {
  final Account? existing;
  const _AccountForm({this.existing});

  @override
  State<_AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends State<_AccountForm> {
  late final _name = TextEditingController(text: widget.existing?.name);
  late final _opening = TextEditingController(
    text: widget.existing == null || widget.existing!.openingBalance == 0
        ? ''
        : formatMoney(widget.existing!.openingBalance, withCurrency: false),
  );
  late AccountType _type = widget.existing?.type ?? AccountType.bank;
  late int _color = widget.existing?.color ?? appColors[1];
  late bool _archived = widget.existing?.archived ?? false;
  String? _error;

  Future<void> _save() async {
    final name = _name.text.trim();
    final opening = _opening.text.trim().isEmpty ? 0 : parseMoney(_opening.text);
    if (name.isEmpty || opening == null) {
      setState(() => _error = name.isEmpty ? 'اكتب اسم الحساب' : 'الرصيد الافتتاحي غير صحيح');
      return;
    }
    await context.read<AppState>().saveAccount(
      Account(
        id: widget.existing?.id ?? newId(),
        name: name,
        type: _type,
        openingBalance: opening,
        color: _color,
        archived: _archived,
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    final ok = await context.read<AppState>().deleteAccount(widget.existing!.id);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
    } else {
      setState(() => _error = 'لا يمكن حذف حساب عليه عمليات. يمكنك أرشفته بدلاً من ذلك.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.existing == null ? 'حساب جديد' : 'تعديل الحساب', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'الاسم (مثلاً: الراجحي)'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<AccountType>(
              initialValue: _type,
              decoration: const InputDecoration(labelText: 'النوع'),
              items: [
                for (final t in AccountType.values) DropdownMenuItem(value: t, child: Text(accountTypeLabels[t]!)),
              ],
              onChanged: (v) => setState(() => _type = v!),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _opening,
              onTap: () => cursorToEnd(_opening),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'الرصيد الافتتاحي',
                helperText: 'كم كان في هذا الحساب قبل أن تبدأ التسجيل',
                suffixText: 'ر.س',
              ),
            ),
            const SizedBox(height: 12),
            ColorPicker(value: _color, onChanged: (c) => setState(() => _color = c)),
            if (widget.existing != null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('مؤرشف (إخفاء من الرئيسية)'),
                value: _archived,
                onChanged: (v) => setState(() => _archived = v),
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
                  TextButton.icon(onPressed: _delete, icon: const Icon(Icons.delete_outline), label: const Text('حذف')),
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
