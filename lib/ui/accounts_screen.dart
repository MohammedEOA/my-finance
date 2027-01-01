import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';

import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'pickers.dart';
import 'tools_screens.dart';
import 'widgets.dart';
import 'unsaved_guard.dart';

class AccountsScreen extends StatelessWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final active = s.accounts.where((a) => !a.archived).toList();
    final total = active.fold<int>(0, (t, a) => t + s.balanceOf(a.id));
    return Scaffold(
      appBar: AppBar(
        title: const Text('الحسابات'),
        actions: [
          IconButton(
            tooltip: tr('مطابقة الحسابات'),
            icon: const Icon(Icons.fact_check_outlined),
            onPressed: () => _reconcile(context, null),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(context, null),
        icon: const Icon(Icons.add),
        label: const Text('حساب جديد'),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          Card(
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            color: theme.colorScheme.primaryContainer,
            child: ListTile(
              title: const Text('مجموع أرصدتك'),
              subtitle: Text(
                s.trustHeld() > 0
                    ? '${active.length} حساب · منه أمانات ${formatMoney(s.trustHeld())}'
                    : '${active.length} حساب',
              ),
              trailing: AmountText(total, style: theme.textTheme.titleLarge),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Text('اضغط على الحساب لتعديله أو مطابقته أو تسوية رصيده.', style: theme.textTheme.bodySmall),
          ),
          for (final a in s.accounts)
            ListTile(
              leading: CategoryAvatar(icon: accountTypeIcons[a.type]!, color: a.color),
              title: Text(a.name),
              subtitle: Text(
                [
                  accountTypeLabels[a.type]!,
                  if (a.archived) 'مؤرشف',
                  if (s.trustHeld(a.id) > 0) 'منه أمانة ${formatMoney(s.trustHeld(a.id))}',
                ].join(' · '),
              ),
              trailing: AmountText(s.balanceOf(a.id)),
              onTap: () => _actions(context, a),
            ),
        ],
      ),
    );
  }

  void _reconcile(BuildContext context, String? id) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReconcileScreen(accountId: id)));

  /// What can be done with one account.
  void _actions(BuildContext context, Account a) => showModalBottomSheet<void>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: CategoryAvatar(icon: accountTypeIcons[a.type]!, color: a.color),
            title: Text(a.name, style: Theme.of(c).textTheme.titleMedium),
            trailing: AmountText(context.read<AppState>().balanceOf(a.id)),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.fact_check_outlined),
            title: Text(a.type == AccountType.cash ? 'مطابقة رصيد الحساب' : 'مطابقة مع كشف البنك'),
            subtitle: Text(
              a.type == AccountType.cash
                  ? 'قارن رصيده بالنقد الذي معك واعثر على العملية الناقصة'
                  : 'قارن رصيده برصيد البنك واعثر على العملية الناقصة',
            ),
            onTap: () {
              Navigator.pop(c);
              _reconcile(context, a.id);
            },
          ),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('تعديل الحساب'),
            subtitle: const Text('الاسم والنوع واللون والرصيد الافتتاحي وتسوية الرصيد والأرشفة'),
            onTap: () {
              Navigator.pop(c);
              _edit(context, a);
            },
          ),
        ],
      ),
    ),
  );

  void _edit(BuildContext context, Account? a) => showFormSheet(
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

  late final bool _used = widget.existing != null && context.read<AppState>().accountUsed(widget.existing!.id);

  Future<void> _adjust() async {
    final s = context.read<AppState>();
    final id = widget.existing!.id;
    final c = TextEditingController(text: formatMoney(s.balanceOf(id), withCurrency: false));
    final v = await showFormDialog<int>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('تسوية الرصيد'),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
          decoration: const InputDecoration(labelText: 'الرصيد الحقيقي الآن', suffixText: 'ر.س'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(d, _signedMoney(c.text)), child: const Text('تسوية')),
        ],
      ),
    );
    if (v == null || !mounted) return;
    final done = await s.adjustBalance(id, v, DateTime.now());
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(done ? 'سُجّلت عملية «تسوية رصيد» بالفرق' : 'الرصيد مطابق، لا حاجة لتسوية')),
      );
    }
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
            if (_used)
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('الرصيد الافتتاحي: ${formatMoney(widget.existing!.openingBalance)}'),
                      Text(
                        'الرصيد الآن: ${formatMoney(context.watch<AppState>().balanceOf(widget.existing!.id))}',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'لا يُعدَّل الرصيد الافتتاحي بعد تسجيل عمليات على الحساب. إن اختلف الرصيد عن الحقيقي '
                        'استخدم «تسوية الرصيد»: يُسجَّل الفرق عملية ظاهرة في السجل، وحذفها يرجعه كما كان.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: TextButton.icon(
                          onPressed: _adjust,
                          icon: const Icon(Icons.balance),
                          label: const Text('تسوية الرصيد'),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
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

/// Money that may be zero or negative (a balance).
int? _signedMoney(String text) {
  var t = text.replaceAll(RegExp('[\u200e\u200f\u061c]'), '').trim();
  final neg = t.startsWith('-') || t.startsWith('−') || t.endsWith('-');
  t = t.replaceAll('-', '').replaceAll('−', '').trim();
  if (RegExp(r'^[0٠.,٫]+$').hasMatch(t)) return 0;
  final v = parseMoney(t);
  return v == null ? null : (neg ? -v : v);
}
