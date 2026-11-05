import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../data/db.dart';
import '../data/models.dart';

/// Holds everything in memory (personal data stays small) and recomputes
/// balances from transactions, so a balance can never drift out of sync.
class AppState extends ChangeNotifier {
  final AppDatabase _db;
  AppState(this._db);

  List<Account> accounts = [];
  List<Category> categories = [];
  List<Txn> txns = [];
  bool loaded = false;

  Future<void> load() async {
    accounts = await _db.accounts();
    categories = await _db.categories();
    txns = await _db.transactions();
    loaded = true;
    notifyListeners();
  }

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

  List<Category> categoriesOf(TxnKind kind) =>
      categories.where((c) => c.kind == kind).toList();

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
      }
    }
    return total;
  }

  int get totalBalance =>
      accounts.fold(0, (sum, a) => sum + balanceOf(a.id));

  List<Txn> txnsInMonth(DateTime month) => txns
      .where((t) => t.date.year == month.year && t.date.month == month.month)
      .toList();

  int sumOf(Iterable<Txn> list, TxnKind kind) => list
      .where((t) => t.kind == kind)
      .fold(0, (s, t) => s + t.amount);

  /// Expense (or income) totals per category, largest first.
  List<MapEntry<Category, int>> byCategory(Iterable<Txn> list, TxnKind kind) {
    final totals = <String, int>{};
    for (final t in list.where((t) => t.kind == kind)) {
      final key = t.categoryId ?? '';
      totals[key] = (totals[key] ?? 0) + t.amount;
    }
    final entries = <MapEntry<Category, int>>[];
    totals.forEach((id, v) {
      final c = category(id) ??
          Category(id: id, name: 'غير مصنف', kind: kind, icon: 'other_out', color: 0xFF9E9E9E);
      entries.add(MapEntry(c, v));
    });
    entries.sort((a, b) => b.value.compareTo(a.value));
    return entries;
  }

  Future<void> saveTxn(Txn t) async {
    await _db.saveTxn(t);
    await load();
  }

  Future<void> deleteTxn(String id) async {
    await _db.deleteTxn(id);
    await load();
  }

  Future<void> saveAccount(Account a) async {
    await _db.saveAccount(a);
    await load();
  }

  /// Returns false when the account has transactions (archive it instead).
  Future<bool> deleteAccount(String id) async {
    if (await _db.accountInUse(id)) return false;
    await _db.deleteAccount(id);
    await load();
    return true;
  }

  Future<void> saveCategory(Category c) async {
    await _db.saveCategory(c);
    await load();
  }

  Future<void> deleteCategory(String id) async {
    await _db.deleteCategory(id);
    await load();
  }
}
