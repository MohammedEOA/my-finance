import 'package:flutter_test/flutter_test.dart';
import 'package:my_finance/data/db.dart';
import 'package:my_finance/mishwar/geo.dart';
import 'package:my_finance/mishwar/models.dart';
import 'package:my_finance/mishwar/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  test('reopening keeps return stops and excuses and allows a new session end', () async {
    await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
    final db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    final store = MishwarStore(db);
    const home = LatLng(21.6, 39.2);
    final oldEnd = DateTime(2026, 11, 26, 19);
    final trip = Trip(
      id: 'trip',
      no: 1,
      createdAt: DateTime(2026, 11, 26, 17),
      done: true,
      doneAt: DateTime(2026, 11, 26, 18),
      sessionEnd: oldEnd,
      returned: true,
      kmReturn: 5,
      excuseArrive: true,
      excuseArriveText: 'تغيير الموعد',
      excuseSession: true,
      excuseSessionText: 'تأخر العميل',
      specs: [TripSpec(sid: 'specialist', name: 'سارة', from: home)],
      dests: [Dest(id: 'customer')],
    );
    store.trips.add(trip);

    await store.reopen(trip);
    expect(store.returnOrigin(trip), isNull);
    expect(store.returnStops(trip), [home]);
    expect(store.returnPoints(trip), isEmpty);
    expect(Uri.parse(routeUrl(store.returnStops(trip))).queryParameters, isNot(contains('origin')));

    await store.finish(trip, weekOf: (date) => date, fin: '', accountId: '');
    expect(trip.inSession, isTrue);
    expect(trip.returned, isFalse);
    expect(trip.kmReturn, 0);
    expect(trip.excuseArriveText, 'تغيير الموعد');
    expect(trip.excuseSessionText, 'تأخر العميل');
  });
}
