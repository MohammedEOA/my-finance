import 'package:flutter_test/flutter_test.dart';
import 'package:my_finance/mishwar/messages.dart';
import 'package:my_finance/mishwar/models.dart';

void main() {
  test('the group message lists names only when every session was prepaid', () {
    final destination = Dest(id: 'customer', amount: 30000, prepaid: true);
    final trip = Trip(
      id: 'trip',
      no: 1,
      createdAt: DateTime(2026, 11, 27),
      dests: [destination],
      specs: [TripSpec(sid: 'specialist', name: 'سارة', amount: 15000)],
    );
    expect(groupMessage(trip).split('\n'), contains('سارة'));
    expect(groupMessage(trip), isNot(contains('سارة 150')));

    trip.dests.add(Dest(id: 'cash-customer', amount: 30000));
    expect(groupMessage(trip).split('\n'), contains('سارة 150'));
  });
}
