import '../data/models.dart';
import '../util/format.dart';
import 'app_state.dart';
import 'freelance.dart';

/// A transaction the owner records often, offered as one tap.
class QuickTxn {
  final TxnKind kind;
  final String categoryId;
  final String accountId;
  final String note;

  /// Set only when the amount is the same every time.
  final int? amount;
  final int times;
  const QuickTxn(this.kind, this.categoryId, this.accountId, this.note, this.amount, this.times);
}

/// A problem found in the records, with where to fix it.
class Finding {
  final String title;
  final String detail;
  final Txn? txn;
  final Debt? debt;
  const Finding(this.title, this.detail, {this.txn, this.debt});
}

/// Forecasts, summaries and checks worked out from the records.
extension Insights on AppState {
  /// Entered by hand: not made by a bill, a fee, freelance work or a debt.
  bool isPlain(Txn t) =>
      t.debtId == null &&
      (t.kind == TxnKind.income || t.kind == TxnKind.expense) &&
      !t.id.startsWith('r-') &&
      !t.id.startsWith('fee-') &&
      !t.id.startsWith('fl-') &&
      !isAdjustment(t) &&
      !t.id.startsWith('wish-');

  /// What is recorded again and again in the last three months (at least
  /// three times), the most frequent first.
  List<QuickTxn> quickTxns([int n = 6]) {
    final since = DateTime.now().subtract(const Duration(days: 90));
    final groups = <String, List<Txn>>{};
    for (final t in txns) {
      if (!isPlain(t) || t.categoryId == null || t.date.isBefore(since)) continue;
      if (category(t.categoryId) == null || account(t.accountId) == null) continue;
      (groups['${t.kind.name}|${t.categoryId}|${foldAr(t.note)}'] ??= []).add(t);
    }
    final out = <QuickTxn>[];
    for (final g in groups.values) {
      if (g.length < 3) continue;
      final accounts = <String, int>{};
      for (final t in g) {
        accounts[t.accountId] = (accounts[t.accountId] ?? 0) + 1;
      }
      final account = (accounts.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
      final same = g.every((t) => t.amount == g.first.amount);
      out.add(
        QuickTxn(g.first.kind, g.first.categoryId!, account, g.first.note, same ? g.first.amount : null, g.length),
      );
    }
    out.sort((a, b) => b.times.compareTo(a.times));
    return out.take(n).toList();
  }

  /// Where the month is heading: everyday spending per day (last 30 days,
  /// bills and fees left out), what that makes until the month ends, and what
  /// would be left after it and after everything still to be paid.
  ({int perDay, int daysLeft, int spending, int endBalance}) monthForecast() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final since = today.subtract(const Duration(days: 30));
    var first = today;
    var spent = 0;
    for (final t in txns) {
      if (t.kind != TxnKind.expense || !isPlain(t)) continue;
      if (t.date.isBefore(first)) first = t.date;
      if (t.date.isBefore(since) || t.date.isAfter(now)) continue;
      spent += t.amount;
    }
    // A new user has fewer than 30 days of records: divide by what there is.
    final days = today.difference(first.isBefore(since) ? since : first).inDays.clamp(1, 30);
    final perDay = spent ~/ days;
    final daysLeft = DateTime(now.year, now.month + 1, 0).day - now.day;
    final spending = perDay * daysLeft;
    return (perDay: perDay, daysLeft: daysLeft, spending: spending, endBalance: monthOutlook().balanceAfter - spending);
  }

  /// Categories where this month's spending is well above the usual: at least
  /// 40% and 100 SAR more than the average of the three months before.
  List<({Category category, int now, int usual})> unusualSpending([DateTime? month]) {
    final m = month ?? DateTime.now();
    final cur = byCategory(txnsInMonth(m), TxnKind.expense);
    final before = <String, int>{};
    var months = 0;
    for (var i = 1; i <= 3; i++) {
      final list = txnsInMonth(DateTime(m.year, m.month - i));
      if (list.every(isAdjustment)) continue;
      months++;
      for (final e in byCategory(list, TxnKind.expense)) {
        before[e.key.id] = (before[e.key.id] ?? 0) + e.value;
      }
    }
    if (months == 0) return const [];
    final out = <({Category category, int now, int usual})>[];
    for (final e in cur) {
      final usual = (before[e.key.id] ?? 0) ~/ months;
      if (usual <= 0) continue;
      if (e.value * 100 >= usual * 140 && e.value - usual >= 10000) {
        out.add((category: e.key, now: e.value, usual: usual));
      }
    }
    out.sort((a, b) => (b.now - b.usual).compareTo(a.now - a.usual));
    return out;
  }

  /// Tells the owner once a month per category when spending passes the usual.
  Future<void> alertUnusual(Txn t) async {
    if (t.kind != TxnKind.expense || t.categoryId == null) return;
    final now = DateTime.now();
    if (t.month.year != now.year || t.month.month != now.month) return;
    final hit = unusualSpending().where((u) => u.category.id == t.categoryId).firstOrNull;
    if (hit == null) return;
    final key = 'unusual_${hit.category.id}';
    final month = FinanceQueries.monthKey(now);
    if (await db.getMeta(key) == month) return;
    await db.setMeta(key, month);
    final more = ((hit.now - hit.usual) * 100 / hit.usual).round();
    onAlert?.call(
      'صرف أعلى من المعتاد: ${hit.category.name}',
      'صرفت ${formatMoney(hit.now, mask: false)} هذا الشهر، أكثر من معدلك (${formatMoney(hit.usual, mask: false)}) بـ $more٪',
      'reports',
    );
  }

  /// The month in a few lines (for the notification at the start of the next).
  ({String title, String body}) monthSummary(DateTime month) {
    final list = txnsInMonth(month);
    final income = sumOf(list, TxnKind.income), expense = sumOf(list, TxnKind.expense);
    final top = byCategory(list, TxnKind.expense).firstOrNull;
    final end = DateTime(month.year, month.month + 1, 0), start = DateTime(month.year, month.month, 0);
    final owedNow = debtsAtFor(end), owedBefore = debtsAtFor(start);
    final lines = [
      'الدخل ${formatMoney(income, mask: false)} · المصروف ${formatMoney(expense, mask: false)}',
      if (top != null) 'أكثر تصنيف: ${top.key.name} (${formatMoney(top.value, mask: false)})',
      if (owedBefore != owedNow)
        owedNow < owedBefore
            ? 'ديونك نقصت ${formatMoney(owedBefore - owedNow, mask: false)}'
            : 'ديونك زادت ${formatMoney(owedNow - owedBefore, mask: false)}',
    ];
    return (title: 'ملخص ${formatMonth(month)}', body: lines.join('\n'));
  }

  /// What I owed others at the end of [day].
  int debtsAtFor(DateTime day) {
    final end = DateTime(day.year, day.month, day.day + 1);
    var total = 0;
    for (final d in debts) {
      if (d.direction != DebtDirection.iOwe || !d.startDate.isBefore(end)) continue;
      final list = txnsOfDebt(d.id);
      final later = list
          .where((t) => t.kind == d.openingKind && t.id.startsWith('add-') && !t.date.isBefore(end))
          .fold<int>(0, (a, t) => a + t.amount);
      final paid = list
          .where((t) => t.kind == d.paymentKind && t.date.isBefore(end))
          .fold<int>(0, (a, t) => a + t.amount);
      final left = d.amount - later - paid;
      if (left > 0) total += left;
    }
    return total;
  }

  /// Sends last month's summary once, the first time the app runs in a new month.
  Future<void> sendMonthSummary() async {
    final now = DateTime.now();
    final key = FinanceQueries.monthKey(now);
    final sent = await db.getMeta('summary_month_$currentSpaceId');
    if (sent == key) return;
    await db.setMeta('summary_month_$currentSpaceId', key);
    // The very first run only starts the count.
    if (sent == null) return;
    final last = DateTime(now.year, now.month - 1);
    if (txnsInMonth(last).isEmpty) return;
    final s = monthSummary(last);
    onAlert?.call(s.title, s.body, 'reports');
  }

  /// Tells the owner once when the zakat date they chose arrives.
  Future<void> remindZakat() async {
    final date = prefs['zakat_date'];
    if (date == null || date.compareTo(dayString(DateTime.now())) > 0) return;
    if (prefs['zakat_told'] == date) return;
    await setPref('zakat_told', date);
    onAlert?.call('موعد الزكاة', 'حان الموعد الذي حددته. افتح حاسبة الزكاة من «المزيد».', 'zakat');
  }

  /// What a repeating payment costs in a year.
  int yearlyCost(Recurring r) => switch (r.frequency) {
    Frequency.days => r.amount * 365 ~/ (r.everyDays < 1 ? 1 : r.everyDays),
    Frequency.weekly => r.amount * 52,
    Frequency.monthly => r.amount * 12,
    Frequency.yearly => r.amount,
  };

  /// Records that do not add up. Empty when all is well.
  List<Finding> checkRecords() {
    final out = <Finding>[];
    final accountIds = {for (final a in accounts) a.id};
    final seen = <String, Txn>{};
    for (final t in txns) {
      final when = formatShortDate(t.date);
      if (!accountIds.contains(t.accountId)) {
        out.add(Finding('عملية بلا حساب', '${formatMoney(t.amount)} · $when: حسابها حُذف.', txn: t));
      }
      if (t.kind == TxnKind.transfer) {
        if (t.toAccountId == null || !accountIds.contains(t.toAccountId)) {
          out.add(Finding('تحويل إلى حساب غير موجود', '${formatMoney(t.amount)} · $when', txn: t));
        } else if (t.toAccountId == t.accountId) {
          out.add(Finding('تحويل من الحساب إلى نفسه', '${formatMoney(t.amount)} · $when', txn: t));
        }
      }
      if (t.debtId != null && debt(t.debtId) == null) {
        out.add(Finding('عملية دين بلا دين', '${formatMoney(t.amount)} · $when: الدين المرتبط بها حُذف.', txn: t));
      }
      if (t.debtId == null &&
          (t.kind == TxnKind.income || t.kind == TxnKind.expense) &&
          t.categoryId != null &&
          category(t.categoryId) == null) {
        out.add(Finding('عملية بتصنيف محذوف', '${formatMoney(t.amount)} · $when', txn: t));
      }
      if (isPlain(t)) {
        final key = '${t.kind.name}|${t.amount}|${t.accountId}|${t.categoryId}|${dayString(t.date)}|${t.note}';
        final other = seen[key];
        if (other != null && t.createdAt != null && other.createdAt != null) {
          // Entered twice within two minutes: most likely a double tap.
          if (other.createdAt!.difference(t.createdAt!).inSeconds.abs() <= 120) {
            out.add(
              Finding('عملية قد تكون مكررة', '${formatMoney(t.amount)} · $when: سُجلت مرتين في نفس اللحظة.', txn: t),
            );
          }
        }
        seen[key] = t;
      }
    }
    final weekly = freelanceWeekly;
    for (final d in debts) {
      final paid = paidOf(d);
      // The freelance party's account may go below zero on purpose.
      if (paid > d.amount && !(d.direction == DebtDirection.iOwe && d.person == weekly)) {
        out.add(
          Finding(
            'دين سُدد أكثر من قيمته',
            '${d.person}: الدين ${formatMoney(d.amount)} والمسدد ${formatMoney(paid)}.',
            debt: d,
          ),
        );
      }
    }
    for (final r in freelanceReceipts) {
      if (r.secondIn != null && r.secondPay == null) {
        out.add(
          Finding(
            'استلام عمل حر لم يُدفع جزؤه الثاني',
            '${formatShortDate(r.date)} · ${r.secondName}: ${formatMoney(r.secondPart)} مسجل له ولم يُسجل دفعه.',
            txn: r.secondIn,
          ),
        );
      } else if (r.secondIn == null && r.secondPay != null) {
        out.add(
          Finding(
            'دفع للجهة الثانية بلا استلام',
            '${formatShortDate(r.date)}: ${formatMoney(r.secondPay!.amount)}',
            txn: r.secondPay,
          ),
        );
      }
    }
    return out;
  }

  /// Balance of one account at the end of [day].
  int accountBalanceAt(String accountId, DateTime day) {
    final end = DateTime(day.year, day.month, day.day + 1);
    var total = account(accountId)?.openingBalance ?? 0;
    for (final t in txns) {
      if (!t.date.isBefore(end)) continue;
      switch (t.kind) {
        case TxnKind.income || TxnKind.debtIn:
          if (t.accountId == accountId) total += t.amount;
        case TxnKind.expense || TxnKind.debtOut:
          if (t.accountId == accountId) total -= t.amount;
        case TxnKind.transfer:
          if (t.accountId == accountId) total -= t.amount;
          if (t.toAccountId == accountId) total += t.amount;
      }
    }
    return total;
  }

  /// What zakat is counted on: money in the accounts, plus what people owe me,
  /// minus what I owe (each part optional, chosen on the screen).
  /// Money kept for others (أمانات) is never mine: always left out.
  ({int money, int owedToMe, int iOwe}) zakatBase() => (
    money: activeAccounts.fold(0, (a, x) => a + balanceOf(x.id)) - trustHeld(),
    owedToMe: totalRemaining(DebtDirection.owedToMe),
    iOwe: totalRemaining(DebtDirection.iOwe) - trustHeld(),
  );
}
