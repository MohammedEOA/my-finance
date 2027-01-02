import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show ChangeNotifier, VoidCallback, mapEquals;

import '../data/db.dart';
import '../data/models.dart';
import '../data/purchases.dart';
import '../data/specs.dart';
import '../util/bank_sms.dart';
import '../util/error_log.dart';
import '../util/format.dart';
import 'forecast.dart';
import 'freelance.dart';
import 'statement.dart';
import 'insights.dart';
import 'prefs.dart';
import 'reports.dart';
import 'requests.dart';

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

  /// False on the phones of family members other than the freelance owner.
  bool get freelanceVisible => true;

  /// Categories to pick from; the freelance one only for its owner (see prefs.dart).
  List<Category> categoriesOf(TxnKind kind) =>
      categories.where((c) => c.kind == kind && (c.icon != 'freelance' || freelanceVisible)).toList();

  List<Txn>? _balTxns;
  List<Account>? _balAccounts;
  Map<String, int> _balances = const {};

  /// Balances of all accounts, worked out once per change of the data (not
  /// once per account per screen).
  int balanceOf(String accountId) {
    if (!identical(_balTxns, txns) || !identical(_balAccounts, accounts)) {
      final m = {for (final a in accounts) a.id: a.openingBalance};
      void add(String? id, int v) {
        if (id != null && m.containsKey(id)) m[id] = m[id]! + v;
      }

      for (final t in txns) {
        switch (t.kind) {
          case TxnKind.income || TxnKind.debtIn:
            add(t.accountId, t.amount);
          case TxnKind.expense || TxnKind.debtOut:
            add(t.accountId, -t.amount);
          case TxnKind.transfer:
            add(t.accountId, -t.amount);
            add(t.toAccountId, t.amount);
        }
      }
      _balances = m;
      _balTxns = txns;
      _balAccounts = accounts;
    }
    return _balances[accountId] ?? 0;
  }

  int get totalBalance => accounts.fold(0, (sum, a) => sum + balanceOf(a.id));

  List<Txn> txnsInMonth(DateTime month) =>
      txns.where((t) => t.month.year == month.year && t.month.month == month.month).toList();

  /// Recorded on a day of [month] (by date, whatever month they count for): the transactions list.
  List<Txn> txnsDatedIn(DateTime month) =>
      txns.where((t) => t.date.year == month.year && t.date.month == month.month).toList();

  /// A salary (an income whose category says «راتب») in the last 7 days of a
  /// month counts for the next month; null otherwise.
  DateTime? autoMonth(TxnKind kind, String? categoryId, DateTime date) {
    if (kind != TxnKind.income || !(category(categoryId)?.name.contains('راتب') ?? false)) return null;
    final last = DateTime(date.year, date.month + 1, 0).day;
    return date.day > last - 7 ? DateTime(date.year, date.month + 1) : null;
  }

  bool isAdjustment(Txn t) => t.id.startsWith('adj-') || category(t.categoryId)?.name == AppState.adjustmentName;

  int sumOf(Iterable<Txn> list, TxnKind kind) =>
      list.where((t) => t.kind == kind && !isAdjustment(t)).fold(0, (s, t) => s + t.amount);

  /// Expense (or income) totals per category, largest first.
  List<MapEntry<Category, int>> byCategory(Iterable<Txn> list, TxnKind kind) {
    final totals = <String, int>{};
    for (final t in list.where((t) => t.kind == kind && !isAdjustment(t))) {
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

  List<Txn>? _byDebtFor;
  Map<String, List<Txn>> _byDebt = const {};

  /// Transactions of one debt (indexed once per change of the data).
  List<Txn> txnsOfDebt(String debtId) {
    if (!identical(_byDebtFor, txns)) {
      final m = <String, List<Txn>>{};
      for (final t in txns) {
        if (t.debtId != null) (m[t.debtId!] ??= []).add(t);
      }
      _byDebt = m;
      _byDebtFor = txns;
    }
    return _byDebt[debtId] ?? const [];
  }

  List<Txn> paymentsOf(Debt d) => txnsOfDebt(d.id).where((t) => t.kind == d.paymentKind).toList();

  /// The transaction that created the debt (increases have ids starting "add-").
  Txn? openingTxnOf(Debt d) {
    for (final t in txnsOfDebt(d.id)) {
      if (t.kind == d.openingKind && !t.id.startsWith('add-')) return t;
    }
    return null;
  }

  /// Later additions to the same debt, oldest first.
  List<Txn> increasesOf(Debt d) =>
      txnsOfDebt(d.id).where((t) => t.kind == d.openingKind && t.id.startsWith('add-')).toList()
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
    if (d.payWeekday != null) {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      return (DateTime(today.year, today.month, today.day + (d.payWeekday! - today.weekday + 7) % 7), remainingOf(d));
    }
    if (d.dueDate != null) return (d.dueDate!, remainingOf(d));
    return null;
  }

  /// What is still due on a debt up to [until] (installments, or the whole
  /// remaining amount when its due date or pay day falls before then).
  int dueOnDebtBy(Debt d, DateTime until) {
    if (isClosed(d)) return 0;
    if (d.mode == DebtMode.scheduled) {
      final cov = installmentCoverage(d);
      return scheduleOf(d).where((i) => !i.dueDate.isAfter(until)).fold(0, (s, i) => s + (i.amount - (cov[i.id] ?? 0)));
    }
    if (d.plan.isNotEmpty) {
      // Follows the payment plan: what is planned for the months up to [until].
      final now = DateTime.now();
      var due = 0;
      for (var m = DateTime(now.year, now.month); !m.isAfter(until); m = DateTime(m.year, m.month + 1)) {
        due += plannedLeft(d, m);
      }
      return due.clamp(0, remainingOf(d));
    }
    final next = nextDue(d);
    return next != null && !next.$1.isAfter(until) ? next.$2 : 0;
  }

  static String monthKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';

  int paidInMonth(Debt d, DateTime month) =>
      paymentsOf(d)
          .where((t) => t.date.year == month.year && t.date.month == month.month)
          .fold(0, (s, t) => s + t.amount);

  /// What the plan still expects in [month] (this month: less what was already paid in it).
  /// The debt's payment plan; a debt with a due date and no plan of its own
  /// is planned in full for that month (overdue: this month).
  Map<String, int> planOf(Debt d) {
    if (d.plan.isNotEmpty || d.mode == DebtMode.scheduled || d.dueDate == null || isClosed(d)) return d.plan;
    final now = DateTime.now();
    final cur = DateTime(now.year, now.month);
    final due = DateTime(d.dueDate!.year, d.dueDate!.month);
    final m = due.isBefore(cur) ? cur : due;
    return {monthKey(m): remainingOf(d) + (m == cur ? paidInMonth(d, cur) : 0)};
  }

  int plannedLeft(Debt d, DateTime month) {
    final p = planOf(d)[monthKey(month)] ?? 0;
    final now = DateTime.now();
    if (month.year == now.year && month.month == now.month) return (p - paidInMonth(d, month)).clamp(0, p);
    return p;
  }

  /// What stays unpaid after every planned month from this one on.
  int leftAfterPlan(Debt d) {
    final now = DateTime.now();
    final cur = monthKey(now);
    var planned = 0;
    for (final e in planOf(d).entries) {
      if (e.key.compareTo(cur) < 0) continue;
      planned += e.key == cur ? plannedLeft(d, DateTime(now.year, now.month)) : e.value;
    }
    return remainingOf(d) - planned;
  }

  List<Debt> openDebts(DebtDirection dir) => debts.where((d) => d.direction == dir && !isClosed(d)).toList();

  int totalRemaining(DebtDirection dir) => openDebts(dir).fold(0, (s, d) => s + remainingOf(d));

  /// Money kept for others (أمانات) still not handed over: all of it, or what
  /// sits in [accountId] (put in there less handed over from there).
  /// Trust money still to hand over. For one account: what came into it,
  /// less what was handed over from it; a hand-over from another account is
  /// taken from the accounts that received it, in proportion, so the
  /// accounts never hold more trust than is still owed.
  int trustHeld([String? accountId]) {
    var total = 0;
    for (final d in debts) {
      if (!d.trust || d.direction != DebtDirection.iOwe || isClosed(d)) continue;
      final left = remainingOf(d);
      if (accountId == null) {
        total += left;
        continue;
      }
      final net = <String, int>{};
      for (final t in txnsOfDebt(d.id)) {
        if (t.kind == d.openingKind) net[t.accountId] = (net[t.accountId] ?? 0) + t.amount;
        if (t.kind == d.paymentKind) net[t.accountId] = (net[t.accountId] ?? 0) - t.amount;
      }
      final here = net[accountId] ?? 0;
      if (here <= 0 || left <= 0) continue;
      final positive = net.values.where((v) => v > 0).fold(0, (a, b) => a + b);
      if (positive <= left) {
        total += here;
        continue;
      }
      // Round the cumulative shares so the accounts add up to the exact remainder.
      var preceding = 0;
      for (final entry in net.entries) {
        if (entry.value > 0 && entry.key.compareTo(accountId) < 0) preceding += entry.value;
      }
      total += ((preceding + here) * left ~/ positive) - (preceding * left ~/ positive);
    }
    return total;
  }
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
  @override
  bool get freelanceVisible => showFreelance;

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

  List<ShopItem> _allShop = [];
  List<ShopBrand> _allBrands = [];

  /// Products and brands of every space (the lists of each family space).
  List<ShopItem> get allShopItems => _allShop;
  List<ShopBrand> get allShopBrands => _allBrands;
  List<WishItem> _allWish = [];
  List<CarPart> _allParts = [];
  List<CarLog> _allCarLogs = [];
  List<ShopPurchase> _allHistory = [];
  List<ShopPurchase> shopHistory = [];
  List<ShopItem> shopItems = [];

  /// Extra lines of products bought in a second brand this time (`<item>~<brand>`).
  List<ShopItem> _brandLines = [];
  List<ShopBrand> shopBrands = [];
  List<WishItem> wishlist = [];

  /// Specs guides (what to look for and the candidates), personal.
  List<SpecProduct> specs = [];
  List<CarPart> carParts = [];
  List<CarLog> carLogs = [];

  bool lockEnabled = false;

  /// Small choices of this phone (look, tabs, home cards); see `prefs.dart`.
  Map<String, String> prefs = {};

  /// Tells the screens something kept outside the tables changed.
  void changed() => notifyListeners();

  Future<void> setPref(String key, String? value) async {
    if (value == null) {
      prefs.remove(key);
    } else {
      prefs[key] = value;
    }
    await _db.setMeta('prefs', jsonEncode(prefs));
    notifyListeners();
  }

  /// How long the app may stay in the background before it asks again.
  int lockMinutes = 5;
  Duration get lockAfter => Duration(minutes: lockMinutes);

  Future<void> setLockMinutes(int v) async {
    lockMinutes = v;
    await _db.setMeta('lock_minutes', '$v');
    notifyListeners();
  }

  /// When the app last went to the background unlocked (kept across restarts).
  Future<void> markAway(DateTime t) => _db.setMeta('lock_away_at', t.toIso8601String());

  Future<DateTime?> lockAwayAt() async => DateTime.tryParse(await _db.getMeta('lock_away_at') ?? '');

  /// Shopping-only mode: the app shows just the shopping list (for family members).
  bool simpleMode = false;

  /// Whether this phone already chose between the full app and shopping only.
  bool modeChosen = true;

  Future<void> setSimpleMode(bool v) async {
    simpleMode = v;
    modeChosen = true;
    await _db.setMeta('simple_mode', v ? '1' : '0');
    notifyListeners();
  }

  /// Display names of the people I share spaces with (username → name), from the server.
  Map<String, String> people = {};

  /// The name shown for a username (its display name when set).
  String nameOf(String username) {
    final n = people[username];
    return n == null || n.trim().isEmpty ? username : n;
  }

  String get myName => nameOf(me);

  Future<void> setPeople(Map<String, String> v) async {
    if (mapEquals(people, v)) return;
    people = v;
    await _db.setMeta('people', jsonEncode(v));
    notifyListeners();
  }

  /// Background of each shopping list on this phone only (style number, or a picture).
  final Map<String, int> _bgStyle = {};
  final Map<String, String> _bgImage = {};

  /// By default each family list gets a different background (the first one plain).
  int listBgStyle(String spaceId) => _bgStyle[spaceId] ?? listSpaces.indexWhere((x) => x.id == spaceId).clamp(0, 99);
  String? listBgImage(String spaceId) => _bgImage[spaceId];

  Future<void> setListBg(String spaceId, {int? style, String? image, bool clearImage = false}) async {
    if (style != null) {
      _bgStyle[spaceId] = style;
      await _db.setMeta('bg_style_$spaceId', '$style');
    }
    if (image != null || clearImage) {
      if (image == null) {
        _bgImage.remove(spaceId);
      } else {
        _bgImage[spaceId] = image;
      }
      await _db.setMeta('bg_img_$spaceId', image);
    }
    notifyListeners();
  }

  /// The family space whose shopping list is shown (each family space has its own lists).
  String? _listChoice;

  List<Space> get listSpaces => spaces.where((s) => s.isFamily).toList();

  Future<void> selectListSpace(String id) async {
    _listChoice = id;
    await _db.setMeta('list_space', id);
    _filter();
    notifyListeners();
  }

  Future<void> setLock(bool v) async {
    lockEnabled = v;
    await _db.setMeta('lock_enabled', v ? '1' : null);
    notifyListeners();
    await onWidgetPrivacyChanged?.call(this);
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
  Future<void> Function(AppState)? onWidgetPrivacyChanged;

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
    await _loadBillCarry();
    _allGoals = await _db.goals();
    _allShop = await _db.shopItems();
    _allBrands = await _db.shopBrands();
    _allWish = await _db.wishlist();
    specs = [for (final raw in (await _db.specRows()).values) ?SpecProduct.decode(raw)];
    _allParts = await _db.carParts();
    _allCarLogs = await _db.carLogs();
    _allHistory = await _db.shopHistory();
    spaces = await _db.spaces();
    await _wishToPersonal();
    lockEnabled = await _db.getMeta('lock_enabled') == '1';
    try {
      final raw = await _db.getMeta('prefs');
      prefs = raw == null ? {} : (jsonDecode(raw) as Map).map((k, v) => MapEntry(k as String, '$v'));
    } catch (e, st) {
      logError('prefs', e, st);
    }
    await moveTabsOnce();
    await keepFreelanceIfUsed();
    amountsHidden = prefs['hide_amounts'] == '1';
    await loadStatements(); // bank statements: their own file, out of backups
    lockMinutes = int.tryParse(await _db.getMeta('lock_minutes') ?? '') ?? 5;
    final mode = await _db.getMeta('simple_mode');
    simpleMode = mode == '1';
    // A phone that already has money data is the owner's: never ask it.
    modeChosen = mode != null || _allTxns.isNotEmpty || _allDebts.isNotEmpty;
    _listChoice = await _db.getMeta('list_space');
    for (final sp in spaces) {
      final st = int.tryParse(await _db.getMeta('bg_style_${sp.id}') ?? '');
      if (st != null) _bgStyle[sp.id] = st;
      final img = await _db.getMeta('bg_img_${sp.id}');
      if (img != null) _bgImage[sp.id] = img;
    }
    try {
      final raw = await _db.getMeta('people');
      people = raw == null ? {} : (jsonDecode(raw) as Map).map((k, v) => MapEntry(k as String, '$v'));
    } catch (_) {
      people = {};
    }
    final saved = await _db.getMeta('current_space');
    currentSpaceId = spaces.any((s) => s.id == saved)
        ? saved!
        : spaces.firstWhere((s) => s.kind == 'personal', orElse: () => spaces.first).id;
    if (currentSpace.isFamily && !hasMoneyData(currentSpaceId)) {
      currentSpaceId = spaces.firstWhere((s) => s.kind == 'personal', orElse: () => spaces.first).id;
    }
    _filter();
    loaded = true;
    notifyListeners();
    try {
      await recordOutlook();
      await recordPlan();
      await sendMonthSummary();
      await remindZakat();
    } catch (e, st) {
      logError('load', e, st);
    }
    await _notifyRequests();
    await notifyCancels();
    await trackRequestTimes();
    await onChanged?.call(this);
  }

  List<Txn>? _balFor;
  Map<String, int> _balAfter = {};

  /// Balance of an account right after the transaction (like a bank statement):
  /// [accountId] when given (a transfer touches two), else the one it is from.
  /// Transactions of the same day keep their order (their hour, else when entered).
  int? balanceAfter(Txn t, {String? accountId}) {
    if (!identical(_balFor, txns)) {
      _balFor = txns;
      final running = {for (final a in accounts) a.id: a.openingBalance};
      final out = <String, int>{};
      for (final x in txns.reversed) {
        void add(String? id, int v) {
          if (id != null && running.containsKey(id)) running[id] = running[id]! + v;
        }

        switch (x.kind) {
          case TxnKind.income || TxnKind.debtIn:
            add(x.accountId, x.amount);
          case TxnKind.expense || TxnKind.debtOut:
            add(x.accountId, -x.amount);
          case TxnKind.transfer:
            add(x.accountId, -x.amount);
            add(x.toAccountId, x.amount);
        }
        for (final id in [x.accountId, x.toAccountId]) {
          final v = id == null ? null : running[id];
          if (v != null) out['${x.id}|$id'] = v;
        }
      }
      _balAfter = out;
    }
    return _balAfter['${t.id}|${accountId ?? t.accountId}'];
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
    // Shopping and wishlist live in the shared family space (when there is one).
    shopItems = _allShop.where((x) => x.spaceId == listSpaceId && !isBrandLine(x.id)).toList();
    _brandLines = _allShop.where((x) => x.spaceId == listSpaceId && isBrandLine(x.id)).toList();
    shopBrands = _allBrands.where((x) => x.spaceId == listSpaceId).toList();
    wishlist = _allWish.where((x) => x.spaceId == wishSpaceId).toList();
    shopHistory = _allHistory.where((x) => x.spaceId == listSpaceId).toList();
    carParts = _allParts.where((x) => x.spaceId == carSpaceId).toList();
    carLogs = _allCarLogs.where((x) => x.spaceId == carSpaceId).toList();
  }

  /// Where the shopping list and wishlist are kept: the family space picked
  /// (the first one by default), so family members share them, otherwise the personal space.
  String get listSpaceId =>
      (listSpaces.any((s) => s.id == _listChoice) ? _listChoice : null) ??
      spaces.where((s) => s.isFamily).firstOrNull?.id ??
      spaces.where((s) => s.kind == 'personal').firstOrNull?.id ??
      currentSpaceId;

  /// The wishlist is personal, like the car: always in the personal space.
  /// Where the car is kept: the personal space, unless the open space has a
  /// car of its own (saved there before 0.9.23): then that one, never both
  /// mixed (one odometer per car).
  String get carSpaceId =>
      currentSpaceId != wishSpaceId &&
          (_allParts.any((x) => x.spaceId == currentSpaceId) || _allCarLogs.any((x) => x.spaceId == currentSpaceId))
      ? currentSpaceId
      : wishSpaceId;

  String get wishSpaceId => spaces.where((s) => s.kind == 'personal').firstOrNull?.id ?? personalSpace;

  /// The wishlist used to live in the family space; the owner's phone moves it
  /// back to the personal space once (a family member's phone never does).
  Future<void> _wishToPersonal() async {
    if (simpleMode || await _db.getMeta('wish_personal') == '1') return;
    if (_allTxns.isEmpty && _allDebts.isEmpty) return;
    final moving = _allWish.where((w) => w.spaceId != wishSpaceId).toList();
    if (moving.isNotEmpty) {
      await _db.updateRows('wishlist', [
        for (final w in moving) {'id': w.id, 'space_id': wishSpaceId},
      ]);
      _allWish = await _db.wishlist();
    }
    await _db.setMeta('wish_personal', '1');
  }

  /// Name of the signed-in user (set in main), stored on requests.
  String? Function()? whoAmI;
  String get me => whoAmI?.call() ?? '';

  /// A family space with money in it is still offered in the space switcher;
  /// one used only for the shared lists is not.
  bool hasMoneyData(String spaceId) =>
      _allTxns.any((t) => t.spaceId == spaceId) || _allDebts.any((d) => d.spaceId == spaceId);

  /// Lists still kept in the personal space while a shared family space exists.
  int get listsToMove {
    final personal = spaces.where((s) => s.kind == 'personal').firstOrNull?.id;
    if (personal == null || personal == listSpaceId) return 0;
    return _allShop.where((x) => x.spaceId == personal).length;
  }

  Future<void> moveListsToShared() async {
    final personal = spaces.firstWhere((s) => s.kind == 'personal').id;
    await _db.moveLists(personal, listSpaceId);
    await _afterLocalChange();
  }

  /// Items on the shopping list that someone else asked for.
  List<ShopItem> get requestsFromOthers =>
      shoppingList.where((i) => i.requestedBy.isNotEmpty && i.requestedBy != me).toList();

  /// Notifies once about each new request from a family member.
  /// Requests are announced once the family member has stopped adding for this long,
  /// so a whole list arrives as one notification.
  Duration requestQuiet = const Duration(minutes: 1);
  Timer? _requestTimer;

  Future<void> _notifyRequests() async {
    // Every family list, not only the one on screen. What the space's owner
    // (its first member) asks for is not announced to the others.
    String? owner(String spaceId) => spaces.where((sp) => sp.id == spaceId).firstOrNull?.members.firstOrNull;
    final asked = _allShop
        .where((i) => i.needed && i.requestedBy.isNotEmpty && i.requestedBy != me && i.requestedBy != owner(i.spaceId))
        .toList();
    final all = asked.where((i) => !i.inCart).toList();
    // Ticked in the cart and then unticked is the same request: it stays seen.
    final ids = {for (final i in asked) i.id};
    final raw = await _db.getMeta('seen_requests');
    if (raw == null) {
      await _db.setMeta('seen_requests', ids.join(','));
      return;
    }
    final seen = raw.split(',').toSet();
    final fresh = all.where((i) => !seen.contains(i.id)).toList();
    final pending = {...?(await _db.getMeta('pending_requests'))?.split(',').where((x) => x.isNotEmpty)};
    var lastNew = DateTime.tryParse(await _db.getMeta('pending_since') ?? '');
    final now = DateTime.now();
    if (fresh.any((i) => !pending.contains(i.id))) {
      lastNew = now;
      await _db.setMeta('pending_since', now.toIso8601String());
    }
    pending
      ..clear()
      ..addAll(fresh.map((i) => i.id));
    final waited = lastNew == null ? requestQuiet : now.difference(lastNew);
    if (pending.isNotEmpty && waited >= requestQuiet) {
      final items = fresh;
      final who = {for (final i in items) nameOf(i.requestedBy)}.join('، ');
      final names = [for (final i in items) i.name];
      await familyAlert(
        'طلب $who ${names.length} صنف',
        names.take(6).join('، ') + (names.length > 6 ? ' و${names.length - 6} غيرها' : ''),
        // A tap opens the list of the space the request is in.
        'shop:${items.first.spaceId}',
      );
      pending.clear();
      await _db.setMeta('seen_requests', ids.join(','));
    } else {
      // In the cart: someone is already buying it, so unticking it is not news.
      final kept = {
        ...seen.where(ids.contains),
        for (final i in asked)
          if (i.inCart) i.id,
      };
      await _db.setMeta('seen_requests', kept.join(','));
      if (pending.isNotEmpty) {
        _requestTimer?.cancel();
        _requestTimer = Timer(requestQuiet - waited + const Duration(seconds: 5), _notifyRequests);
      }
    }
    await _db.setMeta('pending_requests', pending.join(','));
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
  void Function(String title, String body, [String? payload])? onAlert;

  /// The server already pushed family notices to this phone (see Push): the
  /// app only records them in its log instead of showing them a second time.
  bool pushActive = false;

  /// A family notice (request, apology): shown, unless the server pushed it.
  Future<void> familyAlert(String title, String body, String payload) async {
    if (pushActive) {
      await logNotif(title, body, payload);
    } else {
      onAlert?.call(title, body, payload);
    }
  }

  /// The transfers a bank message was already seen for, and its side (out or in).
  final _bankSides = <(String, TxnKind?)>{};

  /// Transfer [id] was recorded from the message(s) of these sides.
  void sawBankSides(String id, Iterable<TxnKind?> sides) => _bankSides.addAll([for (final k in sides) (id, k)]);

  /// A bank message ([sms], from [sender], come [at]) of a transfer between
  /// accounts that is already recorded: the same amount within minutes, into (or
  /// out of) the account the message is about, when that account is known. Each
  /// transfer answers one message a side: the same sum sent again is a new one.
  bool transferInBank(BankSms sms, String sender, DateTime at) {
    if (!sms.transfer || sms.withdrawal || (sms.kind != TxnKind.income && sms.kind != TxnKind.expense)) return false;
    final known = {
      for (final k in ['card_${sms.last4}', 'card_${sms.otherLast4}', 'sms_$sender'])
        if (account(prefs[k]) != null) prefs[k],
    };
    bool near(DateTime? d, DateTime t) => d != null && d.difference(t).inMinutes.abs() <= 10;
    final t = txns.where((t) {
      final when = t.createdAt ?? t.date; // the day is kept without its hour
      return t.kind == TxnKind.transfer &&
          t.amount == sms.amount &&
          !_bankSides.contains((t.id, sms.kind)) &&
          (near(sms.date, when) || near(at, when)) &&
          (known.isEmpty || known.contains(sms.kind == TxnKind.income ? t.toAccountId : t.accountId));
    }).firstOrNull;
    if (t == null) return false;
    _bankSides.add((t.id, sms.kind));
    return true;
  }

  // ---------------- budgets ----------------

  Budget? budgetFor(String? categoryId) {
    for (final b in budgets) {
      if (b.categoryId == categoryId) return b;
    }
    return null;
  }

  int spentIn(String categoryId, DateTime month) =>
      txnsInMonth(month)
          .where((t) => t.kind == TxnKind.expense && t.categoryId == categoryId && !isAdjustment(t))
          .fold(0, (s, t) => s + t.amount);

  /// A category's limit in [month] (null: no limit): the one set for every
  /// month, unless the month has an amount of its own. Everything that
  /// compares spending with a limit asks here.
  int? limitIn(String? categoryId, DateTime month) {
    final limit = budgetFor(categoryId)?.amount;
    return limit == null ? null : limitOver(limit, 'c:$categoryId', month);
  }

  /// [limit] as it stands in [month]: an amount written by hand, for the month
  /// or from a month on, is the limit there, higher or lower.
  int limitOver(int limit, String key, DateTime month) => planFixed(key, month) ?? limit;

  /// The limit of every month from [month] on, a single month's own amount
  /// aside: what the limit's own fields show and change.
  int? standingLimit(String? categoryId, DateTime month) {
    final limit = budgetFor(categoryId)?.amount;
    return limit == null ? null : planFixedFrom('c:$categoryId', month) ?? limit;
  }

  /// Budgets at or above 80% this month, most used first.
  List<(Budget, int)> budgetsNearLimit() {
    final now = DateTime.now();
    final list = [
      for (final b in budgets)
        if (spentIn(b.categoryId, now) case final spent when spent > 0 && spent >= limitIn(b.categoryId, now)! * 0.8)
          (b, spent),
    ];
    double used((Budget, int) x) => x.$2 / limitIn(x.$1.categoryId, now)!;
    return list..sort((a, b) => used(b).compareTo(used(a)));
  }

  void _checkBudget(Txn t, int before) {
    if (t.kind != TxnKind.expense || t.categoryId == null) return;
    final now = DateTime.now();
    final limit = limitIn(t.categoryId, now);
    if (limit == null) return;
    if (t.month.year != now.year || t.month.month != now.month) return;
    final after = spentIn(t.categoryId!, now);
    final name = category(t.categoryId)?.name ?? '';
    if (before <= limit && after > limit) {
      onAlert?.call(
        'تجاوزت ميزانية $name',
        'صرفت ${formatMoney(after, mask: false)} من ${formatMoney(limit, mask: false)} هذا الشهر',
        'budget',
      );
    } else if (before < limit * 0.8 && after >= limit * 0.8) {
      onAlert?.call(
        'اقتربت من حد ميزانية $name',
        'صرفت ${formatMoney(after, mask: false)} من ${formatMoney(limit, mask: false)} هذا الشهر',
        'budget',
      );
    }
  }

  Future<void> saveBudget(Budget b) async {
    // A new limit takes the place of an amount written for the coming months
    // (the last one written counts); a single month's own amount stays.
    if (standingLimit(b.categoryId, DateTime.now()) != b.amount) {
      await clearPlanFrom('c:${b.categoryId}', DateTime.now());
    }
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
    if (installmentWish(id) case final wishId?) return _dropInstallmentPurchase(wishId);
    await _db.deleteRecurring(id);
    await _afterLocalChange();
  }

  /// Creates every recurring transaction that has come due (in all spaces).
  /// Returns how many were created.
  Future<int> runRecurring({VoidCallback? onChanged}) async {
    final today = DateTime.now();
    final end = DateTime(today.year, today.month, today.day);
    var created = 0;
    final all = await _db.recurring();
    // Bills paid by their category's expenses need the transactions (not loaded yet at start).
    final txnsNow = all.any((r) => r.fromCategory && r.confirm) ? await _db.transactions() : const <Txn>[];
    for (final r in all) {
      if (!r.active) continue;
      if (r.confirm) {
        // An unpaid occurrence becomes arrears once the next one arrives.
        var b = r;
        var guard = 0;
        while (guard++ < 500) {
          final following = b.after(b.nextDate);
          if (following.isAfter(end)) break;
          if (b.endDate != null && following.isAfter(b.endDate!)) break; // the last one waits to be paid
          if (b.snoozeDate != null && !b.snoozeDate!.isBefore(following)) break;
          final left = (b.amount - billPaidPart(b) - coveredByCategory(b, txnsNow, all)).clamp(0, b.amount);
          b = b.copyWith(arrears: b.arrears + left, partial: 0, nextDate: following, clearSnooze: true);
        }
        if (!identical(b, r)) {
          await _db.saveRecurring(b, r.spaceId);
          onChanged?.call();
        }
        continue;
      }
      var next = r.nextDate;
      var guard = 0;
      while (!next.isAfter(end) && (r.endDate == null || !next.isAfter(r.endDate!)) && guard++ < 500) {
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
          onChanged?.call();
        }
        next = r.after(next);
      }
      if (next != r.nextDate) {
        await _db.saveRecurring(r.copyWith(nextDate: next), r.spaceId);
        onChanged?.call();
      }
    }
    return created;
  }

  /// Expenses recorded in [r]'s category (not through the bill itself) from
  /// the current occurrence's date until the next one. Only for bills marked
  /// [Recurring.fromCategory]. When several such bills share a category, the
  /// one due first takes the expenses until it is covered, then the next.
  int coveredByCategory(Recurring r, [List<Txn>? source, List<Recurring>? bills]) => _billAlloc(r, source, bills).$1;

  /// Spent in [r]'s category this time beyond what it needed, not yet dealt
  /// with (carried to the next time, paid to a debt, or left).
  int billExtra(Recurring r) {
    final extra = _billAlloc(r).$2;
    final done = _billCarry['${r.id}@${dayString(r.nextDate)}#done'] ?? 0;
    return (extra - done).clamp(0, extra);
  }

  /// The occurrence before the current one (null for the first).
  DateTime? billPrevDate(Recurring r) {
    if (!r.startDate.isBefore(r.nextDate)) return null;
    var d = DateTime(r.startDate.year, r.startDate.month, r.startDate.day);
    for (var guard = 0; guard < 2000; guard++) {
      final n = r.after(d);
      if (!n.isBefore(r.nextDate)) return d;
      d = n;
    }
    return null;
  }

  /// The extra of the time before (after «تم السداد» moved the bill on), not yet dealt with.
  int billPrevExtra(Recurring r) {
    final prev = billPrevDate(r);
    if (prev == null) return 0;
    final base = 'r-${r.id}-${dayString(prev)}';
    final direct = _allTxns
        .where(
          (t) =>
              t.spaceId == r.spaceId &&
              t.kind == r.kind &&
              (t.id == base || t.id == '$base-final' || t.id.startsWith('$base-p')),
        )
        .fold(0, (total, t) => total + t.amount);
    final old = r.copyWith(nextDate: prev, partial: direct.clamp(0, r.amount));
    final extra = _billAlloc(old).$2;
    final done = _billCarry['${r.id}@${dayString(prev)}#done'] ?? 0;
    return (extra - done).clamp(0, extra);
  }

  /// Decisions on bills' extra spending: «id@date» → carried into that time,
  /// «id@date#done» → how much of that time's extra was dealt with.
  Map<String, int> _billCarry = {};

  Future<void> _loadBillCarry() async {
    try {
      final raw = await _db.getMeta('bill_carry');
      _billCarry = raw == null
          ? {}
          : {for (final e in (jsonDecode(raw) as Map).entries) '${e.key}': (e.value as num).toInt()};
    } catch (_) {
      _billCarry = {};
    }
  }

  /// What to do with [r]'s extra this time: [next] counts toward its next
  /// time; [debt] goes to [debtId] as a payment (taken off the latest expenses
  /// in its category, so the money is not counted twice); the rest is left.
  Future<void> settleBillExtra(
    Recurring r, {
    int next = 0,
    int toDebt = 0,
    String? debtId,
    int ignore = 0,
    bool previous = false,
  }) async {
    final at = previous ? (billPrevDate(r) ?? r.nextDate) : r.nextDate;
    final key = '${r.id}@${dayString(at)}';
    if (next > 0) {
      final k = '${r.id}@${dayString(r.after(at))}';
      _billCarry[k] = (_billCarry[k] ?? 0) + next;
    }
    _billCarry['$key#done'] = (_billCarry['$key#done'] ?? 0) + next + toDebt + ignore;
    await _db.setMeta('bill_carry', jsonEncode(_billCarry));
    final d = debtId == null ? null : debt(debtId);
    if (toDebt > 0 && d != null) {
      final from = DateTime(at.year, at.month, at.day);
      final to = r.after(from);
      final list = [
        for (final t in _allTxns)
          if (t.kind == TxnKind.expense &&
              t.categoryId == r.categoryId &&
              !t.date.isBefore(from) &&
              t.date.isBefore(to) &&
              !t.id.startsWith('r-${r.id}-'))
            t,
      ]..sort((a, b) => b.date.compareTo(a.date));
      var left = toDebt;
      String? account;
      for (final t in list) {
        if (left <= 0) break;
        account ??= t.accountId;
        if (t.accountId != account) continue;
        final take = t.amount <= left ? t.amount : left;
        left -= take;
        if (take == t.amount) {
          await deleteTxn(t.id);
        } else {
          await saveTxn(
            Txn(
              spaceId: t.spaceId,
              id: t.id,
              kind: t.kind,
              amount: t.amount - take,
              accountId: t.accountId,
              categoryId: t.categoryId,
              date: t.date,
              note: t.note,
              receipt: t.receipt,
              createdAt: t.createdAt,
            ),
          );
        }
      }
      final paid = toDebt - left;
      if (paid > 0 && account != null) {
        await addPayment(
          d,
          paid,
          account,
          DateTime.now(),
          'زيادة ${r.note.isNotEmpty ? r.note : category(r.categoryId)?.name ?? ''}',
        );
      }
    }
    notifyListeners();
  }

  (int, int) _billAlloc(Recurring r, [List<Txn>? source, List<Recurring>? bills]) {
    if (!r.fromCategory || r.kind != TxnKind.expense || r.categoryId == null) return (0, 0);
    bool same(Recurring b) =>
        b.fromCategory &&
        b.confirm &&
        b.active &&
        b.kind == TxnKind.expense &&
        b.categoryId == r.categoryId &&
        b.spaceId == r.spaceId;
    final siblings = [
      r,
      for (final b in bills ?? _allRecurring)
        if (b.id != r.id && same(b)) b,
    ]..sort((a, b) => a.nextDate != b.nextDate ? a.nextDate.compareTo(b.nextDate) : a.id.compareTo(b.id));
    final own = [for (final b in siblings) 'r-${b.id}-'];
    final pool =
        (source ?? _allTxns)
            .where(
              (t) =>
                  t.kind == TxnKind.expense &&
                  t.categoryId == r.categoryId &&
                  (r.spaceId.isEmpty || t.spaceId == r.spaceId) &&
                  !own.any(t.id.startsWith),
            )
            .toList()
          ..sort((a, b) => a.date.compareTo(b.date));
    final left = {for (final t in pool) t.id: t.amount};
    for (final b in siblings) {
      final from = DateTime(b.nextDate.year, b.nextDate.month, b.nextDate.day);
      final to = b.after(from);
      // Carried from last time's extra spending.
      final rest = (b.amount - billPaidPart(b)).clamp(0, b.amount);
      final carried = (_billCarry['${b.id}@${dayString(b.nextDate)}'] ?? 0).clamp(0, rest);
      var need = rest - carried, took = carried;
      for (final t in pool) {
        if (need <= 0) break;
        if (t.date.isBefore(from) || !t.date.isBefore(to)) continue;
        final take = left[t.id]! < need ? left[t.id]! : need;
        left[t.id] = left[t.id]! - take;
        need -= take;
        took += take;
      }
      if (b.id == r.id) {
        // What its category spent here beyond the need (after the bills due before it).
        var extra = 0;
        for (final t in pool) {
          if (!t.date.isBefore(from) && t.date.isBefore(to)) extra += left[t.id]!;
        }
        return (took, extra);
      }
    }
    return (0, 0);
  }

  /// Still owed for the current occurrence after partial payments and, for
  /// bills paid through their category, the expenses recorded there.
  int billLeft(Recurring r) => (r.amount - billPaidPart(r) - coveredByCategory(r)).clamp(0, r.amount);

  /// Paid in parts towards the current occurrence: the partial payments
  /// recorded for its date. Counted from the operations themselves (not a
  /// kept total), so a deleted payment, or a total left over from an earlier
  /// time, never shows as paid.
  int billPaidPart(Recurring r) {
    final prefix = 'r-${r.id}-${dayString(r.nextDate)}-p';
    return _allTxns.where((t) => t.spaceId == r.spaceId && t.id.startsWith(prefix)).fold(0, (a, t) => a + t.amount);
  }

  /// Paid from the salary: no reminder until the salary of its month is recorded.
  bool billAfterSalary(Recurring r) => prefs['bill_salary_${r.id}'] == '1';

  Future<void> setBillAfterSalary(String id, bool on) async {
    await setPref('bill_salary_$id', on ? '1' : null);
    // Reminders already scheduled on the phone are set again.
    await onChanged?.call(this);
  }

  /// A salary (any space) counted for the month of the bill's current
  /// occurrence, or for a later one (a late bill comes back with it). The
  /// month before's salary is not its own, even when it came days ago.
  bool salaryCameFor(Recurring r) {
    final d = r.nextDate;
    final due = DateTime(d.year, d.month);
    final salaryCats = {
      for (final c in _allCategories)
        if (c.kind == TxnKind.income && c.name.contains('راتب')) c.id,
    };
    return _allTxns.any(
      (t) =>
          t.kind == TxnKind.income &&
          salaryCats.contains(t.categoryId) &&
          !DateTime(t.month.year, t.month.month).isBefore(due),
    );
  }

  /// Its reminder is held: paid from a salary not recorded yet.
  bool billWaitsSalary(Recurring r) => billAfterSalary(r) && !salaryCameFor(r);

  /// Bills waiting for the owner's confirmation: with arrears, overdue, or due
  /// within [days]. Most urgent first. A bill paid from the salary waits for it.
  List<Recurring> billsDue({int days = 3}) {
    final now = DateTime.now();
    final limit = DateTime(now.year, now.month, now.day + days);
    return recurring
        .where(
          (r) =>
              r.confirm &&
              ((r.active && !r.dueDate.isAfter(limit) && billLeft(r) > 0 && !billWaitsSalary(r)) || r.arrears > 0),
        )
        .toList()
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

  Future<void> _billTxn(Recurring r, String id, int amount, DateTime? paidOn, String? accountId, {bool? fee}) {
    final when = paidOn ?? DateTime.now();
    return saveTxn(
      fee: r.kind == TxnKind.expense ? fee : null,
      Txn(
        id: id,
        kind: r.kind,
        amount: amount,
        accountId: accountId ?? r.accountId,
        toAccountId: r.kind == TxnKind.transfer ? r.toAccountId : null,
        categoryId: r.kind == TxnKind.transfer ? null : r.categoryId,
        date: DateTime(when.year, when.month, when.day),
        note: r.note,
      ).withMonth(DateTime(r.nextDate.year, r.nextDate.month)),
    );
  }

  /// Pays what is left of the current occurrence and moves to the next one.
  /// The next date follows the original schedule, not the day it was paid.
  Future<void> markBillPaid(Recurring r, {int? amount, DateTime? paidOn, String? accountId, bool? fee}) async {
    final base = 'r-${r.id}-${dayString(r.nextDate)}';
    final pay = amount ?? billLeft(r);
    if (pay > 0) await _billTxn(r, billPaidPart(r) == 0 ? base : '$base-final', pay, paidOn, accountId, fee: fee);
    await _db.saveRecurring(r.copyWith(nextDate: r.after(r.nextDate), clearSnooze: true, partial: 0), r.spaceId);
    await _afterLocalChange();
  }

  /// Pays part of the current occurrence. What stays unpaid when the next
  /// occurrence arrives becomes arrears.
  Future<void> payBillPartly(Recurring r, int amount, {DateTime? paidOn, String? accountId, bool? fee}) async {
    if (amount >= billLeft(r)) {
      return markBillPaid(r, amount: amount, paidOn: paidOn, accountId: accountId, fee: fee);
    }
    final id = 'r-${r.id}-${dayString(r.nextDate)}-p${DateTime.now().millisecondsSinceEpoch}';
    await _billTxn(r, id, amount, paidOn, accountId, fee: fee);
    await _db.saveRecurring(r.copyWith(partial: r.partial + amount), r.spaceId);
    await _afterLocalChange();
  }

  /// Pays off (part of) the arrears.
  Future<void> payBillArrears(Recurring r, int amount, {DateTime? paidOn, String? accountId, bool? fee}) async {
    final id = 'r-${r.id}-arrears-${DateTime.now().millisecondsSinceEpoch}';
    await _billTxn(r, id, amount, paidOn, accountId, fee: fee);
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
  ({int billsOut, int dueOut, int dueIn, int debtsOut, int debtsIn, int freelanceOut, int balanceAfter})
  monthOutlook() {
    final now = DateTime.now();
    final monthEnd = DateTime(now.year, now.month + 1, 0);
    var billsOut = 0, dueOut = 0, dueIn = 0;
    for (final r in recurring.where((r) => r.active && r.kind != TxnKind.transfer)) {
      var owed = r.arrears;
      var d = r.nextDate;
      var first = true;
      var guard = 0;
      while (!d.isAfter(monthEnd) && (r.endDate == null || !d.isAfter(r.endDate!)) && guard++ < 60) {
        owed += first ? billLeft(r) : r.amount;
        first = false;
        d = r.after(d);
      }
      if (r.kind == TxnKind.expense && r.confirm) {
        billsOut += owed;
      } else if (r.kind == TxnKind.expense) {
        dueOut += owed;
      } else {
        dueIn += owed;
      }
    }
    var debtsOut = 0, debtsIn = 0;
    // What is held for the freelance weekly party is owed now, week by week
    // (below zero: they hold some of mine). The rest of their debts follows its dates.
    final freelanceOut = freelanceOwed;
    final notFreelance = nonFreelanceLeft();
    for (final d in debts) {
      if (d.trust) continue; // kept for someone: not the month's money
      final due = dueOnDebtBy(d, monthEnd);
      if (d.direction == DebtDirection.iOwe) {
        if (notFreelance[d.id] case final rest?) {
          debtsOut += due < rest ? due : rest;
        } else {
          debtsOut += due;
        }
      } else {
        debtsIn += due;
      }
    }
    return (
      billsOut: billsOut,
      dueOut: dueOut,
      dueIn: dueIn,
      debtsOut: debtsOut,
      debtsIn: debtsIn,
      freelanceOut: freelanceOut,
      balanceAfter: totalBalance - billsOut - dueOut + dueIn - debtsOut + debtsIn - freelanceOut,
    );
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

  // ---------------- purchases: shopping ----------------

  /// Brands of a product, the preferred one first, then the best rated.
  List<ShopBrand> brandsOf(String itemId) =>
      shopBrands.where((b) => b.itemId == baseShopId(itemId)).toList()..sort((a, b) {
        if (a.preferred != b.preferred) return a.preferred ? -1 : 1;
        return b.rating.compareTo(a.rating);
      });

  ShopBrand? mainBrand(String itemId) => brandsOf(itemId).firstOrNull;

  /// The shopping list; a product bought in two brands shows as two lines.
  List<ShopItem> get shoppingList {
    final extra = <String, List<ShopItem>>{};
    for (final v in _brandLines.where((v) => v.needed)) {
      extra.putIfAbsent(baseShopId(v.id), () => []).add(v);
    }
    return [
      for (final i in shopItems) ...[if (i.needed) i, ...?extra[i.id]],
    ];
  }

  /// Every product for the inventory, each followed by its extra brand lines.
  List<ShopItem> get inventoryRows {
    final extra = <String, List<ShopItem>>{};
    for (final v in _brandLines.where((v) => v.needed)) {
      extra.putIfAbsent(baseShopId(v.id), () => []).add(v);
    }
    return [
      for (final i in shopItems) ...[i, if (i.needed) ...?extra[i.id]],
    ];
  }

  /// The rows of a product on the shopping list: its own row first, then its
  /// extra brand lines. Each row stands for one brand.
  List<ShopItem> listRowsOf(String itemId) {
    final base = baseShopId(itemId);
    return shoppingList.where((i) => baseShopId(i.id) == base).toList();
  }

  /// The row of the list that buys [brandId] of the product, if any.
  ShopItem? listRowFor(String itemId, String brandId) =>
      listRowsOf(itemId).where((i) => brandFor(i)?.id == brandId).firstOrNull;

  /// Puts the product on the list in [brandId] too, as a line of its own (so
  /// each brand's quantity and tick are kept apart). Nothing changes when that
  /// brand is already on the list. Extra lines are gone once bought.
  Future<void> addBrandLine(ShopItem item, String brandId) async {
    final base = shopItem(baseShopId(item.id)) ?? item;
    if (listRowFor(base.id, brandId) != null) return;
    if (!base.needed) {
      // Not on the list yet: the product's own row takes this brand.
      return saveShopItem(base.copyWith(needed: true, brandId: brandId, requestedBy: me));
    }
    final id = '${base.id}~$brandId';
    final line = base.copyWith(needed: true, inCart: false, needQty: 0, brandId: brandId).copyWithId(id);
    // The same line may have been on the list before (and removed): bring it back.
    await _db.saveRow('shop_items', {...line.toMap(), 'requested_by': me, 'deleted': 0}, listSpaceId);
    await _afterLocalChange();
  }

  /// Takes one row (one brand) off the list. When the product's own row goes
  /// while another brand of it stays, that brand moves into the product's row.
  Future<void> removeListRow(ShopItem row) async {
    if (isBrandLine(row.id)) return saveShopItem(row.copyWith(needed: false));
    final base = shopItem(row.id) ?? row;
    final next = _brandLines.where((v) => v.needed && baseShopId(v.id) == base.id).firstOrNull;
    if (next == null) return saveShopItem(base.copyWith(needed: false, inCart: false));
    await _db.deleteRow('shop_items', next.id);
    await saveShopItem(
      base.copyWith(
        needed: true,
        brandId: next.brandId,
        needQty: next.needQty,
        inCart: next.inCart,
        requestedBy: next.requestedBy,
      ),
    );
  }

  /// Puts [brandId] on the list, or takes it off when it is there already.
  Future<void> toggleBrandOnList(ShopItem item, String brandId) async {
    final row = listRowFor(item.id, brandId);
    return row == null ? addBrandLine(item, brandId) : removeListRow(row);
  }

  /// Removes extra lines whose brand repeats an earlier row of the same product.
  Future<void> _dropRepeatedLines(String itemId) async {
    final seen = <String?>{};
    for (final r in listRowsOf(itemId)) {
      final b = brandFor(r)?.id;
      if (seen.add(b) || !isBrandLine(r.id)) continue;
      await _db.deleteRow('shop_items', r.id);
    }
  }

  /// Expected cost using each product's main brand price (unknown prices count as 0).
  int estimateOf(Iterable<ShopItem> items) => items.fold(0, (s, i) => s + (brandFor(i)?.price ?? 0) * i.wantQty);

  /// The brand to buy this time: the one picked, otherwise the preferred one.
  ShopBrand? brandFor(ShopItem i) =>
      (i.brandId == null ? null : shopBrands.where((b) => b.id == i.brandId).firstOrNull) ?? mainBrand(i.id);

  /// Quantity for this time only; the usual quantity stays for next times.
  Future<void> setWantQty(ShopItem i, int qty) =>
      saveShopItem(i.copyWith(needQty: qty < 1 ? 1 : qty, needed: true, inCart: i.needed && i.inCart));

  /// Picks a brand for this time (the preferred one stays preferred).
  /// When another row of the product already buys that brand, the two become one.
  /// A product not on the list goes on it in that brand.
  Future<void> pickBrand(ShopItem i, String brandId) async {
    final row = shopItem(i.id) ?? i;
    if (!row.needed) return saveShopItem(row.copyWith(needed: true, brandId: brandId, requestedBy: me));
    final other = listRowFor(row.id, brandId);
    if (other != null && other.id != row.id) {
      // That brand is on the list already: this row joins it.
      if (isBrandLine(row.id)) return saveShopItem(row.copyWith(needed: false));
      await _db.deleteRow('shop_items', other.id);
    }
    await saveShopItem(row.copyWith(brandId: brandId));
    await _dropRepeatedLines(row.id);
  }

  /// Subsections of a section in display order.
  List<String> subsectionsOf(String section) {
    final out = <String>[];
    for (final i in shopItems.where((x) => x.section == section)) {
      if (!out.contains(i.subsection)) out.add(i.subsection);
    }
    return out;
  }

  Future<void> reorderSubsections(String section, List<String> ordered) async {
    await _db.updateRows('shop_items', [
      for (final i in shopItems.where((x) => x.section == section))
        {'id': i.id, 'sub_pos': ordered.indexOf(i.subsection)},
    ]);
    await _afterLocalChange();
  }

  Future<void> renameSubsection(String section, String from, String to) async {
    final target = shopItems.where((x) => x.section == section && x.subsection == to).firstOrNull;
    await _db.updateRows('shop_items', [
      for (final i in shopItems.where((x) => x.section == section && x.subsection == from))
        {'id': i.id, 'subsection': to, if (target != null) 'sub_pos': target.subPos},
    ]);
    await _afterLocalChange();
  }

  // ---------------- category order ----------------

  Future<void> reorderCategories(List<String> ids) async {
    await _db.updateRows('categories', [
      for (var k = 0; k < ids.length; k++) {'id': ids[k], 'pos': k},
    ]);
    await _afterLocalChange();
  }

  Future<void> saveShopItem(ShopItem i) async {
    if (isBrandLine(i.id) && !i.needed) {
      // An extra brand line only lives while it is on the list.
      await _db.deleteRow('shop_items', i.id);
      await _afterLocalChange();
      return;
    }
    final old = shopItem(i.id);
    // Back on the list after a «could not buy it»: the note goes.
    if (i.needed && ShopCancel.isMark(i.requestedBy)) i = i.copyWith(requestedBy: me);
    if (i.needed && (old == null || !old.needed) && i.requestedBy.isEmpty) i = i.copyWith(requestedBy: me);
    if (!i.needed) i = i.copyWith(needQty: 0, clearBrand: true, inCart: false);
    if (old == null || old.section != i.section || old.subsection != i.subsection) {
      // New in this section/subsection: goes last, and takes their place in the order.
      final mates = shopItems.where((x) => x.section == i.section && x.id != i.id).toList();
      final subMates = mates.where((x) => x.subsection == i.subsection).toList();
      final sectionPos = mates.isNotEmpty
          ? mates.first.sectionPos
          : shopItems.fold(0, (m, x) => x.sectionPos > m ? x.sectionPos : m) + 1;
      final subPos = subMates.isNotEmpty
          ? subMates.first.subPos
          : mates.fold(0, (m, x) => x.subPos > m ? x.subPos : m) + 1;
      final pos = subMates.fold(0, (m, x) => x.pos > m ? x.pos : m) + 1;
      i = i.copyWith(pos: pos, sectionPos: sectionPos, subPos: subPos);
    }
    await _db.saveRow('shop_items', i.toMap(), listSpaceId);
    await _afterLocalChange();
  }

  /// Saves products read from an Excel file as they are (positions included).
  Future<void> importShopItems(List<ShopItem> items) async {
    for (final i in items) {
      await _db.saveRow('shop_items', i.toMap(), listSpaceId);
    }
    await _afterLocalChange();
  }

  /// Saves brands read from an Excel file; a changed price keeps the old one.
  Future<void> importBrands(List<ShopBrand> brands) async {
    final preferredItems = {for (final b in brands.where((b) => b.preferred)) b.itemId};
    for (final b in brands) {
      final old = shopBrands.where((x) => x.id == b.id).firstOrNull;
      var row = b.toMap();
      if (b.price != null && old != null && old.price != b.price) {
        row = {...row, 'prev_price': old.price, 'price_date': dayString(DateTime.now())};
      }
      await _db.saveRow('shop_brands', row, listSpaceId);
    }
    // At most [maxPreferredBrands] per product: the file's marks come first.
    await _afterLocalChange();
    final imported = {for (final b in brands) b.id};
    for (final item in preferredItems) {
      await _capPreferred(item, keep: imported);
    }
    await _afterLocalChange();
  }

  Future<void> importWishes(List<WishItem> wishes) async {
    for (final w in wishes) {
      await _db.saveRow('wishlist', w.toMap(), wishSpaceId);
    }
    await _afterLocalChange();
  }

  /// Section names in display order (empty name = «أخرى»).
  List<String> get shopSections {
    final out = <String>[];
    for (final i in shopItems) {
      if (!out.contains(i.section)) out.add(i.section);
    }
    return out;
  }

  Future<void> reorderSections(List<String> ordered) async {
    await _db.updateRows('shop_items', [
      for (final i in shopItems) {'id': i.id, 'section_pos': ordered.indexOf(i.section)},
    ]);
    await _afterLocalChange();
  }

  Future<void> reorderItems(List<String> ids) async {
    await _db.updateRows('shop_items', [
      for (var k = 0; k < ids.length; k++) {'id': ids[k], 'pos': k},
    ]);
    await _afterLocalChange();
  }

  /// Renames a section (merging it into another one if that name exists).
  Future<void> renameSection(String from, String to) async {
    final target = shopItems.where((x) => x.section == to).firstOrNull;
    await _db.updateRows('shop_items', [
      for (final i in shopItems.where((x) => x.section == from))
        {'id': i.id, 'section': to, if (target != null) 'section_pos': target.sectionPos},
    ]);
    await _afterLocalChange();
  }

  /// Deletes a section with all its products and their brands.
  Future<void> deleteSection(String name) async {
    final ids = {for (final i in shopItems.where((x) => x.section == name)) i.id};
    for (final b in shopBrands.where((b) => ids.contains(b.itemId))) {
      await _db.deleteRow('shop_brands', b.id);
    }
    for (final id in ids) {
      await _db.deleteRow('shop_items', id);
    }
    await _afterLocalChange();
  }

  /// Wishlist categories in display order.
  List<String> get wishCategories {
    final out = <String>[];
    for (final w in wishlist) {
      if (!out.contains(w.category)) out.add(w.category);
    }
    return out;
  }

  Future<void> reorderWishCategories(List<String> ordered) async {
    await _db.updateRows('wishlist', [
      for (final w in wishlist) {'id': w.id, 'cat_pos': ordered.indexOf(w.category)},
    ]);
    await _afterLocalChange();
  }

  Future<void> reorderWishes(List<String> ids) async {
    await _db.updateRows('wishlist', [
      for (var k = 0; k < ids.length; k++) {'id': ids[k], 'pos': k},
    ]);
    await _afterLocalChange();
  }

  /// Deletes a category's items from the list only: what was bought stays
  /// recorded (its expense, and its installments still to pay).
  Future<void> deleteWishCategory(String name) async {
    for (final w in wishlist.where((x) => x.category == name)) {
      await _db.deleteRow('wishlist', w.id);
    }
    await _afterLocalChange();
  }

  /// Renames a wishlist category.
  Future<void> renameWishCategory(String from, String to) async {
    final target = wishlist.where((x) => x.category == to).firstOrNull;
    await _db.updateRows('wishlist', [
      for (final w in wishlist.where((x) => x.category == from))
        {'id': w.id, 'category': to, if (target != null) 'cat_pos': target.catPos},
    ]);
    await _afterLocalChange();
  }

  /// Off means the product is not needed at all: its extra brand lines go too.
  Future<void> setNeeded(ShopItem i, bool v) async {
    if (!v) {
      for (final l in _brandLines.where((l) => baseShopId(l.id) == baseShopId(i.id)).toList()) {
        await _db.deleteRow('shop_items', l.id);
      }
      if (isBrandLine(i.id)) i = shopItem(baseShopId(i.id)) ?? i;
    }
    await saveShopItem(i.copyWith(needed: v, inCart: v && i.inCart, requestedBy: v && !i.needed ? me : null));
  }

  Future<void> setInCart(ShopItem i, bool v) => saveShopItem(i.copyWith(inCart: v));

  Future<void> deleteShopItem(String id) async {
    for (final v in _brandLines.where((v) => baseShopId(v.id) == id)) {
      await _db.deleteRow('shop_items', v.id);
    }
    for (final b in shopBrands.where((b) => b.itemId == id)) {
      await _db.deleteRow('shop_brands', b.id);
    }
    await _db.deleteRow('shop_items', id);
    await _afterLocalChange();
  }

  /// Saves a brand; a changed price keeps the old one so a rise can be shown.
  Future<void> saveBrand(ShopBrand b) async {
    final old = shopBrands.where((x) => x.id == b.id).firstOrNull;
    var row = b.toMap();
    if (b.price != null && old?.price != b.price) {
      row = {...row, 'prev_price': old?.price, 'price_date': dayString(DateTime.now())};
    }
    await _db.saveRow('shop_brands', row, listSpaceId);
    await _afterLocalChange();
    if (b.preferred && preferredCount(b.itemId) > maxPreferredBrands) {
      await _capPreferred(b.itemId, keep: {b.id});
      await _afterLocalChange();
    }
  }

  /// A product can have up to three favourite brands.
  static const maxPreferredBrands = 3;

  int preferredCount(String itemId, {String? except}) =>
      brandsOf(itemId).where((b) => b.preferred && b.id != except).length;

  /// Keeps at most [maxPreferredBrands] favourites of a product: the ones in [keep]
  /// first, then the best rated; the rest stop being favourites.
  Future<void> _capPreferred(String itemId, {Set<String> keep = const {}}) async {
    final fav = brandsOf(itemId).where((b) => b.preferred).toList()
      ..sort((a, b) {
        final k = (keep.contains(b.id) ? 1 : 0) - (keep.contains(a.id) ? 1 : 0);
        return k != 0 ? k : b.rating.compareTo(a.rating);
      });
    for (final o in fav.skip(maxPreferredBrands)) {
      await _db.saveRow('shop_brands', o.copyWith(preferred: false).toMap(), listSpaceId);
    }
  }

  Future<void> deleteBrand(String id) async {
    // Its extra lines on the list go with it.
    for (final l in _brandLines.where((l) => l.brandId == id).toList()) {
      await _db.deleteRow('shop_items', l.id);
    }
    await _db.deleteRow('shop_brands', id);
    await _afterLocalChange();
  }

  /// Copies a product (with [brands]) into the list of [spaceId], at the end
  /// of the same section; it is not put on that list's shopping list.
  Future<void> copyShopItemTo(ShopItem i, List<ShopBrand> brands, String spaceId) async {
    final there = _allShop.where((x) => x.spaceId == spaceId).toList();
    final mates = there.where((x) => x.section == i.section).toList();
    final subMates = mates.where((x) => x.subsection == i.subsection).toList();
    final id = newId();
    final copy = ShopItem(
      id: id,
      name: i.name,
      section: i.section,
      subsection: i.subsection,
      qty: i.qty,
      note: i.note,
      stdQty: i.stdQty,
      sectionPos: mates.isNotEmpty
          ? mates.first.sectionPos
          : there.fold(0, (m, x) => x.sectionPos > m ? x.sectionPos : m) + 1,
      subPos: subMates.isNotEmpty ? subMates.first.subPos : mates.fold(0, (m, x) => x.subPos > m ? x.subPos : m) + 1,
      pos: subMates.fold(0, (m, x) => x.pos > m ? x.pos : m) + 1,
    );
    await _db.saveRow('shop_items', copy.toMap(), spaceId);
    for (final b in brands) {
      await _db.saveRow('shop_brands', b.copyWith(id: newId(), itemId: id).toMap(), spaceId);
    }
    await _afterLocalChange();
  }

  /// Adds a brand to an existing product of another list.
  Future<void> copyBrandTo(ShopBrand b, ShopItem target) async {
    await _db.saveRow(
      'shop_brands',
      b.copyWith(id: newId(), itemId: target.id, preferred: false).toMap(),
      target.spaceId,
    );
    await _afterLocalChange();
  }

  ShopBrand? brandByBarcode(String code) => shopBrands.where((b) => b.barcode == code).firstOrNull;

  ShopItem? shopItem(String id) =>
      shopItems.where((i) => i.id == id).firstOrNull ?? _brandLines.where((i) => i.id == id).firstOrNull;

  /// Ends a shopping trip: one expense for the whole bill, and the picked
  /// products leave the list. Returns how many products were bought.
  Future<int> finishShopping({
    required int amount,
    required String accountId,
    required String? categoryId,
    required DateTime date,
    String note = '',
  }) async {
    final bought = shoppingList.where((i) => i.inCart).toList();
    await _db.insertRows('shop_history', [
      for (final i in bought)
        ShopPurchase(
          id: newId(),
          itemId: baseShopId(i.id),
          name: i.name,
          brand: [brandFor(i)?.brand ?? '', brandFor(i)?.size ?? ''].where((x) => x.isNotEmpty).join(' · '),
          qty: i.wantQty,
          unit: i.qty,
          price: brandFor(i)?.price,
          date: date,
          boughtBy: me,
        ).toMap(),
    ], listSpaceId);
    for (final i in bought) {
      if (isBrandLine(i.id)) {
        await _db.deleteRow('shop_items', i.id);
        continue;
      }
      // A brand of it not bought this time stays on the list in the product's row.
      final left = _brandLines.where((v) => v.needed && !v.inCart && baseShopId(v.id) == i.id).firstOrNull;
      if (left != null) await _db.deleteRow('shop_items', left.id);
      await _db.saveRow(
        'shop_items',
        left == null
            ? i.copyWith(needed: false, inCart: false, needQty: 0, clearBrand: true).toMap()
            : {
                ...i.copyWith(brandId: left.brandId, needQty: left.needQty, inCart: false).toMap(),
                'requested_by': left.requestedBy,
              },
        listSpaceId,
      );
    }
    if (amount > 0) {
      await saveTxn(
        Txn(
          id: newId(),
          kind: TxnKind.expense,
          amount: amount,
          accountId: accountId,
          categoryId: categoryId,
          date: date,
          note: note.isEmpty ? 'مشتريات (${bought.length} صنف)' : note,
        ),
      );
    } else {
      await _afterLocalChange();
    }
    return bought.length;
  }

  /// Every family list together: what is needed in each, the same product
  /// once per list, in the order of the list on screen (then each list's own).
  List<ShopItem> get allListsNeeded {
    final family = {for (final sp in listSpaces) sp.id};
    final order = <String, int>{};
    for (final i in shopItems) {
      order.putIfAbsent(foldAr(i.name.trim()), () => order.length);
    }
    final rank = {for (var k = 0; k < listSpaces.length; k++) listSpaces[k].id: k};
    final list = _allShop.where((i) => i.needed && family.contains(i.spaceId)).toList();
    int key(ShopItem i) => order[foldAr(i.name.trim())] ?? order.length;
    list.sort((a, b) {
      final c = key(a).compareTo(key(b));
      if (c != 0) return c;
      // Not on the list on screen: each list's own order.
      if (key(a) == order.length) {
        for (final d in [
          a.sectionPos.compareTo(b.sectionPos),
          a.subPos.compareTo(b.subPos),
          a.pos.compareTo(b.pos),
          foldAr(a.name).compareTo(foldAr(b.name)),
        ]) {
          if (d != 0) return d;
        }
      }
      return (rank[a.spaceId] ?? 99).compareTo(rank[b.spaceId] ?? 99);
    });
    return list;
  }

  /// Ticks a product in whichever family list it is in (it stays in that list).
  Future<void> setInCartIn(ShopItem i, bool v) async {
    await _db.saveRow('shop_items', i.copyWith(inCart: v).toMap(), i.spaceId);
    await _afterLocalChange();
  }

  /// «تم الشراء» on every family list: what is ticked in each leaves its list,
  /// with one expense for the whole bill. Returns how many products.
  Future<int> finishAllLists({
    required int amount,
    required String accountId,
    required String? categoryId,
    required DateTime date,
    String note = '',
  }) async {
    final back = _listChoice;
    final withCart = [
      for (final sp in listSpaces)
        if (_allShop.any((i) => i.spaceId == sp.id && i.needed && i.inCart)) sp.id,
    ];
    final total = _allShop.where((i) => withCart.contains(i.spaceId) && i.needed && i.inCart).length;
    var n = 0;
    try {
      for (var k = 0; k < withCart.length; k++) {
        _listChoice = withCart[k];
        _filter();
        final last = k == withCart.length - 1;
        n += await finishShopping(
          amount: last ? amount : 0,
          accountId: accountId,
          categoryId: categoryId,
          date: date,
          note: last && note.isEmpty && amount > 0 ? 'مشتريات ($total صنف)' : note,
        );
      }
    } finally {
      _listChoice = back;
      _filter();
      notifyListeners();
    }
    return n;
  }

  /// The shopping list as plain text, grouped by section (for sharing).
  String shoppingListText() {
    final buf = StringBuffer('قائمة التسوق\n');
    final bySection = <String, List<ShopItem>>{};
    for (final i in shoppingList) {
      bySection.putIfAbsent(i.section.isEmpty ? 'أخرى' : i.section, () => []).add(i);
    }
    bySection.forEach((sec, items) {
      buf.writeln('\n$sec:');
      for (final i in items) {
        final b = brandFor(i);
        final extra = [
          if (i.wantQty > 1 || i.qty.isNotEmpty) [i.wantQty, if (i.qty.isNotEmpty) i.qty].join(' '),
          if (b != null && b.brand.isNotEmpty) b.brand,
        ].join(' - ');
        buf.writeln('- ${i.name}${extra.isEmpty ? '' : ' ($extra)'}');
      }
    });
    return buf.toString().trim();
  }

  /// Every product of the inventory, needed or not, with its brands and sizes.
  String inventoryText() {
    final buf = StringBuffer('الجرد كاملاً\n');
    final byPlace = <String, List<ShopItem>>{};
    for (final i in shopItems) {
      final place = [i.section, i.subsection].where((x) => x.isNotEmpty).join(' ← ');
      byPlace.putIfAbsent(place.isEmpty ? 'أخرى' : place, () => []).add(i);
    }
    byPlace.forEach((place, items) {
      buf.writeln('\n$place:');
      for (final i in items) {
        final brands = [
          for (final b in shopBrands)
            if (b.itemId == i.id) [b.brand, b.size].where((x) => x.isNotEmpty).join(' '),
        ].where((x) => x.isNotEmpty).join('، ');
        buf.writeln('- ${i.name}${brands.isEmpty ? '' : ' ($brands)'}');
      }
    });
    return buf.toString().trim();
  }

  String? categoryIdNamed(List<String> names) {
    for (final n in names) {
      final c = categories.where((c) => c.kind == TxnKind.expense && c.name == n).firstOrNull;
      if (c != null) return c.id;
    }
    return null;
  }

  String? get groceryCategoryId => categoryIdNamed(const ['بقالة', 'مشتريات']);

  /// The car expense category, created on first use.
  Future<String> carCategoryId() async {
    final found = categoryIdNamed(const ['صيانة السيارة', 'السيارة', 'سيارة']);
    if (found != null) return found;
    final c = Category(id: newId(), name: 'صيانة السيارة', kind: TxnKind.expense, icon: 'car', color: 0xFF455A64);
    await _db.saveCategory(c, currentSpaceId);
    categories = [...categories, c];
    return c.id;
  }

  /// Imports the owner's starter lists; rows already present (same name) are skipped.
  /// Returns the number of rows added.
  Future<int> importPurchases(Map<String, dynamic> seed) async {
    int? sar(Object? v) => v == null ? null : ((v as num) * 100).round();
    final shopNames = {for (final i in shopItems) i.name};
    final wishNames = {for (final w in wishlist) w.name};
    final partNames = {for (final p in carParts) p.name};
    final shop = [
      for (final m in ((seed['shop'] as List?) ?? const []).cast<Map<String, dynamic>>())
        if (shopNames.add(m['name'] as String))
          ShopItem(
            id: newId(),
            name: m['name'] as String,
            section: (m['section'] as String?) ?? '',
            subsection: (m['subsection'] as String?) ?? '',
            needed: m['needed'] == true,
          ).toMap(),
    ];
    final wish = [
      for (final m in ((seed['wish'] as List?) ?? const []).cast<Map<String, dynamic>>())
        if (wishNames.add(m['name'] as String))
          WishItem(
            id: newId(),
            category: (m['category'] as String?) ?? '',
            name: m['name'] as String,
            detail: (m['detail'] as String?) ?? '',
            price: sar(m['price']),
            bought: m['bought'] == true,
          ).toMap(),
    ];
    final parts = [
      for (final m in ((seed['car'] as List?) ?? const []).cast<Map<String, dynamic>>())
        if (partNames.add(m['name'] as String))
          CarPart(
            id: newId(),
            name: m['name'] as String,
            intervalKm: m['interval_km'] as int?,
            price: sar(m['price']),
          ).toMap(),
    ];
    await _db.insertRows('shop_items', shop, listSpaceId);
    await _db.insertRows('wishlist', wish, wishSpaceId);
    await _db.insertRows('car_parts', parts, carSpaceId);
    await _afterLocalChange();
    return shop.length + wish.length + parts.length;
  }

  // ---------------- purchases: specs guides ----------------

  SpecProduct? spec(String id) => specs.where((p) => p.id == id).firstOrNull;

  /// The guide of a wishlist item: linked to it, or else one with its name.
  SpecProduct? specForWish(WishItem w) =>
      specs.where((p) => p.wishId == w.id).firstOrNull ??
      specs.where((p) => p.wishId == null && p.name.trim() == w.name.trim()).firstOrNull;

  WishItem? wishOfSpec(SpecProduct p) => p.wishId == null ? null : wishlist.where((w) => w.id == p.wishId).firstOrNull;

  Future<void> saveSpec(SpecProduct p) async {
    await _db.setMeta('spec:${p.id}', p.encode());
    await _afterLocalChange();
  }

  /// Returns its «تراجع».
  Future<Future<void> Function()> deleteSpec(String id) async {
    final old = spec(id);
    await _db.setMeta('spec:$id', null);
    await _afterLocalChange();
    return () async {
      if (old != null) await saveSpec(old);
    };
  }

  /// Adds the guides of [seed] (`{"products": [...]}`) whose names are not here
  /// yet, each linked to the wishlist item of the same name. Returns how many.
  Future<int> importSpecs(Map<String, dynamic> seed) async {
    final have = {for (final p in specs) p.name.trim()};
    var n = 0;
    for (final m in ((seed['products'] as List?) ?? const []).cast<Map>()) {
      final p = SpecProduct.fromJson(Map<String, dynamic>.from(m));
      if (have.contains(p.name.trim())) continue;
      final wish = wishlist.where((w) => w.name.trim() == p.name.trim() && !specs.any((x) => x.wishId == w.id));
      final id = newId();
      await _db.setMeta(
        'spec:$id',
        SpecProduct.fromJson({...p.toJson(), 'id': id, 'wishId': ?wish.firstOrNull?.id}).encode(),
      );
      n++;
    }
    await _afterLocalChange();
    return n;
  }

  /// Puts the guide on the wishlist: a new item with its name, category and
  /// the best candidate's price.
  Future<void> addSpecToWishlist(SpecProduct p) async {
    final best = p.ranked.where((k) => k.price != null).firstOrNull;
    final id = newId();
    await saveWish(WishItem(id: id, category: p.category, name: p.name, price: best?.price ?? p.cheapest));
    await saveSpec(p.copyWith(wishId: id));
  }

  // ---------------- purchases: wishlist ----------------

  Future<void> saveWish(WishItem w) async {
    final old = wishlist.where((x) => x.id == w.id).firstOrNull;
    final isNew = old == null;
    if (old != null && old.category == w.category) {
      w = WishItem(
        id: w.id,
        category: w.category,
        name: w.name,
        detail: w.detail,
        price: w.price,
        bought: w.bought,
        boughtDate: w.boughtDate,
        requestedBy: w.requestedBy,
        pos: old.pos,
        catPos: old.catPos,
      );
    } else {
      // New in this category: goes last, and takes the category's place in the order.
      final mates = wishlist.where((x) => x.category == w.category && x.id != w.id).toList();
      w = WishItem(
        id: w.id,
        category: w.category,
        name: w.name,
        detail: w.detail,
        price: w.price,
        bought: w.bought,
        boughtDate: w.boughtDate,
        requestedBy: w.requestedBy,
        pos: mates.fold(0, (m, x) => x.pos > m ? x.pos : m) + 1,
        catPos: mates.isNotEmpty ? mates.first.catPos : wishlist.fold(0, (m, x) => x.catPos > m ? x.catPos : m) + 1,
      );
    }
    await _db.saveRow('wishlist', {...w.toMap(), if (isNew && w.requestedBy.isEmpty) 'requested_by': me}, wishSpaceId);
    await _afterLocalChange();
  }

  /// Deletes it with its purchase: the expense and the installments still to
  /// come. Returns its «تراجع»: what this deletion took away comes back, and
  /// nothing else (an expense undone before stays undone).
  Future<Future<void> Function()> deleteWish(String id) async {
    await _db.deleteRow('wishlist', id);
    final txn = _allTxns.any((t) => t.id == 'wish-$id');
    if (txn) await _db.deleteTxn('wish-$id');
    final bills = [for (final r in _installmentBills(id)) r.id];
    for (final b in bills) {
      await _db.deleteRecurring(b);
    }
    await _afterLocalChange();
    return () async {
      await _db.restoreRow('wishlist', id);
      if (txn) await _db.restoreTxn('wish-$id');
      for (final b in bills) {
        await _db.restoreRow('recurring', b);
      }
      await _afterLocalChange();
    };
  }

  /// Marks a wish as bought; with [amount] the purchase is also recorded as an expense.
  Future<void> markWishBought(WishItem w, {int? amount, String? accountId, String? categoryId, DateTime? date}) async {
    _droppedBills.remove(w.id); // a new purchase: what an earlier one left deleted stays so
    final day = date ?? DateTime.now();
    await _db.saveRow('wishlist', w.copyWith(bought: true, boughtDate: day).toMap(), wishSpaceId);
    if (amount != null && amount > 0 && accountId != null) {
      await saveTxn(
        Txn(
          id: 'wish-${w.id}',
          kind: TxnKind.expense,
          amount: amount,
          accountId: accountId,
          categoryId: categoryId,
          date: day,
          note: w.name,
        ),
      );
    } else {
      await _afterLocalChange();
    }
  }

  /// Bought by installments: [first] recorded on [date] as an expense, then
  /// [count] monthly bills of [each] from the same day next month (a bill
  /// reminder each month, in the recurring list and the budget).
  Future<void> buyWishInInstallments(
    WishItem w, {
    required int first,
    required int each,
    required int count,
    int lastExtra = 0,
    DateTime? firstDue,
    required String accountId,
    String? categoryId,
    DateTime? date,
  }) async {
    final n = date ?? DateTime.now();
    final day = DateTime(n.year, n.month, n.day);
    if (count > 0 && each > 0) {
      final probe = Recurring(
        id: '',
        kind: TxnKind.expense,
        amount: 1,
        accountId: '',
        frequency: Frequency.monthly,
        startDate: day,
        nextDate: day,
      );
      // The next one a month later on the same day, unless another date was given.
      final due = firstDue == null ? probe.after(day) : DateTime(firstDue.year, firstDue.month, firstDue.day);
      final r = Recurring(
        id: 'inst-${w.id}',
        kind: TxnKind.expense,
        amount: each,
        accountId: accountId,
        categoryId: categoryId,
        note: 'قسط ${w.name}',
        frequency: Frequency.monthly,
        // Its day of the month: the purchase day (31 stays the month's last day), or the one chosen.
        startDate: firstDue == null ? day : due,
        nextDate: due,
        confirm: true,
      );
      final last = r.lastOf(due, count);
      if (lastExtra > 0) {
        // The halalas left over go on the last one: the others stay equal.
        if (count > 1) await _db.saveRecurring(r.copyWith(endDate: r.lastOf(due, count - 1)), currentSpaceId);
        final end = Recurring(
          id: 'inst-${w.id}$_lastInst',
          kind: TxnKind.expense,
          amount: each + lastExtra,
          accountId: accountId,
          categoryId: categoryId,
          note: 'قسط ${w.name} (الأخير)',
          frequency: Frequency.monthly,
          startDate: last,
          nextDate: last,
          confirm: true,
          endDate: last,
        );
        await _db.saveRecurring(end, currentSpaceId);
      } else {
        await _db.saveRecurring(r.copyWith(endDate: last), currentSpaceId);
      }
    }
    await markWishBought(w, amount: first, accountId: accountId, categoryId: categoryId, date: n);
  }

  static const _lastInst = '~last';

  /// The item an installments bill belongs to (null: not one).
  static String? installmentWish(String recurringId) {
    if (!recurringId.startsWith('inst-')) return null;
    final rest = recurringId.substring(5);
    return rest.endsWith(_lastInst) ? rest.substring(0, rest.length - _lastInst.length) : rest;
  }

  /// Its installments bills: the equal ones, and the last when it differs.
  // In every space: the wishlist is personal, the purchase may have been recorded with another space open.
  List<Recurring> _installmentBills(String wishId) =>
      _allRecurring.where((r) => installmentWish(r.id) == wishId).toList();

  /// Its installments still to come (null: not bought by installments).
  Recurring? wishInstallments(WishItem w) => _installmentBills(w.id).firstOrNull;

  /// How many installments are left and what they come to.
  (int count, int total) wishInstallmentsLeft(WishItem w) {
    var n = 0, sum = 0;
    for (final r in _installmentBills(w.id)) {
      final k = r.timesLeft ?? 0;
      n += k;
      sum += k * r.amount;
    }
    return (n, sum);
  }

  Future<void> unmarkWishBought(WishItem w) async {
    await _db.saveRow('wishlist', w.copyWith(bought: false, clearDate: true).toMap(), wishSpaceId);
    if (_allTxns.any((t) => t.id == 'wish-${w.id}')) await _db.deleteTxn('wish-${w.id}');
    await _dropBills(w.id);
    await _afterLocalChange();
  }

  int get wishRemaining => wishlist.where((w) => !w.bought).fold(0, (s, w) => s + (w.price ?? 0));

  // ---------------- purchases: car ----------------

  /// The highest odometer reading recorded so far.
  int? get currentKm {
    int? best;
    for (final l in carLogs) {
      if (l.km != null && (best == null || l.km! > best)) best = l.km;
    }
    return best;
  }

  CarPart? carPart(String? id) => carParts.where((p) => p.id == id).firstOrNull;

  PartStatus statusOf(CarPart p) {
    final logs = carLogs.where((l) => l.kind == CarLogKind.service && l.partId == p.id).toList()
      ..sort((a, b) {
        final byKm = (b.km ?? 0).compareTo(a.km ?? 0);
        return byKm != 0 ? byKm : b.date.compareTo(a.date);
      });
    final last = logs.firstOrNull;
    if (last == null) return PartStatus(p, null, null, null, null, PartState.unknown);
    final nextKm = p.intervalKm != null && last.km != null ? last.km! + p.intervalKm! : null;
    final now = currentKm;
    final kmLeft = nextKm != null && now != null ? nextKm - now : null;
    final nextDate = p.intervalMonths != null
        ? DateTime(last.date.year, last.date.month + p.intervalMonths!, last.date.day)
        : null;
    final today = DateTime.now();
    final day = DateTime(today.year, today.month, today.day);
    var state = PartState.ok;
    final nearKm = p.intervalKm == null ? 0 : (p.intervalKm! ~/ 10).clamp(500, 2000);
    if ((kmLeft != null && kmLeft <= 0) || (nextDate != null && !nextDate.isAfter(day))) {
      state = PartState.due;
    } else if ((kmLeft != null && kmLeft <= nearKm) || (nextDate != null && nextDate.difference(day).inDays <= 30)) {
      state = PartState.near;
    }
    return PartStatus(p, last, nextKm, kmLeft, nextDate, state);
  }

  /// Parts ordered by urgency: overdue, soon, never recorded, then fine.
  List<PartStatus> get partsByUrgency {
    const order = {PartState.due: 0, PartState.near: 1, PartState.unknown: 2, PartState.ok: 2};
    return [for (final p in carParts) statusOf(p)]..sort((a, b) {
      final o = order[a.state]!.compareTo(order[b.state]!);
      if (o != 0) return o;
      // Overdue and soon ones by distance left; the rest in the owner's order.
      if (a.state == PartState.due || a.state == PartState.near) {
        return (a.kmLeft ?? 1 << 30).compareTo(b.kmLeft ?? 1 << 30);
      }
      return a.part.pos.compareTo(b.part.pos);
    });
  }

  List<PartStatus> get carAlerts =>
      partsByUrgency.where((s) => s.state == PartState.due || s.state == PartState.near).toList();

  Future<void> saveCarPart(CarPart p) async {
    final old = carPart(p.id);
    final pos = old?.pos ?? carParts.fold(0, (m, x) => x.pos > m ? x.pos : m) + 1;
    await _db.saveRow('car_parts', {...p.toMap(), 'pos': pos}, carSpaceId);
    await _afterLocalChange();
  }

  Future<void> reorderCarParts(List<String> ids) async {
    await _db.updateRows('car_parts', [
      for (var k = 0; k < ids.length; k++) {'id': ids[k], 'pos': k},
    ]);
    await _afterLocalChange();
  }

  Future<void> deleteCarPart(String id) async {
    await _db.deleteRow('car_parts', id);
    await _afterLocalChange();
  }

  Future<void> addKmReading(int km, DateTime date) async {
    await _db.saveRow(
      'car_logs',
      CarLog(id: newId(), kind: CarLogKind.km, km: km, date: date, title: 'قراءة العداد').toMap(),
      carSpaceId,
    );
    await _afterLocalChange();
  }

  /// Records a maintenance visit for one or more parts as one expense: with
  /// [costs] each part has its own amount (the expense is their sum), and
  /// with [setUsual] those amounts become the parts' usual cost.
  Future<void> recordService({
    required List<CarPart> parts,
    required int? km,
    required DateTime date,
    int? cost,
    Map<String, int>? costs,
    bool setUsual = false,
    String? accountId,
    String note = '',
  }) async {
    if (costs != null) {
      cost = parts.fold<int>(0, (a, p) => a + (costs[p.id] ?? 0));
      if (setUsual) {
        for (final p in parts) {
          final v = costs[p.id];
          if (v != null && v > 0 && v != p.price) {
            await _db.saveRow('car_parts', {...p.toMap(), 'price': v, 'pos': p.pos}, carSpaceId);
          }
        }
      }
    }
    String? txnId;
    if (cost != null && cost > 0 && accountId != null) {
      txnId = 'car-${newId()}';
      await _db.saveTxn(
        Txn(
          id: txnId,
          kind: TxnKind.expense,
          amount: cost,
          accountId: accountId,
          categoryId: await carCategoryId(),
          date: date,
          note: costs == null
              ? 'صيانة: ${parts.map((p) => p.name).join('، ')}'
              : 'صيانة: ${parts.map((p) => (costs[p.id] ?? 0) > 0 ? '${p.name} ${formatMoney(costs[p.id]!, withCurrency: false)}' : p.name).join('، ')}',
        ),
        currentSpaceId,
      );
    }
    var first = true;
    for (final p in parts) {
      await _db.saveRow(
        'car_logs',
        CarLog(
          id: newId(),
          kind: CarLogKind.service,
          partId: p.id,
          title: p.name,
          km: km,
          date: date,
          cost: costs != null ? costs[p.id] : (first ? cost : null),
          note: note,
          txnId: txnId,
        ).toMap(),
        carSpaceId,
      );
      first = false;
    }
    await _afterLocalChange();
  }

  Future<void> recordRepair({
    required String title,
    int? km,
    required DateTime date,
    int? cost,
    String? accountId,
    String note = '',
  }) async {
    String? txnId;
    if (cost != null && cost > 0 && accountId != null) {
      txnId = 'car-${newId()}';
      await _db.saveTxn(
        Txn(
          id: txnId,
          kind: TxnKind.expense,
          amount: cost,
          accountId: accountId,
          categoryId: await carCategoryId(),
          date: date,
          note: 'إصلاح: $title',
        ),
        currentSpaceId,
      );
    }
    await _db.saveRow(
      'car_logs',
      CarLog(
        id: newId(),
        kind: CarLogKind.repair,
        title: title,
        km: km,
        date: date,
        cost: cost,
        note: note,
        txnId: txnId,
      ).toMap(),
      carSpaceId,
    );
    await _afterLocalChange();
  }

  /// Deletes a log entry, and its expense once no other entry shares it.
  Future<void> deleteCarLog(CarLog l) async {
    await _db.deleteRow('car_logs', l.id);
    if (l.txnId != null && !carLogs.any((x) => x.id != l.id && x.txnId == l.txnId)) {
      await _db.deleteTxn(l.txnId!);
    }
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

  /// [fee]: true adds a bank transfer fee to money that leaves a bank
  /// account (an expense or a debt payment), false removes it, null keeps
  /// what there was (transfers between accounts always get it).
  /// [auto]: a new salary in a month's last days counts for the next month
  /// (false when the month was chosen by hand).
  Future<void> saveTxn(Txn t, {bool? fee, bool auto = true}) async {
    if (auto && t.forMonth == null && !txns.any((x) => x.id == t.id)) {
      final m = autoMonth(t.kind, t.categoryId, t.date);
      if (m != null) t = t.withMonth(m);
    }
    final before = t.categoryId == null ? 0 : spentIn(t.categoryId!, DateTime.now());
    final old = txns.where((x) => x.id == t.id).firstOrNull;
    final adjusted = old != null && old.categoryId == t.categoryId && old.kind == TxnKind.expense
        ? before - old.amount
        : before;
    await _db.saveTxn(t, currentSpaceId);
    if (t.kind == TxnKind.transfer || old?.kind == TxnKind.transfer || fee != null || hasFee(t.id)) {
      await _applyTransferFee(t, want: fee);
    }
    await _afterLocalChange();
    _checkBudget(t, adjusted);
    try {
      await alertUnusual(t);
    } catch (e, st) {
      logError('alertUnusual', e, st);
    }
  }

  Future<void> deleteTxn(String id) async {
    if (id.startsWith('wish-') && _installmentBills(id.substring(5)).isNotEmpty) {
      return _dropInstallmentPurchase(id.substring(5));
    }
    await _db.deleteTxn(id);
    if (_allTxns.any((x) => x.id == 'fee-$id')) await _db.deleteTxn('fee-$id');
    await _afterLocalChange();
  }

  /// A purchase by installments is one thing: deleting its first payment or
  /// its installments bill deletes both, and the item is not bought any more.
  Future<void> _dropInstallmentPurchase(String wishId) async {
    final w = wishlist.where((x) => x.id == wishId).firstOrNull;
    if (w != null && w.bought) {
      await _db.saveRow('wishlist', w.copyWith(bought: false, clearDate: true).toMap(), wishSpaceId);
    }
    if (_allTxns.any((t) => t.id == 'wish-$wishId')) await _db.deleteTxn('wish-$wishId');
    await _dropBills(wishId);
    await _afterLocalChange();
  }

  /// The bills deleted with a purchase, by item: «تراجع» brings back those
  /// only (never a bill left deleted by an earlier purchase of the same item).
  final _droppedBills = <String, List<String>>{};

  Future<void> _dropBills(String wishId) async {
    final ids = [for (final r in _installmentBills(wishId)) r.id];
    for (final id in ids) {
      await _db.deleteRecurring(id);
    }
    _droppedBills[wishId] = ids;
  }

  /// «تراجع» after [_dropInstallmentPurchase]: both back, the item bought again.
  Future<void> _restoreInstallmentPurchase(String wishId) async {
    await _db.restoreTxn('wish-$wishId');
    for (final id in _droppedBills.remove(wishId) ?? const <String>[]) {
      await _db.restoreRow('recurring', id);
    }
    await _afterLocalChange();
    final w = wishlist.where((x) => x.id == wishId).firstOrNull;
    final t = _allTxns.where((x) => x.id == 'wish-$wishId').firstOrNull;
    if (w != null && !w.bought && t != null) {
      await _db.saveRow('wishlist', w.copyWith(bought: true, boughtDate: t.date).toMap(), wishSpaceId);
      await _afterLocalChange();
    }
  }

  /// Brings back a deleted row of [table] (the «تراجع» button).
  Future<void> restoreRow(String table, String id) async {
    if (table == 'recurring' && installmentWish(id) != null) return _restoreInstallmentPurchase(installmentWish(id)!);
    await _db.restoreRow(table, id);
    await _afterLocalChange();
  }

  /// Brings back a deleted transaction (and its transfer fee) as it was.
  Future<void> restoreTxn(String id) async {
    if (id.startsWith('wish-') && (_droppedBills[id.substring(5)]?.isNotEmpty ?? false)) {
      return _restoreInstallmentPurchase(id.substring(5));
    }
    await _db.restoreTxn(id);
    await _db.restoreTxn('fee-$id');
    await _afterLocalChange();
  }

  // ---------------- transfer fees ----------------

  /// Bank transfer fee: 0.58 SAR up to 2,500, 1.15 up to 20,000, 5.75 above. None when cash is involved.
  int? transferFeeFor(String? fromId, String? toId, int amount) {
    final from = account(fromId), to = account(toId);
    if (from == null || to == null) return null;
    if (from.type == AccountType.cash || to.type == AccountType.cash) return null;
    return amount <= 250000
        ? 58
        : amount <= 2000000
        ? 115
        : 575;
  }

  /// Whether the transaction [id] has a bank transfer fee (`fee-<id>`).
  bool hasFee(String id) => feeOf(id) != null;

  /// Bills and debts paid by bank transfer: their payment starts with the
  /// transfer fee ticked (it can still be unticked when paying). By id.
  Set<String> get _feeDefaults => {...?prefs['fee_default']?.split(',').where((x) => x.isNotEmpty)};

  bool feeByDefault(String id) => _feeDefaults.contains(id);

  Future<void> setFeeByDefault(String id, bool on) {
    final ids = _feeDefaults;
    on ? ids.add(id) : ids.remove(id);
    return setPref('fee_default', ids.isEmpty ? null : ids.join(','));
  }

  /// The bank transfer fee recorded with the transaction [id], if any.
  int? feeOf(String id) {
    if (!identical(_feeOf, _allTxns)) {
      _feeOf = _allTxns;
      _fees = {
        for (final t in _allTxns)
          if (t.id.startsWith('fee-')) t.id.substring(4): t.amount,
      };
    }
    return _fees[id];
  }

  List<Txn>? _feeOf;
  Map<String, int> _fees = {};

  /// The fee of sending [amount] by bank transfer from [accountId] (none from cash).
  int? sendFeeFor(String? accountId, int amount) {
    final a = account(accountId);
    if (a == null || a.type == AccountType.cash) return null;
    return amount <= 250000
        ? 58
        : amount <= 2000000
        ? 115
        : 575;
  }

  /// Keeps the fee expense of a transaction in step with it (id `fee-<id>`).
  /// A transfer between my accounts always has it; an expense or a debt
  /// payment when [want] (or, when null, when it had one already).
  /// The fee of an expense goes to the same category, so the category's
  /// totals show what it really cost; other fees go to «رسوم بنكية».
  Future<void> _applyTransferFee(Txn t, {bool? want}) async {
    final feeId = 'fee-${t.id}';
    final exists = _allTxns.any((x) => x.id == feeId);
    final int? fee;
    if (t.kind == TxnKind.transfer) {
      fee = transferFeeFor(t.accountId, t.toAccountId, t.amount);
    } else if (t.kind == TxnKind.expense || t.kind == TxnKind.debtOut) {
      fee = (want ?? exists) ? sendFeeFor(t.accountId, t.amount) : null;
    } else {
      fee = null;
    }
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
        categoryId: t.kind == TxnKind.expense && category(t.categoryId) != null ? t.categoryId : await _feeCategoryId(),
        date: t.date,
        forMonth: t.forMonth,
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
  ///
  /// A second party ([secondPart], named [secondName]) is paid in the same
  /// operation from [secondAccountId] (e.g. cash): their part arrives with
  /// the income as a debt in their name and is settled at once.
  Future<void> saveSharedIncome(
    Txn income,
    int othersPart, {
    int secondPart = 0,
    String secondName = '',
    String? secondAccountId,
  }) async {
    final second = secondName.trim().isEmpty ? 0 : secondPart;
    final mine = income.amount - othersPart - second;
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
    if (second > 0) {
      final from = category(income.categoryId)?.name ?? '';
      await passThrough(
        secondName.trim(),
        second,
        income.accountId,
        secondAccountId ?? income.accountId,
        income.date,
        'in2-${income.id}',
        income.note.isNotEmpty ? income.note : (from.isEmpty ? 'من دخل مشترك' : 'من دخل «$from»'),
      );
    }
    if (othersPart <= 0) return;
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
    final isNew = !categories.any((x) => x.id == c.id);
    await _db.saveCategory(c, currentSpaceId);
    if (isNew) {
      final last = categories.length;
      await _db.updateRows('categories', [
        {'id': c.id, 'pos': last},
      ]);
    }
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
  Future<void> addToDebt(Debt d, int amount, String accountId, DateTime date, String note, {String? id}) async {
    await _db.saveDebtRow(d.copyWith(amount: d.amount + amount), currentSpaceId);
    await _db.saveTxn(
      Txn(
        id: id ?? 'add-${d.id}-${DateTime.now().microsecondsSinceEpoch}',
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

  /// Changes one part of a debt (its start or a later addition) on its own;
  /// the debt's total follows the difference.
  Future<void> editDebtEntry(Debt d, Txn t, int amount, String accountId, DateTime date, String note) async {
    await _db.saveTxn(
      Txn(
        id: t.id,
        kind: t.kind,
        amount: amount,
        accountId: accountId,
        date: date,
        note: note,
        debtId: d.id,
        receipt: t.receipt,
      ),
      currentSpaceId,
    );
    final opening = openingTxnOf(d);
    await _db.saveDebtRow(
      d.copyWith(amount: d.amount - t.amount + amount, startDate: opening?.id == t.id ? date : null),
      currentSpaceId,
    );
    await _afterLocalChange();
  }

  /// Undoes one addition to a debt.
  /// [amount] overrides the debt's new total.
  Future<void> removeDebtIncrease(Debt d, Txn t, {int? amount}) async {
    await _db.deleteTxn(t.id);
    await _db.saveDebtRow(d.copyWith(amount: amount ?? d.amount - t.amount), currentSpaceId);
    await _afterLocalChange();
  }

  /// Changes the single due date without rewriting the schedule or transactions.
  Future<bool> setFullDebtDueDate(Debt d, DateTime date, {bool replacePlan = false}) async {
    final current = debt(d.id);
    if (current == null || !current.hasFullDueDate || isClosed(current)) return false;
    if (current.plan.isNotEmpty && !replacePlan) return false;
    await _db.updateRows('debts', [
      {'id': current.id, 'due_date': dayString(date), if (replacePlan) 'plan': null},
    ]);
    await _afterLocalChange();
    return true;
  }

  /// Sets the planned payment of a debt for one month (0 removes it).
  Future<void> setDebtPlan(Debt d, String month, int amount) async {
    final plan = {...planOf(debt(d.id) ?? d)};
    // A 0 is kept, so a debt with a due date can be moved out of its month.
    plan[month] = amount < 0 ? 0 : amount;
    await replaceDebtPlan(d, plan);
  }

  Future<void> replaceDebtPlan(Debt d, Map<String, int> plan) async {
    final clean = {
      for (final e in plan.entries)
        if (e.value >= 0) e.key: e.value,
    };
    await _db.updateRows('debts', [
      {'id': d.id, 'plan': clean.isEmpty ? null : jsonEncode(clean)},
    ]);
    // The budget follows the plan: an amount set by hand for this debt there gives way.
    for (final k in prefs.keys.toList()) {
      if (k == 'plan_d:${d.id}' || k.startsWith('plan_d:${d.id}_')) await setPref(k, null);
    }
    await _afterLocalChange();
  }

  /// Repeats [amount] every month after [from] until the debt is covered by the plan.
  Future<void> fillDebtPlan(Debt d, DateTime from, int amount) async {
    if (amount <= 0) return;
    final cur = debt(d.id) ?? d;
    final now = DateTime.now();
    final plan = <String, int>{
      for (final e in planOf(cur).entries)
        if (e.key.compareTo(FinanceQueries.monthKey(from)) <= 0) e.key: e.value,
    };
    var left = remainingOf(cur);
    for (var m = DateTime(now.year, now.month); !m.isAfter(from); m = DateTime(m.year, m.month + 1)) {
      left -= m.year == now.year && m.month == now.month
          ? plannedLeft(
              Debt(
                id: cur.id,
                direction: cur.direction,
                person: cur.person,
                amount: cur.amount,
                mode: cur.mode,
                startDate: cur.startDate,
                plan: plan,
              ),
              m,
            )
          : (plan[FinanceQueries.monthKey(m)] ?? 0);
    }
    for (var k = 1; left > 0 && k <= 60; k++) {
      final m = DateTime(from.year, from.month + k);
      final a = amount < left ? amount : left;
      plan[FinanceQueries.monthKey(m)] = a;
      left -= a;
    }
    await replaceDebtPlan(cur, plan);
  }

  /// Whether any transaction already touched this account.
  bool accountUsed(String accountId) => txns.any((t) => t.accountId == accountId || t.toAccountId == accountId);

  /// Brings an account to its real balance with a visible adjustment transaction
  /// (deleting it undoes the adjustment). Returns false when nothing changed.
  /// The settlement category's name: its operations stay out of the budget and the averages.
  static const adjustmentName = 'تسوية رصيد';

  /// Records the gap to [actual] as a settlement. With [atDate], [actual] is
  /// the balance at the end of [date] (a month closed), else the balance now.
  Future<bool> adjustBalance(String accountId, int actual, DateTime date, {bool atDate = false}) async {
    final diff = actual - (atDate ? accountBalanceAt(accountId, date) : balanceOf(accountId));
    if (diff == 0) return false;
    final kind = diff > 0 ? TxnKind.income : TxnKind.expense;
    const name = adjustmentName;
    var cat = categories.where((c) => c.kind == kind && c.name == name).firstOrNull;
    if (cat == null) {
      cat = Category(
        id: newId(),
        name: name,
        kind: kind,
        icon: kind == TxnKind.income ? 'other_in' : 'other_out',
        color: 0xFF78909C,
      );
      await _db.saveCategory(cat, currentSpaceId);
      categories = [...categories, cat];
    }
    await saveTxn(
      Txn(
        id: 'adj-${newId()}',
        kind: kind,
        amount: diff.abs(),
        accountId: accountId,
        categoryId: cat.id,
        date: date,
        note: 'تسوية الرصيد إلى ${formatMoney(actual, mask: false)}',
      ),
    );
    return true;
  }

  Future<void> saveDebt(
    Debt d,
    List<Installment> schedule, {
    String? accountId,
    String? openingId,
    bool clearPlan = false,
  }) async {
    await _db.saveDebt(d, schedule, currentSpaceId, clearPlan: clearPlan);
    final existing = openingTxnOf(d);
    if (accountId == null) {
      if (existing != null) await _db.deleteTxn(existing.id);
    } else {
      await _db.saveTxn(
        Txn(
          id: existing?.id ?? openingId ?? newId(),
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

  /// Open debts with the same person in the same direction.
  List<Debt> debtsWith(String person, DebtDirection dir) => openDebts(dir).where((d) => d.person == person).toList();

  /// One payment to (or from) a person, spread over all their open debts,
  /// earliest due first: installments by date, then debts without a date.
  /// Returns what was left over when the amount is more than all of it.
  Future<int> payPerson(
    String person,
    DebtDirection dir,
    int amount,
    String accountId,
    DateTime date,
    String note, {
    bool fee = false,
  }) async {
    final items = <(Debt, DateTime, int)>[];
    for (final d in debtsWith(person, dir)) {
      if (d.mode == DebtMode.scheduled) {
        final cov = installmentCoverage(d);
        for (final i in scheduleOf(d)) {
          final left = i.amount - (cov[i.id] ?? 0);
          if (left > 0) items.add((d, i.dueDate, left));
        }
        // Anything above the schedule (rare) comes last for that debt.
        final scheduled = scheduleOf(d).fold<int>(0, (s, i) => s + i.amount);
        final extra = remainingOf(d) - items.where((x) => x.$1.id == d.id).fold<int>(0, (s, x) => s + x.$3);
        if (extra > 0 && scheduled < d.amount) items.add((d, DateTime(9999), extra));
      } else {
        items.add((d, nextDue(d)?.$1 ?? d.dueDate ?? DateTime(9999), remainingOf(d)));
      }
    }
    items.sort((a, b) => a.$2.compareTo(b.$2));
    var left = amount;
    final perDebt = <String, int>{};
    final byId = <String, Debt>{};
    for (final (d, _, due) in items) {
      if (left == 0) break;
      final take = left < due ? left : due;
      perDebt[d.id] = (perDebt[d.id] ?? 0) + take;
      byId[d.id] = d;
      left -= take;
    }
    String? firstId;
    for (final e in perDebt.entries) {
      final d = byId[e.key]!;
      final id = newId();
      firstId ??= id;
      await _db.saveTxn(
        Txn(
          id: id,
          kind: d.paymentKind,
          amount: e.value,
          accountId: accountId,
          date: date,
          note: note.isEmpty ? 'سداد مجمّع' : note,
          debtId: d.id,
        ),
        currentSpaceId,
      );
    }
    // One transfer, one fee (by the whole amount sent), kept with the first payment.
    final sendFee = fee && dir == DebtDirection.iOwe ? sendFeeFor(accountId, amount - left) : null;
    if (firstId != null && sendFee != null) {
      await _db.saveTxn(
        Txn(
          id: 'fee-$firstId',
          kind: TxnKind.expense,
          amount: sendFee,
          accountId: accountId,
          categoryId: await _feeCategoryId(),
          date: date,
          note: 'رسوم تحويل',
        ),
        currentSpaceId,
      );
    }
    await _afterLocalChange();
    return left;
  }

  Future<void> addPayment(Debt d, int amount, String accountId, DateTime date, String note, {bool? fee}) => saveTxn(
    Txn(id: newId(), kind: d.paymentKind, amount: amount, accountId: accountId, date: date, note: note, debtId: d.id),
    fee: fee,
  );

  Future<void> deleteDebt(String id) async {
    await _db.deleteDebt(id);
    await _afterLocalChange();
  }
}
