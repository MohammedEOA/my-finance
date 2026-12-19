import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import 'debt_due_date.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'month_lock.dart';
import 'widgets.dart';
import 'unsaved_guard.dart';

class DebtFormScreen extends StatefulWidget {
  final DebtDirection direction;
  final Debt? existing;

  /// Starts as a trust (أمانة).
  final bool trust;

  /// Filled from a bank message (a transfer that came in for someone else).
  final int? amount;
  final DateTime? date;
  final String? accountId;
  const DebtFormScreen({
    super.key,
    required this.direction,
    this.existing,
    this.trust = false,
    this.amount,
    this.date,
    this.accountId,
  });

  @override
  State<DebtFormScreen> createState() => _DebtFormScreenState();
}

class _DebtFormScreenState extends State<DebtFormScreen> {
  late DebtDirection _direction;
  final _person = TextEditingController();
  final _amount = TextEditingController();
  final _count = TextEditingController(text: '6');
  final _note = TextEditingController();
  late DebtMode _mode;
  late DateTime _start;
  DateTime? _due;
  int? _weekday;
  late DateTime _firstInstallment;
  bool _linkAccount = true;
  String? _accountId;

  /// Money kept for someone (أمانة): out of the budget and the reports.
  bool _trust = false;

  /// Paid by bank transfer: its payments start with the transfer fee ticked.
  bool _feeDefault = false;
  String? _error;

  /// The sum of later additions (kept as they are).
  int _added = 0;

  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>();
    final e = widget.existing;
    _direction = e?.direction ?? widget.direction;
    _feeDefault = e != null && context.read<AppState>().feeByDefault(e.id);
    _mode = e?.mode ?? DebtMode.lump;
    _start = e?.startDate ?? widget.date ?? DateTime.now();
    if (e == null && widget.amount != null) _amount.text = formatMoney(widget.amount!, withCurrency: false);
    if (e == null) _accountId = widget.accountId;
    _due = e?.dueDate;
    _weekday = e?.payWeekday;
    _trust = e?.trust ?? widget.trust;
    final now = DateTime.now();
    _firstInstallment = DateTime(now.year, now.month + 1, now.day > 28 ? 28 : now.day);
    if (e != null) {
      _person.text = e.person;
      // With later additions, this form changes only the start; each addition has its own edit.
      _added = s.increasesOf(e).fold<int>(0, (a, t) => a + t.amount);
      _amount.text = formatMoney(e.amount - _added, withCurrency: false);
      _note.text = e.note;
      final schedule = s.scheduleOf(e);
      if (schedule.isNotEmpty) {
        _count.text = '${schedule.length}';
        _firstInstallment = schedule.first.dueDate;
      }
      final opening = s.openingTxnOf(e);
      _linkAccount = opening != null;
      _accountId = opening?.accountId;
    }
  }

  int? get _countValue {
    final n = int.tryParse(_count.text.trim());
    return n == null || n < 1 || n > 360 ? null : n;
  }

  Future<void> _save() async {
    final s = context.read<AppState>();
    final person = _person.text.trim();
    final start = parseMoney(_amount.text);
    final amount = start == null ? null : start + _added;
    final count = _countValue;
    String? error;
    if (person.isEmpty) {
      error = 'اكتب اسم الشخص';
    } else if (amount == null) {
      error = 'اكتب مبلغاً صحيحاً';
    } else if (widget.existing != null && amount < s.paidOf(widget.existing!)) {
      error = 'المبلغ أقل مما سُدد فعلاً (${formatMoney(s.paidOf(widget.existing!))})';
    } else if (_mode == DebtMode.scheduled && count == null) {
      error = 'اكتب عدد الأقساط (من 1 إلى 360)';
    } else if (_linkAccount && _accountId == null) {
      error = 'اختر الحساب';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    if (widget.existing case final existing?) {
      final opening = s.openingTxnOf(existing);
      if (opening != null && !await mayTouch(context, opening)) return;
      if (!mounted) return;
    }
    final startDate = _linkAccount ? await openDateFor(context, [_accountId], _start) : _start;
    if (startDate == null || !mounted) return;
    final debt = Debt(
      id: widget.existing?.id ?? newId(),
      direction: _direction,
      person: person,
      amount: amount!,
      mode: _mode,
      startDate: startDate,
      dueDate: _mode == DebtMode.scheduled ? null : _due,
      note: _note.text.trim(),
      payWeekday: _mode == DebtMode.scheduled ? null : _weekday,
      trust: _direction == DebtDirection.iOwe && _trust,
    );
    final schedule = _mode == DebtMode.scheduled
        ? AppState.buildSchedule(debt.id, amount, count!, _firstInstallment)
        : <Installment>[];
    final old = widget.existing == null ? null : s.debt(widget.existing!.id);
    final clearPlan = old != null &&
        debt.hasFullDueDate &&
        old.plan.isNotEmpty &&
        (old.dueDate != debt.dueDate || !old.hasFullDueDate);
    if (clearPlan && !await confirmReplaceDebtPlan(context, old, debt.dueDate!)) return;
    if (!mounted) return;
    await s.saveDebt(debt, schedule, accountId: _linkAccount ? _accountId : null, clearPlan: clearPlan);
    await s.setFeeByDefault(debt.id, _direction == DebtDirection.iOwe && !_trust && _feeDefault);
    if (mounted) Navigator.of(context).pop(true);
  }

  Future<DateTime?> _pick(DateTime initial) =>
      showDatePicker(context: context, initialDate: initial, firstDate: DateTime(2000), lastDate: DateTime(2100));

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final owed = _direction == DebtDirection.owedToMe;
    final people = {for (final d in s.debts) d.person}.toList();
    final start = parseMoney(_amount.text);
    final amount = start == null ? null : start + _added;
    final count = _countValue;
    final preview = _mode == DebtMode.scheduled && amount != null && count != null
        ? AppState.buildSchedule('', amount, count, _firstInstallment)
        : <Installment>[];

    return UnsavedGuard(
      child: Scaffold(
      appBar: AppBar(title: Text(widget.existing == null ? 'دين جديد' : 'تعديل الدين')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<DebtDirection>(
            segments: const [
              ButtonSegment(value: DebtDirection.owedToMe, label: Text('لي: أقرضت شخصاً')),
              ButtonSegment(value: DebtDirection.iOwe, label: Text('عليّ: اقترضت')),
            ],
            selected: {_direction},
            onSelectionChanged: (v) => setState(() => _direction = v.first),
          ),
          const SizedBox(height: 16),
          Autocomplete<String>(
            initialValue: TextEditingValue(text: _person.text),
            optionsBuilder: (v) => v.text.isEmpty ? const [] : people.where((p) => matchesAr(p, v.text)),
            onSelected: (v) => _person.text = v,
            fieldViewBuilder: (context, controller, focus, _) {
              controller.addListener(() => _person.text = controller.text);
              return TextField(
                controller: controller,
                focusNode: focus,
                decoration: InputDecoration(
                  labelText: owed ? 'اسم المدين (من أخذ المال)' : 'اسم الدائن (من أعطاك المال)',
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _amount,
            onTap: () => cursorToEnd(_amount),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: _added > 0 ? 'مبلغ بداية الدين' : 'المبلغ',
              suffixText: 'ر.س',
              helperText: _added > 0
                  ? 'الإضافات اللاحقة (${formatMoney(_added)}) تبقى كما هي وتُعدّل من سجل الدين. '
                        'الإجمالي: ${formatMoney((parseMoney(_amount.text) ?? 0) + _added)}'
                  : null,
              helperMaxLines: 3,
            ),
            onChanged: (_) => setState(() {}),
          ),
          if (_direction == DebtDirection.iOwe)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.handshake_outlined),
              title: const Text('أمانة'),
              subtitle: const Text('مال لغيري أستلمه وأسلّمه: لا يدخل الميزانية ولا التقارير ولا الزكاة'),
              value: _trust,
              onChanged: (v) => setState(() => _trust = v),
            ),
          if (_direction == DebtDirection.iOwe && !_trust)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.account_balance_outlined),
              title: const Text('أسدده بتحويل بنكي (برسوم)'),
              subtitle: const Text('عند السداد من حساب بنكي تكون رسوم التحويل مختارة، ويمكنك إلغاؤها وقتها'),
              value: _feeDefault,
              onChanged: (v) => setState(() => _feeDefault = v),
            ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event),
            title: Text(formatShortDate(_start)),
            subtitle: Text(_trust ? 'تاريخ الاستلام' : 'تاريخ الدين'),
            onTap: () async {
              final d = await _pick(_start);
              if (d != null) setState(() => _start = withTimeOf(d, _start));
            },
          ),
          TimeTile(value: _start, onChanged: (v) => setState(() => _start = v)),
          const Divider(),
          Text('طريقة السداد', style: Theme.of(context).textTheme.titleSmall),
          RadioGroup<DebtMode>(
            groupValue: _mode,
            onChanged: (v) => setState(() => _mode = v!),
            child: Column(
              children: [
                for (final m in DebtMode.values)
                  RadioListTile<DebtMode>(contentPadding: EdgeInsets.zero, value: m, title: Text(debtModeLabels[m]!)),
              ],
            ),
          ),
          if (_mode != DebtMode.scheduled)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.alarm),
              title: Text(_due == null ? 'بدون موعد محدد' : formatShortDate(_due!)),
              subtitle: Text(
                _trust
                    ? 'موعد التسليم (اختياري، للتذكير)'
                    : _mode == DebtMode.lump
                    ? 'موعد السداد الكامل (يظهر في خطة السداد)'
                    : 'موعد نهائي (اختياري، للتذكير)',
              ),
              trailing: _due == null
                  ? null
                  : IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _due = null)),
              onTap: () async {
                final d = await _pick(_due ?? DateTime.now().add(const Duration(days: 30)));
                if (d != null) setState(() => _due = d);
              },
            ),
          if (_mode != DebtMode.scheduled)
            DropdownButtonFormField<int?>(
              initialValue: _weekday,
              decoration: const InputDecoration(
                labelText: 'يوم السداد كل أسبوع (اختياري)',
                helperText: 'للدين المتغير: يظهر المتبقي كله مستحقاً في هذا اليوم من كل أسبوع',
              ),
              items: [
                const DropdownMenuItem(value: null, child: Text('بدون')),
                for (final e in weekdayNames.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => setState(() => _weekday = v),
            ),
          if (_mode == DebtMode.scheduled) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _count,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'عدد الأقساط الشهرية'),
              onChanged: (_) => setState(() {}),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_repeat),
              title: Text(formatShortDate(_firstInstallment)),
              subtitle: const Text('موعد القسط الأول، والباقي في نفس اليوم من كل شهر'),
              onTap: () async {
                final d = await _pick(_firstInstallment);
                if (d != null) setState(() => _firstInstallment = d);
              },
            ),
            if (preview.isNotEmpty)
              Text(
                preview.length == 1
                    ? 'قسط واحد بقيمة ${formatMoney(preview.first.amount)}'
                    : '${preview.length} أقساط، كل قسط ${formatMoney(preview.first.amount)}'
                          '${preview.last.amount != preview.first.amount ? ' والأخير ${formatMoney(preview.last.amount)}' : ''}'
                          '، آخرها في ${formatShortDate(preview.last.dueDate)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
          const Divider(),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(owed ? 'خرج المبلغ من أحد حساباتي' : 'دخل المبلغ إلى أحد حساباتي'),
            subtitle: const Text('أطفئه لو كان الدين قديماً ولا تريد أن يغيّر الرصيد'),
            value: _linkAccount,
            onChanged: (v) => setState(() => _linkAccount = v),
          ),
          if (_linkAccount)
            DropdownButtonFormField<String>(
              initialValue: _accountId,
              decoration: const InputDecoration(labelText: 'الحساب'),
              items: [for (final a in s.activeAccounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
              onChanged: (v) => setState(() => _accountId = v),
            ),
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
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
