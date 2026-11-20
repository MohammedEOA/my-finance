import '../data/models.dart';
import '../state/app_state.dart';
import '../state/freelance.dart';
import 'models.dart';

/// A trip's money in the freelance records («العمل الحر»).
///
/// At «وصلت»: the delivery price is my income; a specialist paid now is a
/// second party («الجهة الثانية») paid at once; a specialist left on the
/// account and the rest of what was collected are added to what I owe the
/// weekly party, paid weekly. Recorded in the personal space only.
extension TripMoney on AppState {
  /// The weekly party the rest of a trip is owed to.
  String get tripWeeklyName => freelanceWeekly.isNotEmpty ? freelanceWeekly : 'العمل الحر';

  /// Trips are recorded in the personal space (the family never sees them).
  Future<void> toPersonalSpace() async {
    final p = spaces.where((x) => !x.isFamily).firstOrNull;
    if (p != null && p.id != currentSpaceId) await switchSpace(p.id);
  }

  /// What is owed to the weekly party now, in the personal space.
  Future<int> tripOwedNow() async {
    await toPersonalSpace();
    return freelanceOwed;
  }

  /// Records [t] and returns the receipt key.
  Future<String> recordTrip(Trip t, String accountId, {DateTime? at}) async {
    await toPersonalSpace();
    final cat = freelanceIncomeCategory ?? categoriesOf(TxnKind.income).firstOrNull?.id;
    return saveTripReceipt(
      // «مندوب» and the fixed extra are mine; the extra is kept from the session.
      mine: t.fees + t.rates.bonus,
      owed: t.owed,
      seconds: [
        for (final s in t.specs)
          if (s.paidNow) (s.name, s.amount),
      ],
      weeklyName: tripWeeklyName,
      accountId: accountId,
      incomeCategoryId: cat ?? '',
      date: freelanceWorkDay(at ?? DateTime.now()),
      note: '$tripNotePrefix${t.no}',
    );
  }

  /// The freelance week of a moment (Saturday 4 am to Saturday 4 am).
  static DateTime weekOfMoment(DateTime d) => freelanceWeekOf(freelanceWorkDay(d));

  /// Removes what [t] recorded (before reopening or deleting it).
  Future<void> unrecordTrip(Trip t) async {
    if (t.fin.isEmpty) return;
    await toPersonalSpace();
    await deleteFreelance(t.fin);
  }
}
