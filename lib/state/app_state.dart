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

  Txn? openingTxnOf(Debt d) {
    for (final t in txns) {
      if (t.debtId == d.id && t.kind == d.openingKind) return t;
    }
    return null;
  }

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
    spaces = await _db.spaces();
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

  Future<void> _afterLocalChange() async {
    await load();
    _syncTimer?.cancel();
    if (onLocalEdit != null) {
      _syncTimer = Timer(const Duration(seconds: 2), () => onLocalEdit!());
    }
  }

  // ---------------- edits (always into the current space) ----------------

  Future<void> saveTxn(Txn t) async {
    await _db.saveTxn(t, currentSpaceId);
    await _afterLocalChange();
  }

  Future<void> deleteTxn(String id) async {
    await _db.deleteTxn(id);
    await _afterLocalChange();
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
          amount: d.amount,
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
