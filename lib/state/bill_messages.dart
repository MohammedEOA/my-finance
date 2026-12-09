import '../data/models.dart';
import '../util/bank_sms.dart';
import 'app_state.dart';

/// Bank messages for bills and subscriptions: the message pays the bill (or
/// matches the subscription already recorded) instead of making a new expense.
extension BillMessages on AppState {
  /// Expense bills and subscriptions a message can belong to.
  List<Recurring> get billChoices =>
      recurring.where((r) => r.active && r.kind == TxnKind.expense).toList()
        ..sort((a, b) => a.dueDate.compareTo(b.dueDate));

  /// Open debts a bank message can pay: mine for money out, others' for money in.
  List<Debt> debtChoices(TxnKind kind) => kind == TxnKind.expense
      ? openDebts(DebtDirection.iOwe)
      : kind == TxnKind.income
      ? openDebts(DebtDirection.owedToMe)
      : const [];

  /// [amount] is [due], or differs by no more than a transfer fee (1.15).
  static bool matchesAmount(int amount, int due) => due > 0 && (amount - due).abs() <= 115;

  /// The message's amount matches the debt's next payment or all that is left.
  bool debtMatches(Debt d, int amount) =>
      matchesAmount(amount, remainingOf(d)) || matchesAmount(amount, nextDue(d)?.$2 ?? 0);

  /// The bill this message most likely pays: the one chosen before for the
  /// same place, else one with (about) the same amount due near that date.
  Recurring? billForMessage(BankSms m, DateTime date) {
    final place = placeKey(m.merchant);
    final learnt = place == null ? null : prefs['bill_$place'];
    if (learnt != null) {
      final r = billChoices.where((r) => r.id == learnt).firstOrNull;
      if (r != null) return r;
    }
    Recurring? best;
    var bestGap = 1 << 30;
    for (final r in billChoices) {
      final tolerance = (r.amount * 0.03).round().clamp(100, 1 << 30);
      if ((r.amount - m.amount).abs() > tolerance) continue;
      final gap = r.dueDate.difference(date).inDays.abs();
      final recorded = _occurrenceNear(r, date) != null;
      if (gap > 10 && !recorded) continue;
      if (gap < bestGap) {
        best = r;
        bestGap = gap;
      }
    }
    return best;
  }

  /// The subscription's transaction recorded by itself near [date], if any.
  Txn? _occurrenceNear(Recurring r, DateTime date) =>
      txns.where((t) => t.id.startsWith('r-${r.id}-') && t.date.difference(date).inDays.abs() <= 10).firstOrNull;

  /// Records the message as this bill's payment. A bill waiting for «تم» is
  /// paid (in part if less); a subscription recorded by itself keeps one
  /// transaction for the month, corrected to the bank's amount, account and date.
  Future<void> payBillFromMessage(Recurring r, int amount, String accountId, DateTime date, {String? place}) async {
    if (place != null) await setPref('bill_$place', r.id);
    if (r.confirm) {
      if (amount >= billLeft(r)) {
        await markBillPaid(r, amount: amount, paidOn: date, accountId: accountId);
      } else {
        await payBillPartly(r, amount, paidOn: date, accountId: accountId);
      }
      return;
    }
    final existing = _occurrenceNear(r, date);
    // Not recorded yet: use the id of the coming occurrence, so it is not recorded twice later.
    final occurrence = r.nextDate.difference(date).inDays.abs() <= 10 ? r.nextDate : date;
    await saveTxn(
      Txn(
        id: existing?.id ?? 'r-${r.id}-${dayString(occurrence)}',
        kind: TxnKind.expense,
        amount: amount,
        accountId: accountId,
        categoryId: r.categoryId,
        date: DateTime(date.year, date.month, date.day),
        note: r.note,
        receipt: existing?.receipt,
      ),
    );
  }
}
