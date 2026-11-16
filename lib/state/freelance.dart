import '../data/models.dart';
import '../util/format.dart';
import 'app_state.dart';

/// One amount received from freelance work and where it went.
///
/// It is kept as ordinary records so it counts everywhere in the app:
/// * `fl-<id>`: income into the receiving account (my share plus the second
///   party's part, which leaves again right away);
/// * `add-<debt>-fl-<id>` (or `open-<debt>-fl-<id>` when it started the
///   debt): the first party's part, added to what is owed to them (a debt in
///   their name, paid once a week);
/// * `fl-<id>-2`: the second party's part, an expense paid at once from any
///   account (its note holds their name).
class FreelanceReceipt {
  final String id;
  final Txn income;
  final Txn? first;
  final Txn? second;
  const FreelanceReceipt(this.id, this.income, this.first, this.second);

  DateTime get date => income.date;
  int get firstPart => first?.amount ?? 0;
  int get secondPart => second?.amount ?? 0;
  int get total => income.amount + firstPart;
  int get mine => income.amount - secondPart;
  String get secondName => second?.note ?? '';
}

extension Freelance on AppState {
  static const prefix = 'fl-';

  List<FreelanceReceipt> get freelanceReceipts {
    final byId = {for (final t in txns) t.id: t};
    final firsts = <String, Txn>{};
    for (final t in txns) {
      final k = t.id.indexOf('-fl-');
      if (t.debtId != null && t.kind == TxnKind.debtIn && k > 0) firsts[t.id.substring(k + 4)] = t;
    }
    return [
      for (final t in txns)
        if (t.id.startsWith(prefix) && t.kind == TxnKind.income)
          FreelanceReceipt(t.id.substring(3), t, firsts[t.id.substring(3)], byId['${t.id}-2']),
    ];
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

  /// The weekly party's debt (the latest one in their name).
  Debt? freelanceDebt([String? name]) {
    final who = name ?? freelanceWeekly;
    if (who.isEmpty) return null;
    final list = debts.where((d) => d.direction == DebtDirection.iOwe && d.person == who).toList()
      ..sort((a, b) => b.startDate.compareTo(a.startDate));
    return list.firstOrNull;
  }

  /// Held for the weekly party and not yet paid to them.
  int get freelanceOwed {
    final who = freelanceWeekly;
    if (who.isEmpty) return 0;
    return debts
        .where((d) => d.direction == DebtDirection.iOwe && d.person == who)
        .fold(0, (a, d) => a + remainingOf(d));
  }

  String? get freelanceIncomeCategory {
    final last = freelanceReceipts.firstOrNull?.income.categoryId;
    if (last != null && category(last) != null) return last;
    final inc = categoriesOf(TxnKind.income);
    return (inc.where((c) => c.icon == 'freelance').firstOrNull ?? inc.where((c) => c.name.contains('حر')).firstOrNull)
        ?.id;
  }

  String? get freelanceSecondCategory {
    for (final r in freelanceReceipts) {
      final c = r.second?.categoryId;
      if (c != null && category(c) != null) return c;
    }
    return null;
  }

  /// Records (or replaces) a receipt. [first] goes to [firstName] and is paid
  /// later; [second] is paid now to [secondName] from [secondAccountId].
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
    String? secondCategoryId,
  }) async {
    // An edit replaces the old records (deleted rows can't be reused by id).
    if (id != null) await deleteFreelance(id);
    final key = newId();
    final day = DateTime(date.year, date.month, date.day);
    await saveTxn(
      Txn(
        id: '$prefix$key',
        kind: TxnKind.income,
        amount: total - first,
        accountId: accountId,
        categoryId: incomeCategoryId,
        date: day,
        note: note,
      ),
    );
    if (second > 0 && secondCategoryId != null) {
      await saveTxn(
        Txn(
          id: '$prefix$key-2',
          kind: TxnKind.expense,
          amount: second,
          accountId: secondAccountId ?? accountId,
          categoryId: secondCategoryId,
          date: day,
          note: secondName.trim(),
        ),
      );
    }
    if (first > 0 && firstName.trim().isNotEmpty) {
      final d = freelanceDebt(firstName.trim());
      final note = 'من استلام ${formatShortDate(day)}';
      if (d == null) {
        final id = newId();
        await saveDebt(
          Debt(
            id: id,
            direction: DebtDirection.iOwe,
            person: firstName.trim(),
            amount: first,
            mode: DebtMode.lump,
            startDate: day,
            note: 'العمل الحر: يُسدَّد أسبوعياً',
          ),
          const [],
          accountId: accountId,
          openingId: 'open-$id-fl-$key',
        );
      } else {
        await addToDebt(d, first, accountId, day, note, id: 'add-${d.id}-fl-$key');
      }
    }
  }

  Future<void> deleteFreelance(String id) async {
    final r = freelanceReceipts.where((x) => x.id == id).firstOrNull;
    if (r == null) return;
    if (r.first != null) {
      final d = debt(r.first!.debtId);
      final paid = d == null ? 0 : paidOf(d);
      if (d != null && d.amount <= r.first!.amount && paid == 0) {
        await deleteDebt(d.id);
      } else if (d != null) {
        // Weekly payments already made stay; the total never drops below them.
        final left = d.amount - r.first!.amount;
        await removeDebtIncrease(d, r.first!, amount: left < paid ? paid : left);
      } else {
        await deleteTxn(r.first!.id);
      }
    }
    if (r.second != null) await deleteTxn(r.second!.id);
    await deleteTxn(r.income.id);
  }

  /// Pays the weekly party what is held for them.
  Future<void> payFreelanceWeekly(int amount, String accountId, DateTime date) async {
    final who = freelanceWeekly;
    if (who.isEmpty || amount <= 0) return;
    await payPerson(who, DebtDirection.iOwe, amount, accountId, date, 'سداد العمل الحر');
  }
}
