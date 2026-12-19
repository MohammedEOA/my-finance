import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../data/purchases.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'unsaved_guard.dart';

/// «شراء بالتقسيط»: the first installment recorded today, the rest as monthly
/// bills on the same day of each next month.
Future<void> buyInInstallmentsSheet(BuildContext context, WishItem w) =>
    showFormSheet(context: context, isScrollControlled: true, builder: (_) => _InstallmentsSheet(w));

/// The installments of [total] in [count] months. Worked out: the others
/// equal, the halalas left over on the first. With [first] written by hand it
/// stays as written; the others equal and the halalas left over on the last.
(int first, int each, int lastExtra) splitInstallments(int total, int count, {int? first}) {
  if (count <= 1) return (total, 0, 0);
  if (first == null) {
    final each = total ~/ count;
    return (total - each * (count - 1), each, 0);
  }
  final f = first.clamp(0, total);
  final rest = total - f;
  final each = rest ~/ (count - 1);
  return (f, each, rest - each * (count - 1));
}

class _InstallmentsSheet extends StatefulWidget {
  final WishItem w;
  const _InstallmentsSheet(this.w);

  @override
  State<_InstallmentsSheet> createState() => _InstallmentsSheetState();
}

class _InstallmentsSheetState extends State<_InstallmentsSheet> {
  late final _total = TextEditingController(
    text: widget.w.price == null ? '' : formatMoney(widget.w.price!, withCurrency: false, mask: false),
  );
  final _count = TextEditingController(text: '4');
  final _first = TextEditingController();
  bool _firstByHand = false;
  DateTime? _firstDue; // null: a month after today
  String? _accountId;
  String? _categoryId;
  String? _error;

  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>();
    final cats = s.categoriesOf(TxnKind.expense);
    final car = widget.w.category == 'السيارة' ? s.categoryIdNamed(const ['صيانة السيارة', 'السيارة']) : null;
    _categoryId = cats.any((c) => c.id == car) ? car : cats.firstOrNull?.id;
    _refill();
  }

  @override
  void dispose() {
    _total.dispose();
    _count.dispose();
    _first.dispose();
    super.dispose();
  }

  int get _totalV => parseMoney(_total.text) ?? 0;
  int get _countV => int.tryParse(_count.text.trim()) ?? 0;

  (int, int, int) get _split =>
      splitInstallments(_totalV, _countV, first: _firstByHand ? parseMoney(_first.text) : null);

  /// The first installment written again from the total and the count (unless written by hand).
  void _refill() {
    if (_firstByHand) return;
    final (f, _, _) = _split;
    _first.text = f <= 0 ? '' : formatMoney(f, withCurrency: false, mask: false);
  }

  Future<void> _save() async {
    final (first, each, extra) = _split;
    final String? error = switch (()) {
      _ when _totalV <= 0 => 'اكتب السعر الإجمالي',
      _ when _countV < 2 || _countV > 60 => 'عدد الأقساط من 2 إلى 60',
      _ when each <= 0 => 'القسط الأول أكبر من السعر',
      _ when _accountId == null => 'اختر الحساب',
      _ => null,
    };
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    await context.read<AppState>().buyWishInInstallments(
      widget.w,
      first: first,
      each: each,
      count: _countV - 1,
      lastExtra: extra,
      firstDue: _firstDue,
      accountId: _accountId!,
      categoryId: _categoryId,
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final (first, each, extra) = _split;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final probe = Recurring(
      id: '',
      kind: TxnKind.expense,
      amount: 1,
      accountId: '',
      frequency: Frequency.monthly,
      startDate: today,
      nextDate: today,
    );
    final next = _firstDue ?? probe.after(today);
    final series = Recurring(
      id: '',
      kind: TxnKind.expense,
      amount: 1,
      accountId: '',
      frequency: Frequency.monthly,
      startDate: _firstDue == null ? today : next,
      nextDate: next,
    );
    final n = _countV;
    final valid = n >= 2 && n <= 60;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          spacing: 10,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('شراء «${widget.w.name}» بالتقسيط', style: theme.textTheme.titleLarge),
            Text(
              'القسط الأول يُسجَّل مصروفاً اليوم، والباقي فواتير شهرية في نفس اليوم من كل شهر، تظهر في المجدولة والميزانية ويذكّرك بها لتؤكد السداد.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _total,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(_refill),
              decoration: const InputDecoration(labelText: 'السعر الإجمالي', suffixText: 'ر.س'),
            ),
            TextField(
              controller: _count,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(_refill),
              decoration: const InputDecoration(labelText: 'عدد الأقساط (مع الأول)'),
            ),
            TextField(
              controller: _first,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() => _firstByHand = _first.text.trim().isNotEmpty),
              decoration: InputDecoration(
                labelText: 'القسط الأول (اليوم)',
                suffixText: 'ر.س',
                helperText: _firstByHand ? 'كتبته بنفسك، وتُقسم البقية بالتساوي' : 'عدّله إن كان الأول أكبر',
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _accountId,
              decoration: const InputDecoration(labelText: 'من حساب'),
              items: [for (final a in s.activeAccounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
              onChanged: (v) => setState(() => _accountId = v),
            ),
            DropdownButtonFormField<String>(
              initialValue: _categoryId,
              decoration: const InputDecoration(labelText: 'التصنيف'),
              items: [
                for (final c in s.categoriesOf(TxnKind.expense)) DropdownMenuItem(value: c.id, child: Text(c.name)),
              ],
              onChanged: (v) => setState(() => _categoryId = v),
            ),
            const SizedBox(height: 12),
            if (n > 60) Text('عدد الأقساط من 2 إلى 60', style: TextStyle(color: theme.colorScheme.error)),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_repeat),
              title: Text('القسط الثاني ${formatShortDate(next)}'),
              subtitle: Text(
                _firstDue == null ? 'بعد شهر من اليوم، ثم في نفس اليوم كل شهر. اضغط لتغييره' : 'ثم في نفس اليوم كل شهر',
              ),
              onTap: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: next,
                  firstDate: today.add(const Duration(days: 1)),
                  lastDate: DateTime(today.year + 1, today.month, today.day),
                );
                if (d != null) setState(() => _firstDue = d);
              },
            ),
            if (valid && each > 0)
              Text(
                'اليوم ${formatMoney(first)}، ثم ${n - 1} ${n - 1 == 1 ? 'قسط' : 'أقساط'} × ${formatMoney(each)}'
                '${extra > 0 ? ' (الأخير ${formatMoney(each + extra)})' : ''} '
                'من ${formatShortDate(next)} إلى ${formatShortDate(series.lastOf(next, n - 1))}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            if (_error != null) Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            const SizedBox(height: 12),
            FilledButton(onPressed: _save, child: const Text('اشترِ بالتقسيط')),
          ],
        ),
      ),
    );
  }
}
