import 'dart:async';

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../data/db.dart';
import '../data/models.dart';
import '../util/format.dart';

/// All read-only calculations over one space's data. Balances are always
/// recomputed from transactions, so a balance can never drift out of sync.
mixin FinanceQueries {
  List<Account> get accounts;
  List<Category> get categories;
  List<Txn> get txns;
  List<Debt> get debts;
  List<Installment> get installments;

  List<Account> get activeAccounts => accounts.where((a) => !a.archived).toList();

  Account? account(String? id) {
    for (final a in accounts) {
      if (a.id == id) return a;
    }
    return null;
  }

  Category? category(String? id) {
    for (final c in categories) {
      if (c.id == id) return c;
    }
    return null;
  }

  List<Category> categoriesOf(TxnKind kind) => categories.where((c) => c.kind == kind).toList();

  int balanceOf(String accountId) {
    final a = account(accountId);
    var total = a?.openingBalance ?? 0;
    for (final t in txns) {
      switch (t.kind) {
        case TxnKind.income:
          if (t.accountId == accountId) total += t.amount;
        case TxnKind.expense:
          if (t.accountId == accountId) total -= t.amount;
        case TxnKind.transfer:
          if (t.accountId == accountId) total -= t.amount;
          if (t.toAccountId == accountId) total += t.amount;
        case TxnKind.debtIn:
          if (t.accountId == accountId) total += t.amount;
        case TxnKind.debtOut:
          if (t.accountId == accountId) total -= t.amount;
      }
    }
    return total;
  }

  int get totalBalance => accounts.fold(0, (sum, a) => sum + balanceOf(a.id));

  List<Txn> txnsInMonth(DateTime month) =>
      txns.where((t) => t.date.year == month.year && t.date.month == month.month).toList();

  int sumOf(Iterable<Txn> list, TxnKind kind) => list.where((t) => t.kind == kind).fold(0, (s, t) => s + t.amount);

  /// Expense (or income) totals per category, largest first.
  List<MapEntry<Category, int>> byCategory(Iterable<Txn> list, TxnKind kind) {
    final totals = <String, int>{};
    for (final t in list.where((t) => t.kind == kind)) {
      final key = t.categoryId ?? '';
      totals[key] = (totals[key] ?? 0) + t.amount;
    }
    final entries = <MapEntry<Category, int>>[];
    totals.forEach((id, v) {
      final c = category(id) ?? Category(id: id, name: 'غير مصنف', kind: kind, icon: 'other_out', color: 0xFF9E9E9E);
      entries.add(MapEntry(c, v));
    });
    entries.sort((a, b) => b.value.compareTo(a.value));
    return entries;
  }

  Debt? debt(String? id) {
    for (final d in debts) {
      if (d.id == id) return d;
    }
    return null;
  }

  List<Txn> paymentsOf(Debt d) => txns.where((t) => t.debtId == d.id && t.kind == d.paymentKind).toList();

  /// The transaction that created the debt (increases have ids starting "add-").
  Txn? openingTxnOf(Debt d) {
    for (final t in txns) {
      if (t.debtId == d.id && t.kind == d.openingKind && !t.id.startsWith('add-')) return t;
    }
    return null;
  }

  /// Later additions to the same debt, oldest first.
  List<Txn> increasesOf(Debt d) =>
      txns.where((t) => t.debtId == d.id && t.kind == d.openingKind && t.id.startsWith('add-')).toList()
        ..sort((a, b) => a.date.compareTo(b.date));

  int paidOf(Debt d) => paymentsOf(d).fold(0, (s, t) => s + t.amount);
  int remainingOf(Debt d) => (d.amount - paidOf(d)).clamp(0, d.amount);
  bool isClosed(Debt d) => remainingOf(d) == 0;

  List<Installment> scheduleOf(Debt d) =>
      installments.where((i) => i.debtId == d.id).toList()..sort((a, b) => a.seq.compareTo(b.seq));

  /// How much of each installment is covered, filling them in order with the payments.
  Map<String, int> installmentCoverage(Debt d) {
    var pool = paidOf(d);
    final result = <String, int>{};
    for (final i in scheduleOf(d)) {
      final covered = pool >= i.amount ? i.amount : pool;
      result[i.id] = covered;
      pool -= covered;
    }
    return result;
  }

  /// Next unpaid due date and the amount still due for it.
  (DateTime, int)? nextDue(Debt d) {
    if (isClosed(d)) return null;
    if (d.mode == DebtMode.scheduled) {
      final cov = installmentCoverage(d);
      for (final i in scheduleOf(d)) {
        final left = i.amount - (cov[i.id] ?? 0);
        if (left > 0) return (i.dueDate, left);
      }
      return null;
    }
    if (d.dueDate != null) return (d.dueDate!, remainingOf(d));
    return null;
  }

  List<Debt> openDebts(DebtDirection dir) => debts.where((d) => d.direction == dir && !isClosed(d)).toList();

  int totalRemaining(DebtDirection dir) => openDebts(dir).fold(0, (s, d) => s + remainingOf(d));
}

/// A read-only snapshot of one space (used for reminders across all spaces).
class SpaceView with FinanceQueries {
  @override
  final List<Account> accounts;
  @override
  final List<Category> categories;
  @override
  final List<Txn> txns;
  @override
  final List<Debt> debts;
  @override
  final List<Installment> installments;
  SpaceView(this.accounts, this.categories, this.txns, this.debts, this.installments);
}

class AppState extends ChangeNotifier with FinanceQueries {
  final AppDatabase _db;
  AppState(this._db);

  AppDatabase get db => _db;

  // Every row on the phone, all spaces.
  List<Account> _allAccounts = [];
  List<Category> _allCategories = [];
  List<Txn> _allTxns = [];
  List<Txn> get allTxns => _allTxns;
  List<Debt> _allDebts = [];
  List<Installment> _allInstallments = [];

  // The current space only (what every screen shows).
  @override
  List<Account> accounts = [];
  @override
  List<Category> categories = [];
  @override
  List<Txn> txns = [];
  @override
  List<Debt> debts = [];
  @override
  List<Installment> installments = [];

  List<Budget> _allBudgets = [];
  List<Recurring> _allRecurring = [];
  List<Recurring> get allRecurring => _allRecurring;
  List<Goal> _allGoals = [];
  List<Budget> budgets = [];
  List<Recurring> recurring = [];
  List<Goal> goals = [];

  bool lockEnabled = false;

  Future<void> setLock(bool v) async {
    lockEnabled = v;
    await _db.setMeta('lock_enabled', v ? '1' : null);
    notifyListeners();
  }

  List<Space> spaces = [];
  String currentSpaceId = personalSpace;
  bool loaded = false;

  Space get currentSpace => spaces.firstWhere(
    (s) => s.id == currentSpaceId,
    orElse: () => const Space(id: personalSpace, name: 'شخصي', kind: 'personal'),
  );

  /// Called after every load so reminders always match the data (set in main).
  Future<void> Function(AppState)? onChanged;

  /// Called (debounced) after a local edit so it is uploaded (set in main).
  Future<void> Function()? onLocalEdit;
  Timer? _syncTimer;

  Future<void> load() async {
    _allAccounts = await _db.accounts();
    _allCategories = await _db.categories();
    _allTxns = await _db.transactions();
    _allDebts = await _db.debts();
    _allInstallments = await _db.installments();
    _allBudgets = await _db.budgets();
    _allRecurring = await _db.recurring();
    _allGoals = await _db.goals();
    spaces = await _db.spaces();
    lockEnabled = await _db.getMeta('lock_enabled') == '1';
    final saved = await _db.getMeta('current_space');
    currentSpaceId = spaces.any((s) => s.id == saved)
        ? saved!
        : spaces.firstWhere((s) => s.kind == 'personal', orElse: () => spaces.first).id;
    _filter();
    loaded = true;
    notifyListeners();
    await onChanged?.call(this);
  }

  void _filter() {
    final v = viewOf(currentSpaceId);
    accounts = v.accounts;
    categories = v.categories;
    txns = v.txns;
    debts = v.debts;
    installments = v.installments;
    budgets = _allBudgets.where((x) => x.spaceId == currentSpaceId).toList();
    recurring = _allRecurring.where((x) => x.spaceId == currentSpaceId).toList();
    goals = _allGoals.where((x) => x.spaceId == currentSpaceId).toList();
  }

  SpaceView viewOf(String spaceId) => SpaceView(
    _allAccounts.where((x) => x.spaceId == spaceId).toList(),
    _allCategories.where((x) => x.spaceId == spaceId).toList(),
    _allTxns.where((x) => x.spaceId == spaceId).toList(),
    _allDebts.where((x) => x.spaceId == spaceId).toList(),
    _allInstallments.where((x) => x.spaceId == spaceId).toList(),
  );

  Future<void> switchSpace(String id) async {
    currentSpaceId = id;
    await _db.setMeta('current_space', id);
    _filter();
    notifyListeners();
  }

  /// Shows a notification (set in main); used for budget warnings.
  void Function(String title, String body)? onAlert;

  // ---------------- budgets ----------------

  Budget? budgetFor(String? categoryId) {
    for (final b in budgets) {
      if (b.categoryId == categoryId) return b;
    }
    return null;
  }

  int spentIn(String categoryId, DateTime month) =>
      txnsInMonth(month)
          .where((t) => t.kind == TxnKind.expense && t.categoryId == categoryId)
          .fold(0, (s, t) => s + t.amount);

  /// Budgets at or above 80% this month, most used first.
  List<(Budget, int)> budgetsNearLimit() {
    final now = DateTime.now();
    final list = [
      for (final b in budgets)
        if (spentIn(b.categoryId, now) >= b.amount * 0.8) (b, spentIn(b.categoryId, now)),
    ]..sort((a, b) => (b.$2 / b.$1.amount).compareTo(a.$2 / a.$1.amount));
    return list;
  }

  void _checkBudget(Txn t, int before) {
    if (t.kind != TxnKind.expense || t.categoryId == null) return;
    final b = budgetFor(t.categoryId);
    if (b == null) return;
    final now = DateTime.now();
    if (t.date.year != now.year || t.date.month != now.month) return;
    final after = spentIn(t.categoryId!, now);
    final name = category(t.categoryId)?.name ?? '';
    if (before < b.amount && after >= b.amount) {
      onAlert?.call('تجاوزت ميزانية $name', 'صرفت ${formatMoney(after)} من ${formatMoney(b.amount)} هذا الشهر');
    } else if (before < b.amount * 0.8 && after >= b.amount * 0.8) {
      onAlert?.call('اقتربت من حد ميزانية $name', 'صرفت ${formatMoney(after)} من ${formatMoney(b.amount)} هذا الشهر');
    }
  }

  Future<void> saveBudget(Budget b) async {
    await _db.saveBudget(b, currentSpaceId);
    await _afterLocalChange();
  }

  Future<void> deleteBudget(String id) async {
    await _db.deleteBudget(id);
    await _afterLocalChange();
  }

  // ---------------- recurring ----------------

  Future<void> saveRecurring(Recurring r) async {
    await _db.saveRecurring(r, currentSpaceId);
    await runRecurring();
    await _afterLocalChange();
  }

  Future<void> deleteRecurring(String id) async {
    await _db.deleteRecurring(id);
    await _afterLocalChange();
  }

  /// Creates every recurring transaction that has come due (in all spaces).
  /// Returns how many were created.
  Future<int> runRecurring() async {
    final today = DateTime.now();
    final end = DateTime(today.year, today.month, today.day);
    var created = 0;
    for (final r in await _db.recurring()) {
      if (!r.active) continue;
      if (r.confirm) {
        // An unpaid occurrence becomes arrears once the next one arrives.
        var b = r;
        var guard = 0;
        while (guard++ < 500) {
          final following = b.after(b.nextDate);
          if (following.isAfter(end)) break;
          if (b.snoozeDate != null && !b.snoozeDate!.isBefore(following)) break;
          b = b.copyWith(arrears: b.arrears + b.remaining, partial: 0, nextDate: following, clearSnooze: true);
        }
        if (!identical(b, r)) await _db.saveRecurring(b, r.spaceId);
        continue;
      }
      var next = r.nextDate;
      var guard = 0;
      while (!next.isAfter(end) && guard++ < 500) {
        if (await _db.insertTxnIfMissing(
          Txn(
            id: 'r-${r.id}-${dayString(next)}',
            kind: r.kind,
            amount: r.amount,
            accountId: r.accountId,
            toAccountId: r.kind == TxnKind.transfer ? r.toAccountId : null,
            categoryId: r.kind == TxnKind.transfer ? null : r.categoryId,
            date: next,
            note: r.note,
          ),
          r.spaceId,
        )) {
          created++;
        }
        next = r.after(next);
      }
      if (next != r.nextDate) await _db.saveRecurring(r.copyWith(nextDate: next), r.spaceId);
    }
    return created;
  }

  /// Bills waiting for the owner's confirmation: with arrears, overdue, or due
  /// within [days]. Most urgent first.
  List<Recurring> billsDue({int days = 3}) {
    final now = DateTime.now();
    final limit = DateTime(now.year, now.month, now.day + days);
    return recurring.where((r) => r.active && r.confirm && (r.arrears > 0 || !r.dueDate.isAfter(limit))).toList()
      ..sort(compareBills);
  }

  /// Urgency order: overdue or with arrears first, then by due date.
  static int compareBills(Recurring a, Recurring b) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    bool late(Recurring r) => r.arrears > 0 || r.dueDate.isBefore(today);
    if (late(a) != late(b)) return late(a) ? -1 : 1;
    return a.dueDate.compareTo(b.dueDate);
  }

  Future<void> _billTxn(Recurring r, String id, int amount, DateTime? paidOn, String? accountId) {
    final when = paidOn ?? DateTime.now();
    return saveTxn(
      Txn(
        id: id,
        kind: r.kind,
        amount: amount,
        accountId: accountId ?? r.accountId,
        toAccountId: r.kind == TxnKind.transfer ? r.toAccountId : null,
        categoryId: r.kind == TxnKind.transfer ? null : r.categoryId,
        date: DateTime(when.year, when.month, when.day),
        note: r.note,
      ),
    );
  }

  /// Pays what is left of the current occurrence and moves to the next one.
  /// The next date follows the original schedule, not the day it was paid.
  Future<void> markBillPaid(Recurring r, {int? amount, DateTime? paidOn, String? accountId}) async {
    final base = 'r-${r.id}-${dayString(r.nextDate)}';
    await _billTxn(r, r.partial == 0 ? base : '$base-final', amount ?? r.remaining, paidOn, accountId);
    await _db.saveRecurring(r.copyWith(nextDate: r.after(r.nextDate), clearSnooze: true, partial: 0), r.spaceId);
    await _afterLocalChange();
  }

  /// Pays part of the current occurrence. What stays unpaid when the next
  /// occurrence arrives becomes arrears.
  Future<void> payBillPartly(Recurring r, int amount, {DateTime? paidOn, String? accountId}) async {
    if (amount >= r.remaining) return markBillPaid(r, amount: amount, paidOn: paidOn, accountId: accountId);
    final id = 'r-${r.id}-${dayString(r.nextDate)}-p${DateTime.now().millisecondsSinceEpoch}';
    await _billTxn(r, id, amount, paidOn, accountId);
    await _db.saveRecurring(r.copyWith(partial: r.partial + amount), r.spaceId);
    await _afterLocalChange();
  }

  /// Pays off (part of) the arrears.
  Future<void> payBillArrears(Recurring r, int amount, {DateTime? paidOn, String? accountId}) async {
    final id = 'r-${r.id}-arrears-${DateTime.now().millisecondsSinceEpoch}';
    await _billTxn(r, id, amount, paidOn, accountId);
    final left = r.arrears - amount;
    await _db.saveRecurring(r.copyWith(arrears: left < 0 ? 0 : left), r.spaceId);
    await _afterLocalChange();
  }

  /// Moves the current occurrence to a later date (reminded again then).
  Future<void> postponeBill(Recurring r, DateTime to) async {
    await _db.saveRecurring(r.copyWith(snoozeDate: DateTime(to.year, to.month, to.day)), r.spaceId);
    await _afterLocalChange();
  }

  /// Skips the current occurrence without recording anything.
  Future<void> skipBill(Recurring r) async {
    await _db.saveRecurring(r.copyWith(nextDate: r.after(r.nextDate), clearSnooze: true, partial: 0), r.spaceId);
    await _afterLocalChange();
  }

  /// What the rest of this month still holds: recurring payments not yet made
  /// (including arrears), expected recurring income, and the balance after both.
  ({int dueOut, int dueIn, int balanceAfter}) monthOutlook() {
    final now = DateTime.now();
    final monthEnd = DateTime(now.year, now.month + 1, 0);
    var dueOut = 0, dueIn = 0;
    for (final r in recurring.where((r) => r.active && r.kind != TxnKind.transfer)) {
      var owed = r.arrears;
      var d = r.nextDate;
      var first = true;
      var guard = 0;
      while (!d.isAfter(monthEnd) && guard++ < 60) {
        owed += first ? r.remaining : r.amount;
        first = false;
        d = r.after(d);
      }
      if (r.kind == TxnKind.expense) {
        dueOut += owed;
      } else {
        dueIn += owed;
      }
    }
    return (dueOut: dueOut, dueIn: dueIn, balanceAfter: totalBalance - dueOut + dueIn);
  }

  // ---------------- goals ----------------

  int goalProgress(Goal g) => g.accountId != null && account(g.accountId) != null ? balanceOf(g.accountId!) : g.saved;

  Future<void> saveGoal(Goal g) async {
    await _db.saveGoal(g, currentSpaceId);
    await _afterLocalChange();
  }

  Future<void> deleteGoal(String id) async {
    await _db.deleteGoal(id);
    await _afterLocalChange();
  }

  // ---------------- insights ----------------

  /// Expense categories that changed notably compared with the previous month.
  List<({Category category, int now, int before})> monthInsights(DateTime month) {
    final prev = DateTime(month.year, month.month - 1);
    final cur = {for (final e in byCategory(txnsInMonth(month), TxnKind.expense)) e.key.id: e};
    final old = {for (final e in byCategory(txnsInMonth(prev), TxnKind.expense)) e.key.id: e.value};
    final out = <({Category category, int now, int before})>[];
    for (final e in cur.values) {
      final before = old[e.key.id] ?? 0;
      if (before == 0 || (e.value - before).abs() * 100 >= before * 30) {
        if (e.value >= 5000 || before >= 5000) out.add((category: e.key, now: e.value, before: before));
      }
    }
    for (final entry in old.entries) {
      if (!cur.containsKey(entry.key) && entry.value >= 5000) {
        final c = category(entry.key);
        if (c != null) out.add((category: c, now: 0, before: entry.value));
      }
    }
    out.sort((a, b) => (b.now - b.before).abs().compareTo((a.now - a.before).abs()));
    return out.take(5).toList();
  }

  Future<void> _afterLocalChange() async {
    await load();
    _syncTimer?.cancel();
    if (onLocalEdit != null) {
      _syncTimer = Timer(const Duration(seconds: 2), () => onLocalEdit!());
    }
  }

  // ---------------- edits (always into the current space) ----------------

  Future<void> saveTxn(Txn t) async {
    final before = t.categoryId == null ? 0 : spentIn(t.categoryId!, DateTime.now());
    final old = txns.where((x) => x.id == t.id).firstOrNull;
    final adjusted = old != null && old.categoryId == t.categoryId && old.kind == TxnKind.expense
        ? before - old.amount
        : before;
    await _db.saveTxn(t, currentSpaceId);
    if (t.kind == TxnKind.transfer || old?.kind == TxnKind.transfer) await _applyTransferFee(t);
    await _afterLocalChange();
    _checkBudget(t, adjusted);
  }

  Future<void> deleteTxn(String id) async {
    await _db.deleteTxn(id);
    if (_allTxns.any((x) => x.id == 'fee-$id')) await _db.deleteTxn('fee-$id');
    await _afterLocalChange();
  }

  // ---------------- transfer fees ----------------

  /// Bank transfer fee: 0.58 SAR up to 500 SAR, 1.15 SAR above. None when cash is involved.
  int? transferFeeFor(String? fromId, String? toId, int amount) {
    final from = account(fromId), to = account(toId);
    if (from == null || to == null) return null;
    if (from.type == AccountType.cash || to.type == AccountType.cash) return null;
    return amount <= 50000 ? 58 : 115;
  }

  /// Keeps the fee expense of a transfer in step with it (id `fee-<transfer id>`).
  Future<void> _applyTransferFee(Txn t) async {
    final feeId = 'fee-${t.id}';
    final fee = t.kind == TxnKind.transfer ? transferFeeFor(t.accountId, t.toAccountId, t.amount) : null;
    final exists = _allTxns.any((x) => x.id == feeId);
    if (fee == null) {
      if (exists) await _db.deleteTxn(feeId);
      return;
    }
    await _db.saveTxn(
      Txn(
        id: feeId,
        kind: TxnKind.expense,
        amount: fee,
        accountId: t.accountId,
        categoryId: await _feeCategoryId(),
        date: t.date,
        note: 'رسوم تحويل',
      ),
      currentSpaceId,
    );
  }

  Future<String> _feeCategoryId() async {
    const name = 'رسوم بنكية';
    final found = categories.where((c) => c.kind == TxnKind.expense && c.name == name).firstOrNull;
    if (found != null) return found.id;
    final c = Category(id: newId(), name: name, kind: TxnKind.expense, icon: 'bank', color: 0xFF607D8B);
    await _db.saveCategory(c, currentSpaceId);
    categories = [...categories, c];
    return c.id;
  }

  // ---------------- income shared with others ----------------

  /// Records income of which only [mine] is the owner's; the rest becomes a
  /// debt owed to a person named after the category (e.g. "العمل الحر").
  Future<void> saveSharedIncome(Txn income, int othersPart) async {
    final mine = income.amount - othersPart;
    if (mine > 0) {
      await saveTxn(
        Txn(
          id: income.id,
          kind: income.kind,
          amount: mine,
          accountId: income.accountId,
          categoryId: income.categoryId,
          date: income.date,
          note: income.note,
          receipt: income.receipt,
        ),
      );
    }
    final who = category(income.categoryId)?.name ?? 'دخل مشترك';
    final existing = debts.where((d) => d.direction == DebtDirection.iOwe && d.person == who).toList()
      ..sort((a, b) => b.startDate.compareTo(a.startDate));
    if (existing.isNotEmpty) {
      await addToDebt(existing.first, othersPart, income.accountId, income.date, income.note);
      return;
    }
    await saveDebt(
      Debt(
        id: newId(),
        direction: DebtDirection.iOwe,
        person: who,
        amount: othersPart,
        mode: DebtMode.lump,
        startDate: income.date,
        note: income.note.isEmpty ? 'من دخل ${formatShortDate(income.date)}' : income.note,
      ),
      const [],
      accountId: income.accountId,
    );
  }

  Future<void> saveAccount(Account a) async {
    await _db.saveAccount(a, currentSpaceId);
    await _afterLocalChange();
  }

  /// Returns false when the account has transactions (archive it instead).
  Future<bool> deleteAccount(String id) async {
    if (await _db.accountInUse(id)) return false;
    await _db.deleteAccount(id);
    await _afterLocalChange();
    return true;
  }

  Future<void> saveCategory(Category c) async {
    await _db.saveCategory(c, currentSpaceId);
    await _afterLocalChange();
  }

  Future<void> deleteCategory(String id) async {
    await _db.deleteCategory(id);
    await _afterLocalChange();
  }

  // ---------------- debts ----------------

  /// Splits [total] into [count] monthly installments; the last one absorbs rounding.
  static List<Installment> buildSchedule(String debtId, int total, int count, DateTime first) {
    final base = total ~/ count;
    return [
      for (var k = 0; k < count; k++)
        Installment(
          id: newId(),
          debtId: debtId,
          seq: k + 1,
          dueDate: _addMonths(first, k),
          amount: k == count - 1 ? total - base * (count - 1) : base,
        ),
    ];
  }

  static DateTime _addMonths(DateTime d, int months) {
    final y = d.year + (d.month - 1 + months) ~/ 12;
    final m = (d.month - 1 + months) % 12 + 1;
    final lastDay = DateTime(y, m + 1, 0).day;
    return DateTime(y, m, d.day > lastDay ? lastDay : d.day);
  }

  /// Saves a debt. When [accountId] is given, the money is recorded as leaving
  /// (lent) or entering (borrowed) that account on the start date.
  /// Adds [amount] to an existing debt and records when (shown in its history).
  Future<void> addToDebt(Debt d, int amount, String accountId, DateTime date, String note) async {
    await _db.saveDebtRow(d.copyWith(amount: d.amount + amount), currentSpaceId);
    await _db.saveTxn(
      Txn(
        id: 'add-${d.id}-${DateTime.now().microsecondsSinceEpoch}',
        kind: d.openingKind,
        amount: amount,
        accountId: accountId,
        date: date,
        note: note.isEmpty ? 'إضافة من دخل ${formatShortDate(date)}' : note,
        debtId: d.id,
      ),
      currentSpaceId,
    );
    await _afterLocalChange();
  }

  /// Undoes one addition to a debt.
  Future<void> removeDebtIncrease(Debt d, Txn t) async {
    await _db.deleteTxn(t.id);
    await _db.saveDebtRow(d.copyWith(amount: d.amount - t.amount), currentSpaceId);
    await _afterLocalChange();
  }

  Future<void> saveDebt(Debt d, List<Installment> schedule, {String? accountId}) async {
    await _db.saveDebt(d, schedule, currentSpaceId);
    final existing = openingTxnOf(d);
    if (accountId == null) {
      if (existing != null) await _db.deleteTxn(existing.id);
    } else {
      await _db.saveTxn(
        Txn(
          id: existing?.id ?? newId(),
          kind: d.openingKind,
          amount: d.amount - increasesOf(d).fold<int>(0, (a, t) => a + t.amount),
          accountId: accountId,
          date: d.startDate,
          note: d.note,
          debtId: d.id,
        ),
        currentSpaceId,
      );
    }
    await _afterLocalChange();
  }

  Future<void> addPayment(Debt d, int amount, String accountId, DateTime date, String note) => saveTxn(
    Txn(id: newId(), kind: d.paymentKind, amount: amount, accountId: accountId, date: date, note: note, debtId: d.id),
  );

  Future<void> deleteDebt(String id) async {
    await _db.deleteDebt(id);
    await _afterLocalChange();
  }
}
