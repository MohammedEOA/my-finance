import '../data/purchases.dart';
import 'app_state.dart';
import 'forecast.dart';
import 'runway.dart';

/// Buying a wishlist item in a month, against the plan without it.
class WishOption {
  final DateTime month;

  /// The balance at the end of this month and the next.
  final int endThis, endNext;

  /// The lowest balance before the next income (bought today this month; put
  /// off, after the income), with the usual spending too, and with the bills
  /// and installments only.
  final int lowest, lowestKnown;

  /// The lowest month-end balance over the next 6 months.
  final int lowestMonthEnd;
  final DateTime lowestMonth;
  const WishOption(
    this.month, {
    required this.endThis,
    required this.endNext,
    required this.lowest,
    required this.lowestKnown,
    required this.lowestMonthEnd,
    required this.lowestMonth,
  });
}

extension WishTry on AppState {
  /// «جرّب التأجيل»: buying [w] this month or next month, nothing saved.
  (WishOption, WishOption, Runway) wishTry(WishItem w, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final thisMonth = DateTime(n.year, n.month), nextMonth = DateTime(n.year, n.month + 1);
    final price = w.price ?? 0;
    final base = withWishAt(w.id, null, () => runway(now: n));
    WishOption option(DateTime m) {
      final months = withWishAt(w.id, m, () => plans(count: 6, now: n));
      // Bought now, or (put off) after the income comes.
      final before = m == thisMonth;
      var low = months.first;
      for (final p in months) {
        if (p.endBalance < low.endBalance) low = p;
      }
      return WishOption(
        m,
        endThis: months[0].endBalance,
        endNext: months[1].endBalance,
        lowest: base.lowestAll - (before ? price : 0),
        lowestKnown: base.lowest - (before ? price : 0),
        lowestMonthEnd: low.endBalance,
        lowestMonth: low.month,
      );
    }

    return (option(thisMonth), option(nextMonth), base);
  }
}
