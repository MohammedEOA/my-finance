import 'package:flutter_test/flutter_test.dart';
import 'package:my_finance/mishwar/english.dart';
import 'package:my_finance/mishwar/models.dart';
import 'package:my_finance/mishwar/store.dart';

Trip _trip(
  int no, {
  required DateTime start,
  int minutes = 60,
  double hours = 1,
  bool decor = false,
  String time = '9 م',
}) {
  return Trip(
    id: 't$no',
    no: no,
    createdAt: start,
    done: true,
    doneAt: start,
    sessionEnd: start.add(Duration(minutes: minutes)),
    specs: [TripSpec(sid: 'a', name: 'A')],
    dests: [Dest(id: 'd$no', time: time, hours: hours, decor: decor)],
  );
}

void main() {
  test('a session late only past the 10 minutes allowed; decorating adds 10 minutes', () {
    final at = DateTime(2026, 11, 22, 21);
    final ok = _trip(1, start: at, minutes: 70); // 10 over: allowed
    final late = _trip(2, start: at, minutes: 75); // 15 over: 5 late
    final decor = _trip(3, start: at, minutes: 80, decor: true); // 70 set: 10 over, allowed
    expect(ok.sessionLate, 0);
    expect(late.sessionLate, 5);
    expect(decor.plannedMinutes, 70);
    expect(decor.sessionLate, 0);
    final t = sessionTiming([ok, late, decor], sid: 'a');
    expect(t.count, 3);
    expect(t.late.length, 1);
    expect(t.onTimePct, 97, reason: '100, 90 (5 minutes × 2%), 100');
    expect(t.latePct, (5 * 100 / 190).round());
    expect(sessionTiming([ok], sid: 'b').count, 0);
    expect(specialistMessage(decor, decor.specs.first, const []), contains('with decoration'));
    expect(specialistMessage(ok, ok.specs.first, const []), isNot(contains('with decoration')));
  });

  test('my arrival against the customer\'s time, nearest day', () {
    final t1 = _trip(1, start: DateTime(2026, 11, 22, 21, 12)); // 9 م: 12 late
    final t2 = _trip(2, start: DateTime(2026, 11, 22, 21, 3)); // 3 late: allowed
    final t3 = _trip(3, start: DateTime(2026, 11, 23, 0, 20), time: '11:30 م'); // after midnight: 50 late
    for (final t in [t1, t2, t3]) {
      t.dueAt = MishwarStore.dueOf(t, t.doneAt!);
    }
    expect(t1.arriveLate, 12);
    expect(t3.dueAt, DateTime(2026, 11, 22, 23, 30));
    expect(t3.arriveLate, 50);
    final a = arriveTiming([t1, t2, t3]);
    expect(a.late.length, 2);
    expect(a.onTimePct, 72, reason: '96 (2 past the 10), 100, 20 (40 past)');
    expect(a.late.first.$1.no, 3, reason: 'newest first');
  });

  test('each specialist on their own: 10 more minutes for each further person or service, own end and reason', () {
    final at = DateTime(2026, 12, 2, 20);
    final t = Trip(
      id: 'm',
      no: 1,
      createdAt: at,
      done: true,
      doneAt: at,
      sessionEnd: at.add(const Duration(minutes: 95)),
      specs: [
        TripSpec(sid: 'a', name: 'A'),
        TripSpec(sid: 'b', name: 'B'),
      ],
      dests: [
        Dest(
          id: 'd',
          hours: 2,
          jobs: [
            Job(name: 'مساج', hours: 1, sids: ['a']),
            Job(name: 'حمام', hours: 1, sids: ['a']),
            Job(name: 'حناء', hours: 0.25, sids: ['b'], per: 'person', people: 3),
          ],
        ),
      ],
    );
    expect(t.plannedFor('a'), 130, reason: 'two services one after the other + 10');
    expect(t.plannedFor('b'), 65, reason: 'three people one after the other (3 × 15 minutes) + 10 for each after the first');
    // B finished at the session's end (95 minutes: 30 over, 20 late); A earlier, on time.
    t.specs.first.end = at.add(const Duration(minutes: 120));
    expect(t.lateFor(t.specs.first), 0);
    expect(t.lateFor(t.specs.last), 20);
    expect(t.overSpecs.map((x) => x.sid), ['b']);
    t.specs.last
      ..excuseSet = true
      ..excused = true;
    expect(t.lateFor(t.specs.last), 0);
    final timing = sessionTiming([t]);
    expect(timing.count, 2, reason: 'each specialist counted');
    expect(timing.excused.single.$2?.sid, 'b');
    // Saved and read back.
    final back = Trip.fromJson(t.toJson());
    expect(back.specs.first.end, t.specs.first.end);
    expect(back.excusedFor(back.specs.last), isTrue);

    // One person, one service of two hours: as before.
    final one = Trip(
      id: 'o',
      no: 2,
      createdAt: at,
      specs: [TripSpec(sid: 'a', name: 'A')],
      dests: [Dest(id: 'd', hours: 2)],
    );
    expect(one.plannedFor('a'), 120);
  });

  test('services for the same person are one after the other; different people at once', () {
    final at = DateTime(2026, 12, 7, 20);
    final t = Trip(
      id: 'p',
      no: 3,
      createdAt: at,
      specs: [
        TripSpec(sid: 'a', name: 'A'),
        TripSpec(sid: 'b', name: 'B'),
        TripSpec(sid: 'c', name: 'C'),
      ],
      dests: [
        Dest(
          id: 'd',
          jobs: [
            Job(name: 'مساج', hours: 1, sids: ['a']),
            Job(name: 'حمام', hours: 1, sids: ['b']),
            Job(name: 'حناء', hours: 1, sids: ['c']),
          ],
        ),
      ],
    );
    expect(t.plannedMinutes, 60, reason: 'not said: each for a person of its own');
    final jobs = t.dests.single.jobs;
    jobs[0].who = 1;
    jobs[1].who = 1;
    jobs[2].who = 2;
    expect((t.plannedFor('a'), t.plannedFor('b'), t.plannedFor('c')), (120, 120, 60));
    expect(t.plannedMinutes, 120);
    expect(sessionHours(jobs), 2);
    expect(Trip.fromJson(t.toJson()).dests.single.jobs.map((j) => j.who), [1, 1, 2]);
  });

  test('a session counted per person lasts its length for each person', () {
    expect(sessionHours([Job(name: 'حمام', serviceIds: ['h'], hours: 1, people: 2)]), 2);
    expect(sessionHours([Job(name: 'حمام', serviceIds: ['h'], hours: 1, people: 3, sids: ['a', 'b'])]), 2);
    expect(sessionHours([Job(name: 'حمام', serviceIds: ['h'], hours: 1.5, people: 2, sids: ['a', 'b'])]), 1.5);
  });
}
