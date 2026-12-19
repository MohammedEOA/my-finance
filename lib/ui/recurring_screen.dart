import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../state/insights.dart';
import '../state/freelance.dart';
import '../util/format.dart';
import 'feedback.dart';
import 'widgets.dart';
import 'unsaved_guard.dart';

class RecurringScreen extends StatelessWidget {
  const RecurringScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('المجدولة والفواتير')),
    body: const RecurringList(),
  );
}

void openRecurringForm(BuildContext context, Recurring? r) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => RecurringForm(existing: r)));

/// The month outlook, then bills (late first, then nearest), then automatic ones.
class RecurringList extends StatelessWidget {
  const RecurringList({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final bills = s.recurring.where((r) => r.confirm && r.active).toList()..sort(AppState.compareBills);
    final others = s.recurring.where((r) => !r.confirm || !r.active).toList()
      ..sort((a, b) => a.active != b.active ? (a.active ? -1 : 1) : a.nextDate.compareTo(b.nextDate));
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
      children: [
        if (s.recurring.isNotEmpty) const MonthOutlookCard(),
        const SizedBox(height: 4),
        OutlinedButton.icon(
          onPressed: () => openRecurringForm(context, null),
          icon: const Icon(Icons.add),
          label: const Text('إضافة فاتورة أو عملية مجدولة'),
        ),
        const SizedBox(height: 12),
        if (s.recurring.isEmpty)
          const EmptyHint(
            icon: Icons.event_repeat,
            text: 'مثل الإيجار والفواتير والاشتراكات، أو مشتريات لمرة واحدة بموعد لاحق: تُذكَّر بها في موعدها وتضغط «تم السداد».',
          ),
        for (final r in bills) BillTile(r, onEdit: () => openRecurringForm(context, r)),
        if (others.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('تُسجَّل تلقائياً', style: Theme.of(context).textTheme.titleSmall),
        ],
        for (final r in others)
          Card(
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
                    r.active
                        ? '${r.frequencyLabel} · القادم ${formatShortDate(r.nextDate)}${s.billWaitsSalary(r)
                                  ? ' · بانتظار الراتب'
                                  : s.billAfterSalary(r)
                                  ? ' · بعد الراتب'
                                  : ''}'
                              '${r.kind == TxnKind.expense && r.frequency != Frequency.yearly ? '\nفي السنة ${formatMoney(s.yearlyCost(r))}' : ''}'
                              '${r.timesLeft != null ? ' · متبقي ${r.timesLeft} من المرات' : ''}'
                        : '${r.frequencyLabel} · ${r.endDate != null && r.nextDate.isAfter(r.endDate!) ? 'انتهت' : 'موقوف'}',
                  ),
                  trailing: AmountText(r.amount, kind: r.kind),
                  onTap: () => openRecurringForm(context, r),
                ),
                if (r.confirm && r.fromCategory) _BillExtraActions(bill: r),
              ],
            ),
          ),
      ],
    );
  }
}

/// "After this month's commitments, this is what you'll have left."
class MonthOutlookCard extends StatelessWidget {
  const MonthOutlookCard({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final o = s.monthOutlook();
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('بقية ${formatMonth(DateTime.now())}', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            Row(
              children: [
                const Expanded(child: Text('رصيدك الآن')),
                AmountText(s.totalBalance),
              ],
            ),
            if (o.billsOut > 0)
              Row(
                children: [
                  const Expanded(child: Text('فواتير متبقية (مع المتأخرات)')),
                  AmountText(o.billsOut, kind: TxnKind.expense),
                ],
              ),
            if (o.dueOut > 0)
              Row(
                children: [
                  const Expanded(child: Text('عمليات متكررة قادمة')),
                  AmountText(o.dueOut, kind: TxnKind.expense),
                ],
              ),
            if (o.freelanceOut != 0)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      o.freelanceOut > 0
                          ? 'مستحق لـ${s.freelanceWeekly} (العمل الحر)'
                          : 'لك عند ${s.freelanceWeekly} (العمل الحر)',
                    ),
                  ),
                  AmountText(o.freelanceOut.abs(), kind: o.freelanceOut > 0 ? TxnKind.expense : TxnKind.income),
                ],
              ),
            if (o.debtsOut > 0)
              Row(
                children: [
                  const Expanded(child: Text('ديون عليك مستحقة هذا الشهر')),
                  AmountText(o.debtsOut, kind: TxnKind.expense),
                ],
              ),
            if (o.debtsIn > 0)
              Row(
                children: [
                  const Expanded(child: Text('ديون لك مستحقة هذا الشهر')),
                  AmountText(o.debtsIn, kind: TxnKind.income),
                ],
              ),
            if (o.dueIn > 0)
              Row(
                children: [
                  const Expanded(child: Text('دخل متوقع')),
                  AmountText(o.dueIn, kind: TxnKind.income),
                ],
              ),
            const Divider(),
            Row(
              children: [
                Expanded(child: Text('يتبقى معك بعد سدادها', style: theme.textTheme.titleMedium)),
                AmountText(
                  o.balanceAfter,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: o.balanceAfter > 0 ? incomeColor : (o.balanceAfter < 0 ? expenseColor : null),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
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
  final _times = TextEditingController();
  final _days = TextEditingController();
  String? _categoryId, _accountId, _toAccountId;
  late Frequency _frequency;

  /// One time only, on [_start] (a purchase scheduled for later).
  late bool _once;
  late DateTime _start;
  late bool _active;
  late bool _confirm;
  late bool _fromCategory;
  late bool _afterSalary;

  /// Paid by bank transfer: its payment starts with the transfer fee ticked.
  bool _feeDefault = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _feeDefault = e != null && context.read<AppState>().feeByDefault(e.id);
    _kind = e?.kind ?? TxnKind.expense;
    _frequency = e?.frequency ?? Frequency.monthly;
    _days.text = e?.frequency == Frequency.days ? '${e!.everyDays}' : '';
    _once = e?.once ?? false;
    _start = e?.nextDate ?? DateTime.now();
    _active = e?.active ?? true;
    _confirm = e?.confirm ?? true;
    _fromCategory = e?.fromCategory ?? false;
    _afterSalary = e != null && context.read<AppState>().billAfterSalary(e);
    _categoryId = e?.categoryId;
    _accountId = e?.accountId;
    _toAccountId = e?.toAccountId;
    if (e != null) {
      _amount.text = formatMoney(e.amount, withCurrency: false);
      _note.text = e.note;
      _times.text = e.once ? '' : e.timesLeft?.toString() ?? '';
    }
    _initial = _snapshot;
  }

  late String _initial;
  String get _snapshot =>
      '$_kind|${_amount.text}|${_note.text}|$_categoryId|$_accountId|$_toAccountId|$_frequency|${_days.text}|$_once|${dayString(_start)}|$_active|$_confirm|$_fromCategory|$_afterSalary|${_times.text}';
  bool get _dirty => widget.existing == null
      ? _amount.text.trim().isNotEmpty || _note.text.trim().isNotEmpty || _times.text.trim().isNotEmpty
      : _snapshot != _initial;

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
    var r = Recurring(
      id: e?.id ?? newId(),
      kind: _kind,
      amount: amount!,
      accountId: _accountId!,
      toAccountId: _kind == TxnKind.transfer ? _toAccountId : null,
      categoryId: _kind == TxnKind.transfer ? null : _categoryId,
      note: _note.text.trim(),
      frequency: _frequency,
      everyDays: int.tryParse(_days.text.trim()) ?? 1,
      startDate: _once ? _start : e?.startDate ?? _start,
      nextDate: _start,
      active: _active,
      confirm: _confirm,
      fromCategory: _confirm && _kind == TxnKind.expense && _fromCategory,
      snoozeDate: e != null && dayString(e.nextDate) == dayString(_start) ? e.snoozeDate : null,
      // Paid in parts belongs to its date: a new date starts with nothing paid.
      partial: e != null && dayString(e.nextDate) == dayString(_start) ? e.partial : 0,
      arrears: e?.arrears ?? 0,
    );
    await context.read<AppState>().setFeeByDefault(r.id, _kind == TxnKind.expense && _confirm && _feeDefault);
    if (!mounted) return;
    if (_once) {
      r = r.copyWith(endDate: _start);
      await context.read<AppState>().saveRecurring(r);
      if (!mounted) return;
      await _saveAfterSalary(r);
      if (mounted) Navigator.pop(context);
      return;
    }
    if (_confirm && (e == null || dayString(e.nextDate) != dayString(_start))) {
      // A date in the past means "the latest due date": older ones aren't counted as arrears.
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      var guard = 0;
      while (!r.after(r.nextDate).isAfter(today) && guard++ < 1000) {
        r = r.copyWith(nextDate: r.after(r.nextDate));
      }
    }
    final times = int.tryParse(_times.text.trim());
    r = times != null && times > 0 ? r.copyWith(endDate: r.lastOf(r.nextDate, times)) : r.copyWith(clearEnd: true);
    await context.read<AppState>().saveRecurring(r);
    if (!mounted) return;
    await _saveAfterSalary(r);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _saveAfterSalary(Recurring r) {
    final s = context.read<AppState>();
    final on = r.confirm && r.kind != TxnKind.income && _afterSalary;
    return on == s.billAfterSalary(r) ? Future.value() : s.setBillAfterSalary(r.id, on);
  }

  String _timesHint() {
    final n = int.tryParse(_times.text.trim());
    if (n == null || n <= 0) return 'اتركه فارغاً ليتكرر بلا نهاية';
    final probe = Recurring(
      id: '',
      kind: _kind,
      amount: 1,
      accountId: '',
      frequency: _frequency,
      everyDays: int.tryParse(_days.text.trim()) ?? 1,
      startDate: widget.existing?.startDate ?? _start,
      nextDate: _start,
    );
    return 'آخر مرة تقريباً: ${formatShortDate(probe.lastOf(_start, n))}';
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final cats = _kind == TxnKind.transfer ? <Category>[] : s.categoriesOf(_kind);
    final today = DateTime.now();
    final startsPast = _start.isBefore(DateTime(today.year, today.month, today.day));
    return PopScope(
      // Decided at the moment of leaving, so every edit counts (not only ones that rebuilt the screen).
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (!_dirty) {
          Navigator.of(context).pop();
          return;
        }
        final choice = await askUnsaved(context);
        if (!context.mounted) return;
        if (choice == UnsavedChoice.save) await _save();
        if (choice == UnsavedChoice.discard && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            _once
                ? (widget.existing == null ? 'عملية مجدولة لمرة واحدة' : 'تعديل العملية المجدولة')
                : widget.existing == null
                ? 'عملية متكررة جديدة'
                : 'تعديل العملية المتكررة',
          ),
          actions: [
            if (widget.existing != null)
              IconButton(
                tooltip: tr('حذف'),
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  final s = context.read<AppState>();
                  final id = widget.existing!.id;
                  await s.deleteRecurring(id);
                  showUndo('حُذفت العملية المتكررة', () => s.restoreRow('recurring', id));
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
              onTap: () => cursorToEnd(_amount),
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
            DropdownButtonFormField<Frequency?>(
              initialValue: _once ? null : _frequency,
              decoration: const InputDecoration(labelText: 'التكرار'),
              items: [
                for (final f in Frequency.values) DropdownMenuItem(value: f, child: Text(frequencyLabels[f]!)),
                const DropdownMenuItem(value: null, child: Text('مرة واحدة (مجدولة لاحقاً)')),
              ],
              onChanged: (v) => setState(() {
                _once = v == null;
                if (v != null) _frequency = v;
                if (_once) _confirm = true;
              }),
            ),
            if (!_once && _frequency == Frequency.days) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _days,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'كل كم يوم؟',
                  suffixText: 'يوم',
                  helperText: (int.tryParse(_days.text.trim()) ?? 0) > 0
                      ? everyDaysLabel(int.parse(_days.text.trim()))
                      : null,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ],
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event),
              title: Text(formatShortDate(_start)),
              subtitle: Text(
                _once
                    ? 'موعدها'
                    : widget.existing == null
                    ? 'تاريخ أول مرة'
                    : 'الموعد القادم',
              ),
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
            if (!_once)
              TextField(
                controller: _times,
                onTap: () => cursorToEnd(_times),
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: widget.existing == null ? 'عدد المرات (اختياري)' : 'المرات المتبقية مع القادمة (اختياري)',
                  helperText: _timesHint(),
                  suffixText: 'مرة',
                ),
              ),
            if (_once)
              Text(
                'يصلك تذكير في موعدها مثل الفواتير، وتضغط «تم السداد» حين تشتريها أو تؤجّلها.',
                style: Theme.of(context).textTheme.bodySmall,
              )
            else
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
            if (!_once && _confirm && _kind == TxnKind.expense)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('مصروفات هذا التصنيف تُحسب سداداً لها'),
                subtitle: const Text('كل مصروف تسجّله في نفس التصنيف من موعدها حتى الموعد التالي يُخصم منها تلقائياً'),
                value: _fromCategory,
                onChanged: (v) => setState(() => _fromCategory = v),
              ),
            if (_confirm && _kind == TxnKind.expense)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('أسددها بتحويل بنكي (برسوم)'),
                subtitle: const Text('عند «تم السداد» من حساب بنكي تكون رسوم التحويل مختارة، ويمكنك إلغاؤها وقتها'),
                value: _feeDefault,
                onChanged: (v) => setState(() => _feeDefault = v),
              ),
            if (_confirm && _kind != TxnKind.income)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('أسددها من الراتب'),
                subtitle: const Text(
                  'لا يصلك تذكير بها حتى تسجّل راتب شهرها، وإن تأخر سدادها يعود تذكيرها مع راتب لاحق',
                ),
                value: _afterSalary,
                onChanged: (v) => setState(() => _afterSalary = v),
              ),
            if (!_once && startsPast && _confirm)
              Text(
                'التاريخ في الماضي: يُعتبر آخر موعد فائت هو المستحق الآن، دون احتساب ما قبله.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            if (!_once && startsPast && !_confirm)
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
      ),
    );
  }
}

String billName(AppState s, Recurring r) => r.note.isNotEmpty
    ? r.note
    : r.kind == TxnKind.transfer
    ? 'تحويل'
    : s.category(r.categoryId)?.name ?? '';

class _BillExtraActions extends StatelessWidget {
  final Recurring bill;
  const _BillExtraActions({required this.bill});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final r = bill;
    return Column(
      children: [
        for (final previous in [true, false])
          if ((previous ? s.billPrevExtra(r) : s.billExtra(r)) > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(40)),
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  showDragHandle: true,
                  builder: (_) => ChangeNotifierProvider.value(
                    value: context.read<AppState>(),
                    child: _ExtraSheet(bill: r, previous: previous),
                  ),
                ),
                icon: const Icon(Icons.call_split, size: 18),
                label: Text(
                  previous
                      ? 'زيادة المرة السابقة (${formatMoney(s.billPrevExtra(r))}): ماذا أفعل بها؟'
                      : 'ماذا أفعل بالزيادة (${formatMoney(s.billExtra(r))})؟',
                ),
              ),
            ),
      ],
    );
  }
}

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
    // Paid in full through its category: not late, whatever the date.
    final done = s.billLeft(r) == 0 && r.arrears == 0;
    final late = r.dueDate.isBefore(today) && !done;
    final isToday = dayString(r.dueDate) == dayString(today);
    final when = late
        ? 'متأخرة منذ ${formatShortDate(r.dueDate)}'
        : isToday
        ? 'اليوم'
        : formatShortDate(r.dueDate);
    final income = r.kind == TxnKind.income;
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
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${r.frequencyLabel} · $when${r.snoozeDate != null ? ' (مؤجلة)' : ''}${s.billWaitsSalary(r)
                      ? ' · بانتظار الراتب'
                      : s.billAfterSalary(r)
                      ? ' · بعد الراتب'
                      : ''}'
                  '${r.timesLeft == 1
                      ? ' · الأخيرة'
                      : r.timesLeft != null
                      ? ' · متبقي ${r.timesLeft}'
                      : ''}',
                  style: late ? const TextStyle(color: expenseColor) : null,
                ),
                if (r.amount - s.billLeft(r) > 0 && s.billLeft(r) > 0)
                  Text('دُفع ${formatMoney(r.amount - s.billLeft(r))} · الباقي ${formatMoney(s.billLeft(r))}'),
                if (s.billLeft(r) == 0 && r.arrears == 0)
                  const Text(
                    'اكتمل المبلغ ✓',
                    style: TextStyle(color: incomeColor, fontWeight: FontWeight.w600),
                  ),
                if (s.billExtra(r) > 0)
                  Text(
                    'زيادة على المبلغ: ${formatMoney(s.billExtra(r))}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                if (r.arrears > 0)
                  Text(
                    'متأخرات سابقة: ${formatMoney(r.arrears)}',
                    style: const TextStyle(color: expenseColor, fontWeight: FontWeight.bold),
                  ),
              ],
            ),
            trailing: s.billLeft(r) == 0
                ? const Icon(Icons.check_circle, color: incomeColor)
                : AmountText(s.billLeft(r), kind: r.kind),
            onTap: onEdit,
          ),
          _BillExtraActions(bill: r),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => _pay(context, r, _PayMode.full),
                    icon: const Icon(Icons.check),
                    label: Text(income ? 'تم الاستلام' : 'تم السداد'),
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
                    switch (v) {
                      case 'skip':
                        await context.read<AppState>().skipBill(r);
                      case 'partial':
                        await _pay(context, r, _PayMode.partial);
                      case 'arrears':
                        await _pay(context, r, _PayMode.arrears);
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'skip', child: Text('تخطّي هذه المرة')),
                    PopupMenuItem(value: 'partial', child: Text(income ? 'استلام جزئي' : 'سداد جزئي')),
                    if (r.arrears > 0) const PopupMenuItem(value: 'arrears', child: Text('سداد المتأخرات')),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pay(BuildContext context, Recurring r, _PayMode mode) async {
    final s = context.read<AppState>();
    if (mode == _PayMode.full && s.billLeft(r) == 0) {
      // Already paid in full by the category's expenses: just move to the next time.
      final messenger = ScaffoldMessenger.of(context);
      await s.markBillPaid(r, amount: 0);
      messenger.showSnackBar(SnackBar(content: Text('تم. الموعد القادم ${formatShortDate(r.after(r.nextDate))}')));
      return;
    }
    final suggested = switch (mode) {
      _PayMode.full => s.billLeft(r),
      _PayMode.partial => 0,
      _PayMode.arrears => r.arrears,
    };
    final title = switch (mode) {
      _PayMode.full => billName(s, r),
      _PayMode.partial => 'دفعة جزئية: ${billName(s, r)}',
      _PayMode.arrears => 'سداد متأخرات: ${billName(s, r)}',
    };
    final amount = TextEditingController(text: suggested > 0 ? formatMoney(suggested, withCurrency: false) : '');
    var accountId = s.account(r.accountId) != null ? r.accountId : s.activeAccounts.firstOrNull?.id;
    var date = DateTime.now();
    var fee = s.feeByDefault(r.id);
    final ok = await showFormDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (mode == _PayMode.partial)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text('المطلوب ${formatMoney(s.billLeft(r))}. ما لم يُدفع حتى الموعد القادم يُحسب متأخرات.'),
                  ),
                TextField(
                  controller: amount,
                  autofocus: mode == _PayMode.partial,
                  onTap: () => cursorToEnd(amount),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'المبلغ المدفوع', suffixText: 'ر.س'),
                  onChanged: (_) => set(() {}),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: accountId,
                  decoration: const InputDecoration(labelText: 'الحساب'),
                  items: [for (final a in s.activeAccounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
                  onChanged: (v) => set(() => accountId = v),
                ),
                if (r.kind == TxnKind.expense && s.sendFeeFor(accountId, 1) != null) ...[
                  const SizedBox(height: 8),
                  FeeChip(
                    fee: s.sendFeeFor(accountId, parseMoney(amount.text) ?? 0),
                    selected: fee,
                    onChanged: (v) => set(() => fee = v),
                  ),
                ],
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
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('تسجيل')),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    final zero = mode == _PayMode.full && RegExp(r'^\s*[0٠]+([.,٫][0٠]*)?\s*$').hasMatch(amount.text);
    final value = zero ? 0 : parseMoney(amount.text);
    if (value == null || accountId == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اكتب مبلغاً صحيحاً واختر الحساب')));
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final withFee = r.kind == TxnKind.expense && fee && s.sendFeeFor(accountId, 1) != null;
    switch (mode) {
      case _PayMode.full:
        await s.markBillPaid(r, amount: value, paidOn: date, accountId: accountId, fee: withFee);
        messenger.showSnackBar(
          SnackBar(content: Text('تم التسجيل. الموعد القادم ${formatShortDate(r.after(r.nextDate))}')),
        );
      case _PayMode.partial:
        await s.payBillPartly(r, value, paidOn: date, accountId: accountId, fee: withFee);
        final left = s.billLeft(r) - value;
        messenger.showSnackBar(
          SnackBar(content: Text(left > 0 ? 'تم. الباقي ${formatMoney(left)}' : 'تم سداد المبلغ كاملاً')),
        );
      case _PayMode.arrears:
        await s.payBillArrears(r, value, paidOn: date, accountId: accountId, fee: withFee);
        final left = r.arrears - value;
        messenger.showSnackBar(
          SnackBar(content: Text(left > 0 ? 'تم. المتأخرات الباقية ${formatMoney(left)}' : 'سُدّدت المتأخرات')),
        );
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

enum _PayMode { full, partial, arrears }

/// A bill paid through its category got more than it needed: the extra goes
/// to its next time, to a debt, or is left, or is split between them.
class _ExtraSheet extends StatefulWidget {
  final Recurring bill;

  /// The extra of the time before the current one (its «next time» is now).
  final bool previous;
  const _ExtraSheet({required this.bill, this.previous = false});

  @override
  State<_ExtraSheet> createState() => _ExtraSheetState();
}

class _ExtraSheetState extends State<_ExtraSheet> {
  int _next = 0, _debt = 0;
  String? _debtId;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final r = widget.bill;
    final extra = widget.previous ? s.billPrevExtra(r) : s.billExtra(r);
    final carryTo = widget.previous ? r.nextDate : r.after(r.nextDate);
    final canCarry = r.endDate == null || !carryTo.isAfter(r.endDate!);
    final ignore = (extra - _next - _debt).clamp(0, extra);
    final over = _next + _debt > extra;
    final debts = s.debts.where((d) => s.remainingOf(d) > 0).toList();
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Text('الزيادة على ${billName(s, r)}: ${formatMoney(extra)}', style: Theme.of(context).textTheme.titleMedium),
          const Text('قسّمها كما تريد، وما يتبقى يُترك (لا يُحسب لشيء).'),
          if (canCarry)
            MoneyInput(
              label: widget.previous ? 'تُحسب من هذه المرة' : 'تُحسب من المرة القادمة',
              onChanged: (v) => setState(() => _next = v),
            ),
          if (debts.isNotEmpty) ...[
            DropdownButtonFormField<String>(
              initialValue: _debtId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'سداد لدين', isDense: true),
              items: [
                for (final d in debts)
                  DropdownMenuItem(
                    value: d.id,
                    child: Text(
                      '${d.person} · الباقي ${formatMoney(s.remainingOf(d))}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _debtId = v),
            ),
            if (_debtId != null) MoneyInput(label: 'المبلغ للدين', onChanged: (v) => setState(() => _debt = v)),
          ],
          Text(
            over ? 'المجموع أكبر من الزيادة' : 'يُترك: ${formatMoney(ignore)}',
            style: TextStyle(color: over ? Theme.of(context).colorScheme.error : null),
          ),
          FilledButton(
            onPressed: over
                ? null
                : () async {
                    await s.settleBillExtra(
                      r,
                      next: _next,
                      toDebt: _debtId == null ? 0 : _debt,
                      debtId: _debtId,
                      ignore: ignore,
                      previous: widget.previous,
                    );
                    if (context.mounted) Navigator.pop(context);
                  },
            child: const Text('تم'),
          ),
        ],
      ),
    );
  }
}

/// An amount typed in riyals, handed out in halalas (0 when empty).
class MoneyInput extends StatelessWidget {
  final String label;
  final ValueChanged<int> onChanged;
  const MoneyInput({super.key, required this.label, required this.onChanged});

  @override
  Widget build(BuildContext context) => TextField(
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(labelText: label, suffixText: 'ر.س', isDense: true),
    onChanged: (v) => onChanged(parseMoney(v) ?? 0),
  );
}
