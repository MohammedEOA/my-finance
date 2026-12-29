import 'dart:async';
import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../state/freelance.dart';
import '../state/bill_messages.dart';
import '../state/insights.dart';
import '../services/bank_inbox.dart';
import '../util/bank_sms.dart';
import '../util/format.dart';
import '../util/error_log.dart';
import '../services/receipts.dart';
import 'debt_form_screen.dart';
import 'month_lock.dart';
import 'recurring_screen.dart' show billName;
import 'feedback.dart';
import 'freelance_screen.dart' show FreelanceForm, weekLabel;
import 'widgets.dart';

class AddTxnScreen extends StatefulWidget {
  final Txn? existing;
  final TxnKind initialKind;

  /// A frequent transaction to start from (kind, category and note filled in).
  final QuickTxn? quick;

  /// A transaction to repeat with today's date.
  final Txn? copyOf;

  /// A bank message caught by the phone, to record.
  final BankMessage? bankMessage;

  /// A row of a bank statement missing in the app: its account, day and amount (+ in, − out).
  final ({String accountId, DateTime date, int amount})? fromStatement;
  const AddTxnScreen({
    this.fromStatement,
    super.key,
    this.existing,
    this.initialKind = TxnKind.expense,
    this.quick,
    this.copyOf,
    this.bankMessage,
  });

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
  bool _saving = false;
  late final String _id = widget.existing?.id ?? newId();
  late String? _receipt = widget.existing?.receipt;

  /// How many other parties share this income: 0 (all mine), 1 or 2.
  int _parties = 0;
  final _othersPart = TextEditingController();
  final _secondPart = TextEditingController();
  final _secondName = TextEditingController(); // the second party, paid at once
  String? _secondAccount; // account the second party is paid from

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _kind = e?.kind ?? widget.initialKind;
    _date = e?.date ?? DateTime.now();
    _categoryId = e?.categoryId;
    _withFee = e != null && context.read<AppState>().hasFee(e.id);
    _accountId = e?.accountId; // no default: the source must be chosen every time
    _toAccountId = e?.toAccountId;
    if (e != null) {
      _amount.text = formatMoney(e.amount, withCurrency: false);
      _note.text = e.note;
    }
    final q = widget.quick, c = widget.copyOf;
    if (q != null) {
      _kind = q.kind;
      _categoryId = q.categoryId;
      _note.text = q.note;
      _usualAccount = q.accountId;
      if (q.amount != null) _amount.text = formatMoney(q.amount!, withCurrency: false);
    } else if (c != null) {
      _kind = c.kind;
      _categoryId = c.categoryId;
      _note.text = c.note;
      _toAccountId = c.toAccountId;
      _usualAccount = c.accountId;
      _amount.text = formatMoney(c.amount, withCurrency: false);
    }
    final st = widget.fromStatement;
    if (st != null) {
      _kind = st.amount < 0 ? TxnKind.expense : TxnKind.income;
      _amount.text = formatMoney(st.amount.abs(), withCurrency: false);
      _date = DateTime(st.date.year, st.date.month, st.date.day, 12);
      _dateTouched = true;
      _accountId = st.accountId; // the statement is this account's
    }
    _initial = _snapshot;
    final bm = widget.bankMessage;
    if (bm?.parsed != null) {
      // The amount goes in before the first frame so its label floats.
      _amount.text = formatMoney(bm!.parsed!.amount, withCurrency: false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _applySms(bm.parsed!, sender: bm.sender, received: bm.at, twin: bm.twin);
        // Never offered as a bill payment by itself: chosen by hand only.
        _initial = _snapshot;
      });
    }
  }

  /// Offered as one tap under the account field; never chosen for the owner.
  String? _usualAccount;

  /// Card digits and sender of the bank message (remembered with the accounts on save).
  String? _smsCard, _smsOther, _smsSender, _smsTwinSender, _smsPlace;

  /// The bill or subscription a bank message pays (instead of a new expense).
  String? _billId;

  /// The debt a bank message pays (or that is paid back to me), instead of a new record.
  String? _debtId;

  /// An expense paid by bank transfer: its fee is recorded with it.
  bool _withFee = false;

  /// Chosen: this record is not a payment of its recurring bill after all.
  bool _unlinkChosen = false;

  /// The recurring bill this record was saved as a payment of.
  Recurring? _paidBill(AppState s) {
    final e = widget.existing;
    if (e == null || !e.id.startsWith('r-')) return null;
    return s.recurring.where((r) => e.id.startsWith('r-${r.id}-')).firstOrNull;
  }

  /// Saved apart from the bill: chosen, or its category is not the bill's any more.
  bool _unlink(AppState s) {
    final r = _paidBill(s);
    return r != null && (_unlinkChosen || (_categoryId != null && _categoryId != r.categoryId));
  }

  /// The month the transaction counts for in reports and the budget: a
  /// bill payment keeps its due month, a salary in a month's last days
  /// counts for the next month, anything else for its date's month.
  DateTime? _monthFor(AppState s) {
    final e = widget.existing;
    if (e != null && e.id.startsWith('r-') && e.otherMonth) return e.month;
    return s.autoMonth(_kind, _categoryId, _date);
  }

  /// The date was picked by hand (otherwise freelance uses the work day).
  bool _dateTouched = false;

  /// The category was set from the place named in the bank message.
  bool _catFromSms = false;
  bool _smsIncoming = false;

  /// Which account a bank message is about, as learned from earlier ones.
  String? _known(AppState s, String? last4, String? sender) {
    for (final k in [if (last4 != null) 'card_$last4', if (sender != null && sender.isNotEmpty) 'sms_$sender']) {
      final id = s.prefs[k];
      if (s.account(id) != null && !s.account(id)!.archived) return id;
    }
    return null;
  }

  /// Fills the form from a bank message: amount, date, kind, accounts and
  /// the category used before with the same place.
  void _applySms(BankSms m, {String? sender, DateTime? received, BankMessage? twin}) {
    final s = context.read<AppState>();
    setState(() {
      _amount.text = formatMoney(m.amount, withCurrency: false);
      _date = m.date ?? received ?? _date;
      _smsCard = m.last4;
      _smsOther = m.otherLast4;
      _smsSender = sender;
      final mine = _known(s, m.last4, sender);
      var other = m.otherLast4 == null ? null : _known(s, m.otherLast4, null);
      if (twin != null) {
        // Both banks told of it: the other account is the one its own message came from.
        final digits = [
          ?twin.parsed!.last4,
          ?twin.parsed!.otherLast4,
        ].where((d) => !(m.last4 ?? '').endsWith(d)).firstOrNull;
        _smsOther ??= digits;
        _smsTwinSender = twin.sender == sender ? null : twin.sender;
        other ??= _known(s, digits, _smsTwinSender);
        if (other == mine) other = null;
      }
      _smsIncoming = m.kind == TxnKind.income;
      if (m.withdrawal) {
        // Cash from an ATM: from the bank account to cash.
        _kind = TxnKind.transfer;
        _categoryId = null;
        _accountId = mine;
        final cash = s.activeAccounts.where((a) => a.type == AccountType.cash).toList();
        _toAccountId = cash.length == 1 ? cash.first.id : null;
        _note.text = '';
      } else if (twin != null || (m.transfer && other != null && other != mine)) {
        // Between two of my accounts.
        _kind = TxnKind.transfer;
        _categoryId = null;
        _accountId = _smsIncoming ? other : mine;
        _toAccountId = _smsIncoming ? mine : other;
        _note.text = '';
      } else {
        if (m.kind != null && m.kind != _kind) {
          _kind = m.kind!;
          _categoryId = null;
        }
        _accountId = mine;
        if (m.merchant.isNotEmpty) _note.text = m.merchant;
        _smsPlace = placeKey(m.merchant);
        // The category chosen the first time for this place.
        final learnt = _smsPlace == null ? null : s.prefs['place_${_kind.name}_$_smsPlace'];
        if (learnt != null && s.category(learnt) != null) {
          _categoryId = learnt;
          _catFromSms = true;
        } else if (m.merchant.isNotEmpty && _categoryId == null) {
          // Before anything was learnt: the category used last time with the same name.
          final before = s.txns
              .where((t) => t.kind == _kind && t.categoryId != null && foldAr(t.note) == foldAr(m.merchant))
              .firstOrNull;
          if (before != null && s.category(before.categoryId) != null) {
            _categoryId = before.categoryId;
            _catFromSms = true;
          }
        }
      }
      _fromSms = _accountId != null;
      _error = null;
    });
  }

  /// The account was taken from the bank message (shown under the field).
  bool _fromSms = false;

  /// Remembers which account each card number (and sender) belongs to.
  Future<void> _learnSms(AppState s) async {
    final mineId = _kind == TxnKind.transfer && _smsIncoming ? _toAccountId : _accountId;
    final otherId = _kind == TxnKind.transfer ? (_smsIncoming ? _accountId : _toAccountId) : null;
    Future<void> keep(String key, String? id) async {
      if (id != null && s.prefs[key] != id) await s.setPref(key, id);
    }

    if (_smsCard != null) await keep('card_$_smsCard', mineId);
    // The place's category: chosen by hand once, then filled in every time.
    if (_smsPlace != null && _kind != TxnKind.transfer && _categoryId != null) {
      await keep('place_${_kind.name}_$_smsPlace', _categoryId);
    }
    if (_smsSender != null && _smsSender!.isNotEmpty) await keep('sms_$_smsSender', mineId);
    if ((_smsTwinSender ?? '').isNotEmpty) await keep('sms_$_smsTwinSender', otherId);
    // The cash account of an ATM withdrawal is not a card.
    if (_smsOther != null && otherId != null && s.account(otherId)?.type != AccountType.cash) {
      await keep('card_$_smsOther', otherId);
    }
  }

  /// Fills the form from a bank message in the clipboard.
  Future<void> _pasteSms() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    final m = parseBankSms(text);
    if (!mounted) return;
    if (m == null) {
      showMessage('انسخ رسالة البنك أولاً ثم اضغط هنا. لم أجد مبلغاً في النص المنسوخ.');
      return;
    }
    _applySms(m);
    showMessage('قُرئت الرسالة: ${formatMoney(m.amount)}. راجع الحساب والتصنيف ثم احفظ.');
  }

  void _typeOperator(String op) {
    final t = _amount.text;
    if (t.isEmpty || RegExp(r'[-+×÷]$').hasMatch(t)) return;
    _amount.text = '$t$op';
    cursorToEnd(_amount);
    setState(() {});
  }

  late String _initial;
  String get _snapshot =>
      '$_kind|${_amount.text}|${_note.text}|$_categoryId|$_accountId|$_toAccountId|${_date.toIso8601String()}|$_receipt|$_parties|${_othersPart.text}|${_secondPart.text}|${_secondName.text}|$_secondAccount';
  // A new entry counts as changed only once something was typed (switching
  // between expense/income/transfer alone is not an edit).
  bool get _dirty =>
      widget.existing == null && widget.quick == null && widget.copyOf == null && widget.bankMessage == null
      ? _amount.text.trim().isNotEmpty ||
            _note.text.trim().isNotEmpty ||
            _othersPart.text.trim().isNotEmpty ||
            _secondPart.text.trim().isNotEmpty ||
            _receipt != null
      : _snapshot != _initial;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    _othersPart.dispose();
    _secondPart.dispose();
    _secondName.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _saveTxn();
    } catch (error, stack) {
      logError('transaction.save', error, stack);
      if (mounted) setState(() => _error = 'تعذّر إكمال الحفظ. راجع العمليات قبل إعادة المحاولة.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveTxn() async {
    final s = context.read<AppState>();
    final amount = parseMoney(_amount.text);
    String? error;
    if (amount == null) {
      error = 'اكتب مبلغاً صحيحاً أكبر من صفر';
    } else if (_accountId == null) {
      error = 'اختر الحساب';
    } else if (_kind == TxnKind.transfer && (_toAccountId == null || _toAccountId == _accountId)) {
      error = 'اختر حساباً مختلفاً للتحويل إليه';
    } else if (_kind != TxnKind.transfer && _categoryId == null && _bill(s) == null && _debt(s) == null) {
      error = 'اختر التصنيف';
    }
    if (error == null) {
      // A closed month (reconciled with the bank) is not changed.
      if (widget.existing != null && !await mayTouch(context, widget.existing!)) return;
      if (!mounted) return;
      final at = _isFreelance(s) ? _freelanceDate : _date;
      final open = await openDateFor(context, [_accountId, if (_kind == TxnKind.transfer) _toAccountId], at);
      if (open == null || !mounted) return;
      if (open != at) {
        setState(() {
          _date = open;
          _dateTouched = true;
        });
      }
    }
    final debt = _debt(s);
    if (error == null && debt != null) {
      await s.addPayment(
        debt,
        amount!,
        _accountId!,
        _date,
        _note.text.trim(),
        fee: _kind == TxnKind.expense ? _withFee && s.sendFeeFor(_accountId, 1) != null : null,
      );
      await _learnSms(s);
      if (widget.bankMessage != null) await BankInbox.remove(widget.bankMessage!.id);
      showMessage('سُجّلت سداداً لدين ${debt.person}');
      hapticOk();
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final bill = _bill(s);
    if (error == null && bill != null) {
      await s.payBillFromMessage(
        bill,
        amount!,
        _accountId!,
        _date,
        place: placeKey(widget.bankMessage?.parsed?.merchant ?? ''),
      );
      await _learnSms(s);
      if (widget.bankMessage != null) await BankInbox.remove(widget.bankMessage!.id);
      showMessage(bill.confirm ? 'سُجّلت سداداً للفاتورة' : 'سُجّلت دفعةَ الاشتراك لهذا الشهر');
      hapticOk();
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final others = !_sharing
        ? null
        : _parties == 2
        ? _moneyOrZero(_othersPart)
        : parseMoney(_othersPart.text);
    final second = _sharing && _parties == 2 ? _moneyOrZero(_secondPart) : 0;
    if (error == null && _sharing) {
      if (_parties == 1 && (others == null || others > amount!)) {
        error = 'اكتب المبلغ الذي لغيرك (لا يزيد عن المبلغ كله)';
      } else if (_parties == 2) {
        if (others == null || second == null || second <= 0) {
          error = 'اكتب مبلغ الجهة الثانية';
        } else if (_secondName.text.trim().isEmpty) {
          error = 'اكتب اسم الجهة الثانية';
        } else if (_secondAccount == null) {
          error = 'اختر الحساب الذي صُرف منه للجهة الثانية';
        } else if (others + second > amount!) {
          error = 'مجموع ما لغيرك أكبر من المبلغ كله';
        }
      }
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    final unlink = _unlink(s);
    final txn = Txn(
      id: unlink ? newId() : _id,
      kind: _kind,
      amount: amount!,
      accountId: _accountId!,
      toAccountId: _kind == TxnKind.transfer ? _toAccountId : null,
      categoryId: _kind == TxnKind.transfer ? null : _categoryId,
      date: _isFreelance(s) ? _freelanceDate : _date,
      note: _note.text.trim(),
      receipt: _receipt,
    ).withMonth(_kind == TxnKind.transfer || _isFreelance(s) ? null : _monthFor(s));
    if (others != null && _freelanceCat(s)) {
      // Freelance income goes through the freelance tab's records, so it shows there.
      await s.saveFreelance(
        total: amount,
        accountId: _accountId!,
        incomeCategoryId: _categoryId!,
        date: _freelanceDate,
        note: _note.text.trim(),
        first: others,
        firstName: s.freelanceWeekly.isNotEmpty ? s.freelanceWeekly : (s.category(_categoryId)?.name ?? 'العمل الحر'),
        second: second ?? 0,
        secondName: _parties == 2 ? _secondName.text : '',
        secondAccountId: _parties == 2 ? _secondAccount : null,
      );
    } else if (others != null) {
      await s.saveSharedIncome(
        txn,
        others,
        secondPart: second ?? 0,
        secondName: _parties == 2 ? _secondName.text : '',
        secondAccountId: _parties == 2 ? _secondAccount : null,
      );
    } else {
      await s.saveTxn(
        txn,
        fee: _kind == TxnKind.expense ? _withFee && s.sendFeeFor(_accountId, 1) != null : null,
        auto: false,
      );
      if (unlink) await s.deleteTxn(_id);
    }
    await _learnSms(s);
    if (widget.bankMessage != null) await BankInbox.remove(widget.bankMessage!.id);
    // The other bank's message of the same transfer is not asked about.
    if (widget.bankMessage case final m? when _kind == TxnKind.transfer) {
      s.sawBankSides(txn.id, [m.parsed?.kind, ?m.twin?.parsed?.kind]);
    }
    if (_kind == TxnKind.transfer && BankInbox.messages.value.isNotEmpty) unawaited(BankInbox.refresh());
    if (others != null && _freelanceCat(s)) {
      showMessage('سُجّل في العمل الحر ضمن أسبوع ${weekLabel(freelanceWeekOf(_freelanceDate))}');
    } else {
      showMessage(widget.existing == null ? 'حُفظت العملية' : 'حُفظ تعديل العملية');
    }
    hapticOk();
    if (mounted) Navigator.of(context).pop();
  }

  /// A new freelance income is recorded with the freelance tab's own form,
  /// so both places give the same record.
  void _toFreelanceForm(AppState s) {
    if (widget.existing != null || !_isFreelance(s)) return;
    final amount = parseMoney(_amount.text);
    // Remember the card's account (and the place's category) before leaving.
    if (widget.bankMessage != null) _learnSms(s);
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) =>
            FreelanceForm(amount: amount, accountId: _accountId, date: _freelanceDate, note: _note.text.trim()),
      ),
    );
  }

  /// The chosen bill, while the form is an expense from a bank message.
  Recurring? _bill(AppState s) => widget.bankMessage == null || _kind != TxnKind.expense || _billId == null
      ? null
      : s.billChoices.where((r) => r.id == _billId).firstOrNull;

  /// The chosen debt, while the form is from a bank message.
  Debt? _debt(AppState s) => widget.bankMessage == null || _debtId == null
      ? null
      : s.debtChoices(_kind).where((d) => d.id == _debtId).firstOrNull;

  /// The bills, subscriptions and debts in the list: those whose amount
  /// matches the message's come first, then bills and subscriptions, then debts.
  List<(String, String, bool)> _payChoices(AppState s) {
    final amount = parseMoney(_amount.text) ?? 0;
    final out = <(String, String, bool)>[
      if (_kind == TxnKind.expense)
        for (final r in s.billChoices) (r.id, _billName(s, r), BillMessages.matchesAmount(amount, r.amount)),
      for (final d in s.debtChoices(_kind))
        (
          'debt:${d.id}',
          '${d.direction == DebtDirection.iOwe ? 'دين عليّ' : 'دين لي'}: ${d.person} · ${formatMoney(s.remainingOf(d))}',
          s.debtMatches(d, amount),
        ),
    ];
    return [...out.where((x) => x.$3), ...out.where((x) => !x.$3)];
  }

  String _billName(AppState s, Recurring r) =>
      '${r.note.isNotEmpty ? r.note : (s.category(r.categoryId)?.name ?? 'فاتورة')} · ${formatMoney(r.amount)}';

  bool _isFreelance(AppState s) => _kind == TxnKind.income && _freelanceCat(s);

  /// The freelance category, or one named after the weekly party.
  bool _freelanceCat(AppState s) =>
      _categoryId != null &&
      (_categoryId == s.freelanceIncomeCategory ||
          (s.freelanceWeekly.isNotEmpty && s.category(_categoryId)?.name == s.freelanceWeekly));

  /// The day a freelance receipt counts on: until 4 am it is still yesterday,
  /// unless a date was picked by hand (or a bank message gave one).
  /// The hour shown: the operation's own, else when it was recorded.
  DateTime? get _timeShown {
    if (_date.hour != 0 || _date.minute != 0) return _date;
    return widget.existing?.createdAt;
  }

  DateTime get _freelanceDate =>
      _dateTouched || widget.existing != null || widget.bankMessage != null ? _date : freelanceWorkDay(_date);

  /// Deletes at once; the bar that follows offers «تراجع».
  Future<void> _delete() async {
    final s = context.read<AppState>();
    final t = widget.existing!;
    if (!await mayTouch(context, t)) return;
    await s.deleteTxn(t.id);
    showUndo('حُذفت العملية', () => s.restoreTxn(t.id));
    if (mounted) Navigator.of(context).pop();
  }

  /// Only for new income: editing keeps the two records separate.
  bool get _sharing => _parties > 0 && _kind == TxnKind.income && widget.existing == null;

  /// Empty or zero counts as 0; anything else must be a valid amount.
  static int? _moneyOrZero(TextEditingController c) {
    final t = c.text.trim();
    if (t.isEmpty || RegExp(r'^[0٠.,٫]+$').hasMatch(t)) return 0;
    return parseMoney(t);
  }

  List<Debt> _openTrusts(AppState s) =>
      s.debts.where((d) => d.trust && d.direction == DebtDirection.iOwe && s.remainingOf(d) > 0).toList()
        ..sort((a, b) => a.startDate.compareTo(b.startDate));

  /// Tells two trusts of the same person apart: received when, into which
  /// account, what is left, and its note.
  String _trustLine(AppState s, Debt d) {
    final into = s.account(s.openingTxnOf(d)?.accountId)?.name;
    final note = d.note.trim();
    return [
      'استُلمت ${formatShortDate(d.startDate)}${into != null ? ' في $into' : ''} · المتبقي ${formatMoney(s.remainingOf(d))}',
      if (note.isNotEmpty) note,
    ].join('\n');
  }

  /// Records the money that went out as a hand-over of a trust, from this
  /// account: the trust goes down by it, no expense is written.
  Future<void> _handOverTrust(AppState s) async {
    final amount = parseMoney(_amount.text);
    final account = _accountId;
    if (amount == null || amount <= 0 || account == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اختر الحساب واكتب المبلغ أولاً')));
      return;
    }
    final trusts = _openTrusts(s);
    final d = await showModalBottomSheet<Debt>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('أمانة من؟')),
            for (final d in trusts)
              ListTile(
                leading: const Icon(Icons.handshake_outlined),
                title: Text(d.person),
                subtitle: Text(_trustLine(s, d)),
                isThreeLine: d.note.trim().isNotEmpty,
                enabled: amount <= s.remainingOf(d),
                onTap: () => Navigator.of(ctx).pop(d),
              ),
            if (trusts.every((d) => amount > s.remainingOf(d)))
              const ListTile(subtitle: Text('المبلغ أكبر من المتبقي في كل أمانة؛ عدّل المبلغ أو الأمانة أولاً.')),
          ],
        ),
      ),
    );
    if (d == null || !mounted) return;
    final at = await openDateFor(context, [account], _date);
    if (at == null || !mounted) return;
    final nav = Navigator.of(context);
    await s.addPayment(d, amount, account, at, _note.text.trim(), fee: false);
    if (widget.bankMessage != null) await BankInbox.remove(widget.bankMessage!.id);
    if (mounted) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final amountNow = parseMoney(_amount.text);
    final fee = _kind == TxnKind.transfer && amountNow != null
        ? s.transferFeeFor(_accountId, _toAccountId, amountNow)
        : null;
    final catName = s.category(_categoryId)?.name ?? 'التصنيف';
    // Freelance income: the first part is held for the weekly party.
    final debtName = _freelanceCat(s) && s.freelanceWeekly.isNotEmpty ? s.freelanceWeekly : catName;
    final accounts = s.accounts.where((a) => !a.archived || a.id == _accountId || a.id == _toAccountId).toList();
    final cats = _kind == TxnKind.transfer ? <Category>[] : s.categoriesOf(_kind);

    return PopScope(
      // Decided at the moment of leaving, so every edit counts (not only ones that rebuilt the screen).
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || _saving) return;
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
          title: Text(widget.existing == null ? 'عملية جديدة' : 'تعديل العملية'),
          actions: [
            if (widget.existing == null)
              IconButton(
                tooltip: tr('لصق رسالة البنك'),
                icon: const Icon(Icons.sms_outlined),
                onPressed: _saving ? null : _pasteSms,
              ),
            if (widget.existing != null)
              IconButton(tooltip: tr('حذف'), icon: const Icon(Icons.delete_outline), onPressed: _saving ? null : _delete),
          ],
        ),
        body: AbsorbPointer(
          absorbing: _saving,
          child: ListView(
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
              if (_paidBill(s) case final bill?) ...[
                const SizedBox(height: 12),
                Card(
                  child: ListTile(
                    leading: Icon(_unlink(s) ? Icons.link_off : Icons.link),
                    title: Text(
                      _unlink(s)
                          ? 'ستُفصل عن «${billName(s, bill)}» عند الحفظ، ولا تُحسب سداداً لها'
                          : 'مسجّلة سداداً لـ «${billName(s, bill)}»',
                    ),
                    trailing: _unlink(s)
                        ? (_unlinkChosen
                              ? TextButton(
                                  onPressed: () => setState(() => _unlinkChosen = false),
                                  child: const Text('تراجع'),
                                )
                              : null)
                        : TextButton(
                            onPressed: () => setState(() => _unlinkChosen = true),
                            child: const Text('ليست سداداً لها'),
                          ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              TextField(
                controller: _amount,
                onTap: () => cursorToEnd(_amount),
                autofocus:
                    widget.existing == null &&
                    widget.quick?.amount == null &&
                    widget.copyOf == null &&
                    widget.bankMessage == null,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: Theme.of(context).textTheme.headlineMedium,
                decoration: InputDecoration(
                  labelText: 'المبلغ',
                  suffixText: 'ر.س',
                  helperText: isCalculation(_amount.text)
                      ? (amountNow == null ? 'أكمل العملية الحسابية' : '= ${formatMoney(amountNow, mask: false)}')
                      : null,
                ),
                onChanged: (_) => setState(() {}),
              ),
              // A small calculator: 35+12.5 or 120÷3 is worked out on save.
              Row(
                children: [
                  for (final op in const ['+', '−', '×', '÷'])
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8, top: 4),
                      child: ActionChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(op, style: const TextStyle(fontSize: 18)),
                        onPressed: () => _typeOperator(op),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey('account-$_accountId'),
                initialValue: _accountId,
                decoration: InputDecoration(
                  labelText: _kind == TxnKind.transfer ? 'من حساب' : 'الحساب',
                  helperText: _fromSms && _accountId != null
                      ? 'من رسالة البنك${_smsCard != null ? ' (بطاقة/حساب $_smsCard)' : ''}، غيّره إن لزم'
                      : null,
                ),
                items: [for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
                onChanged: (v) => setState(() {
                  _accountId = v;
                  _fromSms = false;
                }),
              ),
              if (_accountId == null && s.account(_usualAccount) != null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: ActionChip(
                      avatar: const Icon(Icons.touch_app_outlined, size: 18),
                      label: Text(
                        '${_smsCard != null ? 'بطاقة $_smsCard' : 'المعتاد'}: ${s.account(_usualAccount)!.name}',
                      ),
                      onPressed: () => setState(() => _accountId = _usualAccount),
                    ),
                  ),
                ),
              if (_kind == TxnKind.transfer) ...[
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  key: ValueKey('to-$_toAccountId'),
                  initialValue: _toAccountId,
                  decoration: const InputDecoration(labelText: 'إلى حساب'),
                  items: [for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
                  onChanged: (v) => setState(() => _toAccountId = v),
                ),
                if (fee != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'تُخصم رسوم تحويل ${formatMoney(fee)} من الحساب المرسل تلقائياً.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
              ],
              if (cats.isNotEmpty && _bill(s) == null && _debt(s) == null) ...[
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
                        onSelected: (_) {
                          setState(() {
                            _categoryId = c.id;
                            _catFromSms = false;
                          });
                          _toFreelanceForm(s);
                        },
                      ),
                  ],
                ),
                if (_catFromSms && _categoryId != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'التصنيف حسب اختيارك السابق لـ«${_note.text}»، غيّره إن لزم',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
              ],
              if (_kind == TxnKind.income && widget.existing == null) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilterChip(
                      avatar: const Icon(Icons.person_outline, size: 18),
                      label: const Text('جزء لجهة أخرى'),
                      selected: _parties == 1,
                      onSelected: (v) => setState(() => _parties = v ? 1 : 0),
                    ),
                    FilterChip(
                      avatar: const Icon(Icons.people_outline, size: 18),
                      label: const Text('جزء لجهتين'),
                      selected: _parties == 2,
                      onSelected: (v) => setState(() => _parties = v ? 2 : 0),
                    ),
                  ],
                ),
                if (_parties > 0) ...[
                  const SizedBox(height: 8),
                  TextField(
                    controller: _othersPart,
                    onTap: () => cursorToEnd(_othersPart),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: _parties == 1 ? 'المبلغ الذي لغيري' : 'الجهة الأولى: «$debtName»',
                      helperText: 'يُسجَّل ديناً عليك باسم «$debtName»',
                      suffixText: 'ر.س',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ],
                if (_parties == 2) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _secondPart,
                    onTap: () => cursorToEnd(_secondPart),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'الجهة الثانية',
                      helperText: 'تصل معك ديناً لها وتُسدَّد في نفس العملية',
                      suffixText: 'ر.س',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _secondName,
                    decoration: const InputDecoration(labelText: 'اسم الجهة الثانية'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _secondAccount,
                    decoration: const InputDecoration(labelText: 'صُرف لها من حساب'),
                    items: [for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
                    onChanged: (v) => setState(() => _secondAccount = v),
                  ),
                ],
                if (_parties > 0 && amountNow != null)
                  Builder(
                    builder: (context) {
                      final a = _parties == 2 ? _moneyOrZero(_othersPart) : parseMoney(_othersPart.text);
                      final b = _parties == 2 ? _moneyOrZero(_secondPart) : 0;
                      if (a == null || b == null) return const SizedBox();
                      final mine = amountNow - a - b;
                      return Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'حصتي: ${formatMoney(mine)}',
                          style: TextStyle(color: mine < 0 ? Theme.of(context).colorScheme.error : null),
                        ),
                      );
                    },
                  ),
              ],
              if (_kind == TxnKind.expense && s.sendFeeFor(_accountId, 1) != null) ...[
                const SizedBox(height: 12),
                FeeChip(
                  fee: s.sendFeeFor(_accountId, amountNow ?? 0),
                  selected: _withFee,
                  onChanged: (v) => setState(() => _withFee = v),
                ),
                if (_withFee)
                  Text(
                    'تُسجّل الرسوم كمصروف منفصل في التصنيف نفسه، فتظهر في إحصائياته.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
              // Money that went out to hand over a trust: a payment of it, not an expense.
              if ((widget.bankMessage != null || widget.fromStatement != null) &&
                  widget.existing == null &&
                  _kind == TxnKind.expense &&
                  _openTrusts(s).isNotEmpty) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.handshake_outlined),
                    label: const Text('هذا تسليم أمانة'),
                    onPressed: () => _handOverTrust(s),
                  ),
                ),
              ],
              // Money that came in for someone else: a trust, not income.
              if ((widget.bankMessage != null || widget.fromStatement != null) &&
                  widget.existing == null &&
                  _kind == TxnKind.income) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.handshake_outlined),
                    label: const Text('هذه أمانة لغيري'),
                    onPressed: () async {
                      final nav = Navigator.of(context);
                      final saved = await nav.push<bool>(
                        MaterialPageRoute(
                          builder: (_) => DebtFormScreen(
                            direction: DebtDirection.iOwe,
                            trust: true,
                            amount: parseMoney(_amount.text),
                            date: _date,
                            accountId: _accountId,
                          ),
                        ),
                      );
                      if (saved != true) return;
                      if (widget.bankMessage != null) await BankInbox.remove(widget.bankMessage!.id);
                      if (mounted) nav.pop();
                    },
                  ),
                ),
              ],
              // After the category and before the date (his order).
              if (widget.bankMessage != null && _payChoices(s).isNotEmpty) ...[
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  key: ValueKey('bill-$_billId-$_debtId-$_kind'),
                  initialValue: switch (_debtId != null ? 'debt:$_debtId' : _billId ?? '') {
                    final v when _payChoices(s).any((c) => c.$1 == v) => v,
                    _ => '',
                  },
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: _kind == TxnKind.expense ? 'هل هي فاتورة أو اشتراك أو دين؟' : 'هل هي سداد دين لك؟',
                    helperText: _billId == null && _debtId == null
                        ? (_payChoices(s).first.$3 ? 'المطابق لمبلغ الرسالة في أول القائمة (✓).' : null)
                        : 'تُسجَّل سداداً لها لا عمليةً جديدة.',
                    helperMaxLines: 3,
                  ),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('لا، عملية جديدة')),
                    for (final c in _payChoices(s))
                      DropdownMenuItem(
                        value: c.$1,
                        child: Text('${c.$3 ? '✓ ' : ''}${c.$2}', overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => setState(() {
                    final x = v ?? '';
                    _debtId = x.startsWith('debt:') ? x.substring(5) : null;
                    _billId = x.isEmpty || x.startsWith('debt:') ? null : x;
                  }),
                ),
              ],
              const SizedBox(height: 16),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event),
                title: Text(formatShortDate(_isFreelance(s) ? _freelanceDate : _date)),
                subtitle: const Text('التاريخ'),
                onTap: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: _date,
                    firstDate: DateTime(2000),
                    lastDate: DateTime.now().add(const Duration(days: 365)),
                  );
                  if (d != null) {
                    setState(() {
                      // The day changes; the hour stays.
                      _date = DateTime(d.year, d.month, d.day, _date.hour, _date.minute);
                      _dateTouched = true;
                    });
                  }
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
                  if (t != null) {
                    setState(() {
                      _date = DateTime(_date.year, _date.month, _date.day, t.hour, t.minute);
                      _dateTouched = true;
                    });
                  }
                },
              ),
              if (_isFreelance(s))
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 40, bottom: 8),
                  child: Text(
                    'يُحسب في العمل الحر ضمن أسبوع ${weekLabel(freelanceWeekOf(_freelanceDate))}',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: Theme.of(context).colorScheme.primary),
                  ),
                ),
              TextField(
                controller: _note,
                decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)'),
              ),
              const SizedBox(height: 12),
              _ReceiptField(
                txn: widget.existing,
                receipt: _receipt,
                onPick: (camera) async {
                  final name = await Receipts.pick(camera: camera, txnId: _id);
                  if (name != null) setState(() => _receipt = name);
                },
                onRemove: () => setState(() => _receipt = null),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: expenseColor)),
              ],
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.check),
                label: Padding(padding: const EdgeInsets.all(12), child: Text(_saving ? 'جارٍ الحفظ…' : 'حفظ')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReceiptField extends StatelessWidget {
  final Txn? txn;
  final String? receipt;
  final void Function(bool camera) onPick;
  final VoidCallback onRemove;
  const _ReceiptField({required this.txn, required this.receipt, required this.onPick, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    if (receipt == null) {
      return Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => onPick(true),
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('تصوير الفاتورة'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => onPick(false),
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('من المعرض'),
            ),
          ),
        ],
      );
    }
    final probe = Txn(
      id: txn?.id ?? '',
      spaceId: txn?.spaceId ?? '',
      kind: TxnKind.expense,
      amount: 1,
      accountId: '',
      date: DateTime.now(),
      receipt: receipt,
    );
    return Card(
      child: Column(
        children: [
          FutureBuilder(
            future: Receipts.open(probe),
            builder: (context, snap) {
              final f = snap.data;
              if (snap.connectionState != ConnectionState.done) {
                return const SizedBox(height: 160, child: Center(child: CircularProgressIndicator()));
              }
              if (f == null) {
                return const SizedBox(height: 80, child: Center(child: Text('الصورة غير متاحة حالياً')));
              }
              return InkWell(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: const Text('الفاتورة')),
                      body: InteractiveViewer(child: Center(child: Image.file(f))),
                    ),
                  ),
                ),
                child: Image.file(f, height: 200, fit: BoxFit.cover, width: double.infinity),
              );
            },
          ),
          TextButton.icon(
            onPressed: onRemove,
            icon: const Icon(Icons.delete_outline),
            label: const Text('إزالة الصورة'),
          ),
        ],
      ),
    );
  }
}
