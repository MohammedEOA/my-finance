import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../state/freelance.dart';
import '../util/format.dart';
import '../util/error_log.dart';
import 'debt_form_screen.dart';
import 'debt_due_date.dart';
import 'feedback.dart';
import 'month_lock.dart';
import 'purchases_common.dart' show askExpense;
import 'widgets.dart';
import 'unsaved_guard.dart';

class DebtDetailScreen extends StatelessWidget {
  final String debtId;
  const DebtDetailScreen({super.key, required this.debtId});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final d = s.debt(debtId);
    if (d == null) return const Scaffold(body: SizedBox());
    final theme = Theme.of(context);
    final paid = s.paidOf(d);
    final remaining = s.remainingOf(d);
    final payments = s.paymentsOf(d);
    final opening = s.openingTxnOf(d);
    final increases = s.increasesOf(d);
    // The freelance debt grows with every trip: its logs start with the last two weeks.
    final weekly = [?opening, ...increases].any((t) => t.id.contains('-fl'));
    final schedule = s.scheduleOf(d);
    final coverage = s.installmentCoverage(d);
    final today = DateTime.now();
    final todayDate = DateTime(today.year, today.month, today.day);
    final owed = d.direction == DebtDirection.owedToMe;

    return Scaffold(
      appBar: AppBar(
        title: Text(d.person),
        actions: [
          IconButton(
            tooltip: tr('تعديل'),
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => DebtFormScreen(direction: d.direction, existing: d),
              ),
            ),
          ),
          IconButton(
            tooltip: tr('حذف'),
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('حذف الدين؟'),
                  content: const Text('سيُحذف الدين وكل الدفعات المسجلة عليه، وتعود أرصدة الحسابات كما كانت قبله.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
                    FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حذف')),
                  ],
                ),
              );
              if (ok != true || !context.mounted) return;
              for (final t in s.txnsOfDebt(d.id)) {
                if (!await mayTouch(context, t) || !context.mounted) return;
              }
              await s.deleteDebt(d.id);
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
        ],
      ),
      floatingActionButton: remaining == 0
          ? null
          : FloatingActionButton.extended(
              heroTag: 'pay',
              onPressed: () => showPaymentSheet(context, d),
              icon: const Icon(Icons.payments_outlined),
              label: Text(owed ? 'تسجيل تحصيل' : 'تسجيل سداد'),
            ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
        children: [
          Card(
            color: theme.colorScheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(owed ? 'المتبقي لك عند ${d.person}' : 'المتبقي عليك لـ ${d.person}'),
                  AmountText(remaining, style: theme.textTheme.headlineMedium),
                  const SizedBox(height: 12),
                  LinearProgressIndicator(value: paid / d.amount, borderRadius: BorderRadius.circular(4)),
                  const SizedBox(height: 8),
                  Text('المبلغ الأصلي ${formatMoney(d.amount)} · المسدد ${formatMoney(paid)}'),
                ],
              ),
            ),
          ),
          if (s.debtsWith(d.person, d.direction).length > 1)
            Card(
              child: ListTile(
                leading: const Icon(Icons.call_split),
                title: Text('${owed ? 'تحصيل' : 'سداد'} مجمّع لكل ديون ${d.person}'),
                subtitle: Text(
                  '${s.debtsWith(d.person, d.direction).length} ديون · المتبقي '
                  '${formatMoney(s.debtsWith(d.person, d.direction).fold(0, (t, x) => t + s.remainingOf(x)))}'
                  '\nمبلغ واحد يتوزع على الأقرب استحقاقاً',
                ),
                onTap: () => _payPerson(context, d),
              ),
            ),
          ListTile(leading: const Icon(Icons.rule), title: Text(debtModeLabels[d.mode]!)),
          ListTile(leading: const Icon(Icons.event), title: Text('بدأ في ${formatShortDate(d.startDate)}')),
          if (d.payWeekday != null && d.mode != DebtMode.scheduled)
            ListTile(
              leading: const Icon(Icons.event_repeat),
              title: Text('يُسدَّد كل ${weekdayNames[d.payWeekday]}'),
              subtitle: s.nextDue(d) == null ? null : Text('القادم ${formatShortDate(s.nextDue(d)!.$1)}'),
            ),
          if (d.dueDate != null && d.mode != DebtMode.scheduled)
            ListTile(
              leading: const Icon(Icons.alarm),
              title: Text('موعد السداد ${formatShortDate(d.dueDate!)}'),
              trailing: d.hasFullDueDate && remaining > 0
                  ? IconButton(
                      tooltip: tr('تعديل الموعد'),
                      onPressed: () => editFullDebtDueDate(context, d),
                      icon: const Icon(Icons.edit_calendar_outlined),
                    )
                  : null,
            ),
          if (opening != null)
            ListTile(
              leading: const Icon(Icons.account_balance_wallet_outlined),
              title: Text(
                owed
                    ? 'خرج المبلغ من ${s.account(opening.accountId)?.name ?? ''}'
                    : 'دخل المبلغ إلى ${s.account(opening.accountId)?.name ?? ''}',
              ),
            ),
          if (d.note.isNotEmpty) ListTile(leading: const Icon(Icons.notes), title: Text(d.note)),
          if (schedule.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('جدول الأقساط', style: theme.textTheme.titleMedium),
            Card(
              child: Column(
                children: [
                  for (final i in schedule)
                    Builder(
                      builder: (_) {
                        final covered = coverage[i.id] ?? 0;
                        final done = covered >= i.amount;
                        final late = !done && i.dueDate.isBefore(todayDate);
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor: done
                                ? incomeColor.withValues(alpha: 0.15)
                                : late
                                ? expenseColor.withValues(alpha: 0.15)
                                : null,
                            child: done
                                ? const Icon(Icons.check, color: incomeColor)
                                : Text('${i.seq}', style: TextStyle(color: late ? expenseColor : null)),
                          ),
                          title: Text(formatShortDate(i.dueDate)),
                          subtitle: Text(
                            done
                                ? 'مسدد'
                                : covered > 0
                                ? 'مسدد جزئياً: ${formatMoney(covered)}'
                                : late
                                ? 'متأخر'
                                : 'لم يُسدد',
                          ),
                          trailing: AmountText(i.amount),
                        );
                      },
                    ),
                ],
              ),
            ),
          ],
          if (increases.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('سجل الدين', style: theme.textTheme.titleMedium),
            _LogCard(
              txns: [?opening, ...increases],
              weekly: weekly,
              row: (t) => t.id == opening?.id ? _openingRow(context, d, t) : _increaseRow(context, d, t),
              footer: ListTile(
                title: const Text('الإجمالي'),
                trailing: Text(formatMoney(d.amount), style: theme.textTheme.titleMedium),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text('الدفعات', style: theme.textTheme.titleMedium),
          if (payments.isEmpty)
            const EmptyHint(icon: Icons.payments_outlined, text: 'لم تُسجل أي دفعة بعد')
          else
            _LogCard(
              txns: payments,
              weekly: weekly,
              row: (t) => _paymentRow(context, d, t),
            ),
        ],
      ),
    );
  }

  Widget _openingRow(BuildContext context, Debt d, Txn t) => ListTile(
    leading: const Icon(Icons.flag_outlined),
    title: Text(formatShortDate(t.date)),
    subtitle: Text(t.note.isEmpty ? 'بداية الدين' : t.note),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('+${formatMoney(t.amount)}'),
        if (!t.id.contains('-fl'))
          IconButton(
            tooltip: tr('تعديل بداية الدين'),
            icon: const Icon(Icons.edit_outlined, size: 18),
            onPressed: () => showPaymentSheet(context, d, entry: t),
          ),
      ],
    ),
  );

  Widget _increaseRow(BuildContext context, Debt d, Txn t) {
    final s = context.read<AppState>();
    return ListTile(
      leading: const Icon(Icons.add_circle_outline),
      title: Text(formatShortDate(t.date)),
      subtitle: Text([s.account(t.accountId)?.name ?? '', if (t.note.isNotEmpty) t.note].join(' · ')),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('+${formatMoney(t.amount)}'),
          // Freelance parts are changed from the freelance screen.
          if (!t.id.contains('-fl')) ...[
            IconButton(
              tooltip: tr('تعديل هذه الإضافة'),
              icon: const Icon(Icons.edit_outlined, size: 18),
              onPressed: () => showPaymentSheet(context, d, entry: t),
            ),
            IconButton(
              tooltip: tr('حذف هذه الإضافة'),
              icon: const Icon(Icons.close, size: 18),
              onPressed: () => s.removeDebtIncrease(d, t),
            ),
          ],
        ],
      ),
    );
  }

  Widget _paymentRow(BuildContext context, Debt d, Txn t) {
    final s = context.read<AppState>();
    return ListTile(
      leading: const Icon(Icons.payments_outlined),
      title: Row(
        children: [
          Text(formatShortDate(t.date)),
          if (s.feeOf(t.id) case final fee?) ...[const SizedBox(width: 6), FeeBadge(fee)],
        ],
      ),
      subtitle: Text([s.account(t.accountId)?.name ?? '', if (t.note.isNotEmpty) t.note].join(' · ')),
      onTap: () => showPaymentSheet(context, d, payment: t),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AmountText(t.amount),
          IconButton(
            tooltip: tr('تعديل الدفعة'),
            icon: const Icon(Icons.edit_outlined, size: 18),
            onPressed: () => showPaymentSheet(context, d, payment: t),
          ),
          IconButton(
            tooltip: tr('حذف الدفعة'),
            icon: const Icon(Icons.close, size: 18),
            onPressed: () async {
              if (await mayTouch(context, t) && context.mounted) await s.deleteTxn(t.id);
            },
          ),
        ],
      ),
    );
  }
}

/// A debt's additions or payments. With [weekly] (the freelance debt) the
/// latest come first and only this freelance week and the one before it show,
/// or the latest few when those are empty; the rest is behind «إظهار المزيد».
class _LogCard extends StatefulWidget {
  final List<Txn> txns;
  final bool weekly;
  final Widget Function(Txn) row;
  final Widget? footer;
  const _LogCard({required this.txns, required this.weekly, required this.row, this.footer});

  @override
  State<_LogCard> createState() => _LogCardState();
}

class _LogCardState extends State<_LogCard> {
  bool _all = false;

  /// The latest first; of the same time, the one recorded last.
  static int _latest(Txn a, Txn b) {
    final c = b.date.compareTo(a.date);
    return c != 0 ? c : (b.createdAt ?? b.date).compareTo(a.createdAt ?? a.date);
  }

  List<Txn> _recent(List<Txn> txns) {
    if (!widget.weekly) return txns;
    final week = freelanceWeekOf(freelanceWorkDay(DateTime.now()));
    final from = DateTime(week.year, week.month, week.day - 7);
    final recent = txns.where((t) => !freelanceWeekOf(t.date).isBefore(from)).toList();
    return recent.isEmpty ? txns.take(3).toList() : recent;
  }

  @override
  Widget build(BuildContext context) {
    final txns = widget.weekly ? ([...widget.txns]..sort(_latest)) : widget.txns;
    final recent = _recent(txns);
    final hidden = txns.length - recent.length;
    return Card(
      child: Column(
        children: [
          for (final t in _all ? txns : recent) widget.row(t),
          if (hidden > 0)
            TextButton.icon(
              onPressed: () => setState(() => _all = !_all),
              icon: Icon(_all ? Icons.expand_less : Icons.expand_more),
              label: Text(_all ? 'عرض أقل' : 'إظهار المزيد ($hidden)'),
            ),
          ?widget.footer,
        ],
      ),
    );
  }
}

/// Adds a payment, or edits [payment] when given, or edits one part of the
/// debt itself ([entry]: its start or a later addition).
Future<void> showPaymentSheet(BuildContext context, Debt d, {Txn? payment, Txn? entry}) => showFormSheet(
  context: context,
  isScrollControlled: true,
  builder: (_) => _PaymentForm(debt: d, payment: payment ?? entry, entry: entry != null),
);

class _PaymentForm extends StatefulWidget {
  final Debt debt;
  final Txn? payment;
  final bool entry;
  const _PaymentForm({required this.debt, this.payment, this.entry = false});

  @override
  State<_PaymentForm> createState() => _PaymentFormState();
}

class _PaymentFormState extends State<_PaymentForm> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  String? _accountId;
  DateTime _date = DateTime.now();

  /// The hour shown: the payment's own, else when it was recorded.
  DateTime? get _timeShown => _date.hour != 0 || _date.minute != 0 ? _date : widget.payment?.createdAt;
  String? _error;
  bool _saving = false;

  /// Sent by bank transfer: its fee is recorded as an expense.
  bool _fee = false;

  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>();
    final p = widget.payment;
    _fee = p != null ? s.hasFee(p.id) : s.feeByDefault(widget.debt.id);
    if (p != null) {
      _amount.text = formatMoney(p.amount, withCurrency: false);
      _accountId = p.accountId;
      _date = p.date;
      _note.text = p.note;
      return;
    }
    final suggested = s.nextDue(widget.debt)?.$2 ?? s.remainingOf(widget.debt);
    _amount.text = formatMoney(suggested, withCurrency: false);
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _savePayment();
    } catch (error, stack) {
      logError('debt.payment.save', error, stack);
      if (mounted) setState(() => _error = 'تعذّر إكمال الحفظ. راجع سجل الدين قبل إعادة المحاولة.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _savePayment() async {
    final s = context.read<AppState>();
    final amount = parseMoney(_amount.text);
    final remaining = s.remainingOf(widget.debt) + (widget.payment?.amount ?? 0);
    if (amount == null) {
      setState(() => _error = 'اكتب مبلغاً صحيحاً');
      return;
    }
    if (_accountId == null) {
      setState(() => _error = 'اختر الحساب');
      return;
    }
    final p = widget.payment;
    if (p != null && !await mayTouch(context, p)) return;
    if (!mounted) return;
    final at = await openDateFor(context, [_accountId], _date);
    if (at == null || !mounted) return;
    if (at != _date) setState(() => _date = at);
    if (widget.entry && p != null) {
      final paid = s.paidOf(widget.debt);
      if (widget.debt.amount - p.amount + amount < paid) {
        setState(() => _error = 'الدين يصبح أقل مما سُدد فعلاً (${formatMoney(paid)})');
        return;
      }
      await s.editDebtEntry(widget.debt, p, amount, _accountId!, _date, _note.text.trim());
      if (mounted) {
        Navigator.pop(context);
        showMessage('حُفظ تعديل الدين');
      }
      return;
    }
    if (amount > remaining) {
      setState(() => _error = 'المبلغ أكبر من المتبقي (${formatMoney(remaining)})');
      return;
    }
    if (p == null) {
      await s.addPayment(widget.debt, amount, _accountId!, _date, _note.text.trim(), fee: _feeShown(s) && _fee);
    } else {
      await s.saveTxn(
        Txn(
          id: p.id,
          kind: p.kind,
          amount: amount,
          accountId: _accountId!,
          date: _date,
          note: _note.text.trim(),
          debtId: p.debtId,
          receipt: p.receipt,
        ),
        fee: _feeShown(s) && _fee,
      );
    }
    if (!mounted) return;
    Navigator.pop(context);
    final action = widget.debt.direction == DebtDirection.owedToMe ? 'التحصيل' : 'السداد';
    showMessage(p == null ? 'سُجّل $action بمبلغ ${formatMoney(amount)}' : 'حُفظ تعديل $action');
  }

  /// A payment I send from a bank account (not a part of the debt itself).
  bool _feeShown(AppState s) =>
      !widget.entry && widget.debt.paymentKind == TxnKind.debtOut && s.sendFeeFor(_accountId, 1) != null;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final owed = widget.debt.direction == DebtDirection.owedToMe;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: AbsorbPointer(
        absorbing: _saving,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.entry
                    ? 'تعديل جزء من دين ${widget.debt.person}'
                    : '${widget.payment != null ? 'تعديل ' : ''}${owed ? 'تحصيل من' : 'سداد لـ'} ${widget.debt.person}',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _amount,
                onTap: () => cursorToEnd(_amount),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'المبلغ', suffixText: 'ر.س'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _accountId,
                // A part of the debt moves money the other way from a payment.
                decoration: InputDecoration(labelText: owed != widget.entry ? 'استلمته في حساب' : 'دفعته من حساب'),
                items: [
                  for (final a in s.accounts.where((a) => !a.archived || a.id == _accountId))
                    DropdownMenuItem(value: a.id, child: Text(a.name)),
                ],
                onChanged: (v) => setState(() => _accountId = v),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event),
                title: Text(formatShortDate(_date)),
                onTap: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: _date,
                    firstDate: DateTime(2000),
                    lastDate: DateTime.now(),
                  );
                  if (d != null) setState(() => _date = DateTime(d.year, d.month, d.day, _date.hour, _date.minute));
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.schedule),
                title: Text(_timeShown == null ? 'بدون ساعة' : formatTime(_timeShown!)),
                subtitle: const Text('الساعة'),
                onTap: () async {
                  final t = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay.fromDateTime(_timeShown ?? DateTime.now()),
                  );
                  if (t != null) setState(() => _date = DateTime(_date.year, _date.month, _date.day, t.hour, t.minute));
                },
              ),
              TextField(
                controller: _note,
                decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)'),
              ),
              if (_feeShown(s)) ...[
                const SizedBox(height: 8),
                FeeChip(
                  fee: s.sendFeeFor(_accountId, parseMoney(_amount.text) ?? 0),
                  selected: _fee,
                  onChanged: (v) => setState(() => _fee = v),
                ),
              ],
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_error!, style: const TextStyle(color: expenseColor)),
                ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(
                  _saving ? 'جارٍ الحفظ…' : widget.payment != null ? 'حفظ التعديل' : owed ? 'تسجيل التحصيل' : 'تسجيل السداد',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _payPerson(BuildContext context, Debt d) async {
  final s = context.read<AppState>();
  final owed = d.direction == DebtDirection.owedToMe;
  final total = s.debtsWith(d.person, d.direction).fold(0, (t, x) => t + s.remainingOf(x));
  final r = await askExpense(
    context,
    title: '${owed ? 'تحصيل' : 'سداد'} مجمّع لـ ${d.person}',
    help: 'يتوزع المبلغ على الأقساط والديون من الأقرب تاريخاً. الإجمالي المتبقي ${formatMoney(total)}.',
    showCategory: false,
    askFee: !owed,
  );
  if (r == null || r.accountId == null || !context.mounted) return;
  final amount = r.amount > total ? total : r.amount;
  await s.payPerson(d.person, d.direction, amount, r.accountId!, r.date, r.note, fee: r.fee);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          r.amount > total
              ? 'سُجّل ${formatMoney(total)} فقط، وهو كل المتبقي'
              : 'سُجّل ${formatMoney(amount)} موزعاً على ديون ${d.person}',
        ),
      ),
    );
  }
}
