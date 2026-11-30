import 'package:flutter_test/flutter_test.dart';
import 'package:my_finance/mishwar/messages.dart';
import 'package:my_finance/mishwar/models.dart';

void main() {
  test('prepaid: a specialist paid now («حر») keeps the amount, one on the account shows the name only', () {
    final destination = Dest(id: 'customer', amount: 30000, prepaid: true);
    final trip = Trip(
      id: 'trip',
      no: 1,
      createdAt: DateTime(2026, 11, 27),
      dests: [destination],
      specs: [
        TripSpec(sid: 'specialist', name: 'سارة', amount: 15000),
        TripSpec(sid: 'centre', name: 'منى', amount: 12000, paidNow: false),
      ],
    );
    expect(groupMessage(trip).split('\n'), containsAll(['سارة 150', 'منى']));
    expect(groupMessage(trip), isNot(contains('منى 120')));

    trip.dests.add(Dest(id: 'cash-customer', amount: 30000));
    expect(groupMessage(trip).split('\n'), containsAll(['سارة 150', 'منى 120']));
  });
}
