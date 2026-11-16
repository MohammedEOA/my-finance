import '../data/models.dart';
import '../util/format.dart';
import 'app_state.dart';

/// One amount received from freelance work and where it went.
///
/// It is kept as ordinary records so it counts everywhere in the app:
/// * `fl-<k>`: my share, income into the receiving account;
/// * `add-<debt>-fl-<k>` (or `open-<debt>-fl-<k>` when it started the debt):
///   the first party's part, held for them (a debt in their name, paid once a
///   week);
/// * `add-<debt>-fl2-<k>` / `open-…` and `pay-<debt>-fl2-<k>`: the second
///   party's part, a debt in their name that arrives with the money and is
///   paid in the same operation, from any account;
/// * `fl-<k>-2`: older receipts (v0.7.7) kept the second part as an expense.
class FreelanceReceipt {
  final String id;
  final Txn? income;
  final Txn? first;
  final Txn? secondIn;
  final Txn? secondPay;
  final Txn? legacySecond;
  final String secondName;
  const FreelanceReceipt(
    this.id, {
    this.income,
    this.first,
    this.secondIn,
    this.secondPay,
    this.legacySecond,
    this.secondName = '',
  });

  Txn get anchor => (income ?? first ?? secondIn ?? secondPay ?? legacySecond)!;
  DateTime get date => anchor.date;
  String get accountId => anchor.accountId;
  String get note => income?.note ?? '';
  int get firstPart => first?.amount ?? 0;
  int get secondPart => secondIn?.amount ?? legacySecond?.amount ?? 0;
  int get mine => (income?.amount ?? 0) - (legacySecond?.amount ?? 0);
  int get total => mine + firstPart + secondPart;
  String? get secondAccountId => secondPay?.accountId ?? legacySecond?.accountId;
}

final _keyRe = RegExp(r'(?:^fl-|-fl2?-)([0-9a-f]+)(-2)?$');

extension Freelance on AppState {
  List<FreelanceReceipt> get freelanceReceipts {
    final parts = <String, Map<String, Txn>>{};
    for (final t in txns) {
      final m = _keyRe.firstMatch(t.id);
      if (m == null) continue;
      final k = m.group(1)!;
      final String role;
      if (t.id.startsWith('fl-')) {
        role = m.group(2) != null ? 'legacy' : 'income';
      } else if (t.id.contains('-fl2-')) {
        role = t.id.startsWith('pay-') ? 'pay' : 'in';
      } else {
        role = 'first';
      }
      parts.putIfAbsent(k, () => {})[role] = t;
    }
    // Income recorded from the add button in the freelance category counts too.
    final cat = freelanceIncomeCategory;
    final out = [
      if (cat != null)
        for (final t in txns)
          if (t.kind == TxnKind.income && t.categoryId == cat && !t.id.startsWith('fl-'))
            FreelanceReceipt('txn:${t.id}', income: t),
      for (final e in parts.entries)
        FreelanceReceipt(
          e.key,
          income: e.value['income'],
          first: e.value['first'],
          secondIn: e.value['in'],
          secondPay: e.value['pay'],
          legacySecond: e.value['legacy'],
          secondName: debt(e.value['in']?.debtId)?.person ?? e.value['legacy']?.note ?? '',
        ),
    ];
    out.sort((a, b) => b.date.compareTo(a.date));
    return out;
  }

  /// The first party (paid weekly): whoever got the latest first part.
  String get freelanceWeekly {
    for (final r in freelanceReceipts) {
      final d = debt(r.first?.debtId);
      if (d != null) return d.person;
    }
    return '';
  }

  /// Names of second parties, the latest first.
  List<String> get freelanceSecondNames {
    final out = <String>[];
    for (final r in freelanceReceipts) {
      final n = r.secondName.trim();
      if (n.isNotEmpty && !out.contains(n)) out.add(n);
    }
    return out;
  }

  /// The latest debt owed to [name].
  Debt? personDebt(String name) {
    if (name.isEmpty) return null;
    final list = debts.where((d) => d.direction == DebtDirection.iOwe && d.person == name).toList()
      ..sort((a, b) => b.startDate.compareTo(a.startDate));
    return list.firstOrNull;
  }

  /// The weekly party's debt.
  Debt? freelanceDebt([String? name]) => personDebt(name ?? freelanceWeekly);

  /// Held for the weekly party and not yet paid to them.
  int get freelanceOwed {
    final who = freelanceWeekly;
    if (who.isEmpty) return 0;
    return debts
        .where((d) => d.direction == DebtDirection.iOwe && d.person == who)
        .fold(0, (a, d) => a + remainingOf(d));
  }

  String? get freelanceIncomeCategory {
    for (final t in txns) {
      if (t.id.startsWith('fl-') && t.kind == TxnKind.income && category(t.categoryId) != null) return t.categoryId;
    }
    final inc = categoriesOf(TxnKind.income);
    return (inc.where((c) => c.icon == 'freelance').firstOrNull ?? inc.where((c) => c.name.contains('حر')).firstOrNull)
        ?.id;
  }

  /// Adds [amount] to what is owed to [name] (one debt per person, reopened
  /// when needed); the money arrives in [accountId]. Ids end with [tag].
  /// Returns the debt.
  Future<Debt> holdFor(String name, int amount, String accountId, DateTime day, String tag, String note) async {
    final d = personDebt(name);
    if (d != null) {
      await addToDebt(d, amount, accountId, day, note, id: 'add-${d.id}-$tag');
      return debt(d.id)!;
    }
    final nd = Debt(
      id: newId(),
      direction: DebtDirection.iOwe,
      person: name,
      amount: amount,
      mode: DebtMode.lump,
      startDate: day,
      note: note,
    );
    await saveDebt(nd, const [], accountId: accountId, openingId: 'open-${nd.id}-$tag');
    return debt(nd.id)!;
  }

  /// Money that passes through: it arrives in [inAccount] for [name] and is
  /// paid to them at once from [outAccount] (a debt opened and settled).
  Future<void> passThrough(
    String name,
    int amount,
    String inAccount,
    String outAccount,
    DateTime day,
    String tag,
    String note,
  ) async {
    final d = await holdFor(name, amount, inAccount, day, tag, note);
    await saveTxn(
      Txn(
        id: 'pay-${d.id}-$tag',
        kind: d.paymentKind,
        amount: amount,
        accountId: outAccount,
        date: day,
        note: note,
        debtId: d.id,
      ),
    );
  }

  /// Undoes one addition made by [holdFor] (and its payment, if any).
  Future<void> releaseHold(Txn added, [Txn? payment]) async {
    if (payment != null) await deleteTxn(payment.id);
    final d = debt(added.debtId);
    if (d == null) return deleteTxn(added.id);
    final paid = paidOf(d);
    if (d.amount <= added.amount && paid == 0) return deleteDebt(d.id);
    // Payments already made stay; the total never drops below them.
    final left = d.amount - added.amount;
    await removeDebtIncrease(d, added, amount: left < paid ? paid : left);
  }

  /// Records (or replaces) a receipt. [first] is held for [firstName] and paid
  /// weekly; [second] is paid now to [secondName] from [secondAccountId].
  Future<void> saveFreelance({
    String? id,
    required int total,
    required String accountId,
    required String incomeCategoryId,
    required DateTime date,
    String note = '',
    int first = 0,
    String firstName = '',
    int second = 0,
    String secondName = '',
    String? secondAccountId,
  }) async {
    // An edit replaces the old records (deleted rows can't be reused by id).
    if (id != null) await deleteFreelance(id);
    final key = newId();
    final day = DateTime(date.year, date.month, date.day);
    final mine = total - first - second;
    if (mine > 0) {
      await saveTxn(
        Txn(
          id: 'fl-$key',
          kind: TxnKind.income,
          amount: mine,
          accountId: accountId,
          categoryId: incomeCategoryId,
          date: day,
          note: note,
        ),
      );
    }
    final from = 'من استلام ${formatShortDate(day)}';
    if (first > 0 && firstName.trim().isNotEmpty) {
      await holdFor(firstName.trim(), first, accountId, day, 'fl-$key', from);
    }
    if (second > 0 && secondName.trim().isNotEmpty) {
      await passThrough(secondName.trim(), second, accountId, secondAccountId ?? accountId, day, 'fl2-$key', from);
    }
  }

  Future<void> deleteFreelance(String id) async {
    final r = freelanceReceipts.where((x) => x.id == id).firstOrNull;
    if (r == null) return;
    if (r.first != null) await releaseHold(r.first!);
    if (r.secondIn != null) {
      await releaseHold(r.secondIn!, r.secondPay);
    } else if (r.secondPay != null) {
      await deleteTxn(r.secondPay!.id);
    }
    if (r.legacySecond != null) await deleteTxn(r.legacySecond!.id);
    if (r.income != null) await deleteTxn(r.income!.id);
  }

  /// Pays the weekly party what is held for them.
  Future<void> payFreelanceWeekly(int amount, String accountId, DateTime date) async {
    final who = freelanceWeekly;
    if (who.isEmpty || amount <= 0) return;
    await payPerson(who, DebtDirection.iOwe, amount, accountId, date, 'سداد العمل الحر');
  }
}
