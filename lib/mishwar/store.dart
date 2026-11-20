import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../data/db.dart';
import '../util/format.dart';
import 'device.dart' show clockText;
import 'geo.dart';
import 'messages.dart';
import 'models.dart';
import 'parser.dart';

/// The trips (المشاوير) part of the freelance section: specialists, districts,
/// services, trips and message templates. Kept on this phone only (never
/// synced, so the family never sees it); it goes into the backup file.
class MishwarStore extends ChangeNotifier {
  final AppDatabase db;
  MishwarStore(this.db) {
    current = this;
  }

  /// The one the app runs with (reloaded after a backup is restored).
  static MishwarStore? current;

  static const _key = 'mishwar';

  List<Specialist> specialists = [];
  List<District> districts = [];
  List<Service> services = [];
  List<Trip> trips = [];
  String customerTemplate = defaultCustomerTemplate;
  String arrivedTemplate = defaultArrivedTemplate;
  int _seq = 0;

  /// The driver's prices besides the districts' (set in the trips settings).
  TripRates rates = const TripRates();

  /// Delivery price of each district category ([districtTiers]).
  List<int> tierPrices = [0, 0, 0, 0];

  /// His own Google Maps key (Routes API): drive times with traffic. Empty = the free service.
  String mapsKey = '';

  /// The finished trip whose group message is shown on the trips page.
  String? lastDoneId;

  Future<void> load() async {
    final raw = await db.getMeta(_key);
    if (raw != null) {
      try {
        _read(Map<String, dynamic>.from(jsonDecode(raw) as Map));
      } catch (_) {}
    }
    notifyListeners();
  }

  void _read(Map<String, dynamic> j) {
    List<Map<String, dynamic>> list(String k) => [
      for (final e in (j[k] as List? ?? const [])) Map<String, dynamic>.from(e as Map),
    ];
    specialists = [for (final e in list('specialists')) Specialist.fromJson(e)];
    districts = [for (final e in list('districts')) District.fromJson(e)];
    services = [for (final e in list('services')) Service.fromJson(e)];
    trips = [for (final e in list('trips')) Trip.fromJson(e)];
    customerTemplate = (j['tpl_customer'] as String?) ?? defaultCustomerTemplate;
    arrivedTemplate = (j['tpl_arrived'] as String?) ?? defaultArrivedTemplate;
    _seq = (j['seq'] as num?)?.toInt() ?? trips.fold<int>(0, (a, t) => t.no > a ? t.no : a);
    lastDoneId = j['last_done'] as String?;
    rates = TripRates.fromJson(j['rates']);
    final tp = [for (final x in (j['tier_prices'] as List? ?? const [])) (x as num?)?.toInt() ?? 0];
    tierPrices = [for (var i = 0; i < districtTiers.length; i++) i < tp.length ? tp[i] : 0];
    mapsKey = (j['maps_key'] ?? '') as String;
  }

  Map<String, dynamic> toJson() => {
    'specialists': specialists.map((e) => e.toJson()).toList(),
    'districts': districts.map((e) => e.toJson()).toList(),
    'services': services.map((e) => e.toJson()).toList(),
    'trips': trips.map((e) => e.toJson()).toList(),
    'tpl_customer': customerTemplate,
    'tpl_arrived': arrivedTemplate,
    'seq': _seq,
    'last_done': lastDoneId,
    'rates': rates.toJson(),
    'tier_prices': tierPrices,
    'maps_key': mapsKey,
  };

  /// Restores what a backup file holds (it replaces what is here).
  Future<void> restore(Map<String, dynamic> j) async {
    _read(j);
    await save(now: true);
    notifyListeners();
  }

  bool get isEmpty => specialists.isEmpty && districts.isEmpty && services.isEmpty && trips.isEmpty;

  Timer? _timer;

  /// Writes everything; typing in a field writes once it pauses.
  Future<void> save({bool now = false}) {
    notifyListeners();
    _timer?.cancel();
    if (now) return _write();
    _timer = Timer(const Duration(milliseconds: 400), _write);
    return Future.value();
  }

  Future<void> _write() async {
    _timer?.cancel();
    _timer = null;
    await db.setMeta(_key, jsonEncode(toJson()));
  }

  /// Writes what is waiting (before leaving a page).
  Future<void> flush() => _timer == null ? Future.value() : _write();

  // ---------- lookups ----------
  Trip? get active => trips.where((t) => !t.done).firstOrNull;
  Specialist? specialist(String id) => specialists.where((s) => s.id == id).firstOrNull;
  District? district(String id) => districts.where((d) => d.id == id).firstOrNull;
  String districtName(Dest d) => district(d.districtId)?.name ?? d.districtGuess;

  /// A district's delivery price (its category's, or its own).
  int districtPrice(District d) => d.priceWith(tierPrices);

  /// A new price for a category: open trips' customers in it follow.
  void setTierPrice(int tier, int price) {
    tierPrices[tier] = price;
    for (final d in active?.dests ?? const <Dest>[]) {
      if (district(d.districtId)?.tier == tier) d.fee = price;
    }
    save();
  }

  /// Every nationality written for a specialist.
  List<String> get nationalities => {
    for (final x in specialists)
      if (x.nationality.trim().isNotEmpty) x.nationality.trim(),
  }.toList();
  Trip? trip(String id) => trips.where((t) => t.id == id).firstOrNull;

  /// The trip a freelance receipt was recorded from.
  Trip? tripOfReceipt(String key) => key.isEmpty ? null : trips.where((t) => t.fin == key).firstOrNull;

  List<Trip> get finished =>
      trips.where((t) => t.done).toList()..sort((a, b) => (b.doneAt ?? b.createdAt).compareTo(a.doneAt ?? a.createdAt));

  // ---------- lists ----------
  Specialist addSpecialist() {
    final s = Specialist(id: newId());
    specialists.insert(0, s);
    save(now: true);
    return s;
  }

  District addDistrict() {
    final d = District(id: newId());
    districts.insert(0, d);
    save(now: true);
    return d;
  }

  Service addService() {
    final s = Service(id: newId());
    services.insert(0, s);
    save(now: true);
    return s;
  }

  Future<void> removeSpecialist(Specialist s) {
    specialists.remove(s);
    return save(now: true);
  }

  Future<void> removeDistrict(District d) {
    districts.remove(d);
    return save(now: true);
  }

  Future<void> removeService(Service s) {
    services.remove(s);
    return save(now: true);
  }

  void setTemplates({String? customer, String? arrived}) {
    if (customer != null) customerTemplate = customer;
    if (arrived != null) arrivedTemplate = arrived;
    save();
  }

  // ---------- trips ----------
  ParsedOrder parse(String text, String loc) =>
      parseOrder(text, loc, specialists: specialists, services: services, districts: districts);

  /// Specialists to offer for [p]: the asked nationality and gender first.
  List<Specialist> suggested(ParsedOrder p) {
    int score(Specialist x) =>
        (p.nationality.isNotEmpty && sameNationality(x.nationality, p.nationality) ? 0 : 2) +
        (p.male != null && x.male != p.male ? 1 : 0);
    return List.of(specialists)..sort((a, b) => score(a).compareTo(score(b)));
  }

  /// Reads an order into the open trip (or a new one). Returns what was read and the new customer.
  Future<(ParsedOrder, Dest)> addOrder(String text, String loc) => addParsed(parse(text, loc));

  /// Adds an order read (and maybe corrected) into the open trip (or a new one).
  Future<(ParsedOrder, Dest)> addParsed(ParsedOrder p) async {
    var t = active;
    if (t == null) {
      _seq++;
      t = Trip(id: newId(), no: _seq, createdAt: DateTime.now(), rates: rates);
      trips.add(t);
    }
    final d = Dest(
      id: newId(),
      phone: p.phone,
      services: p.services,
      time: p.time,
      amount: p.amount,
      prepaid: p.prepaid,
      old: p.old,
      districtId: p.districtId,
      districtGuess: p.districtGuess,
      fee: switch (district(p.districtId)) {
        final x? => districtPrice(x),
        null => 0,
      },
      address: p.address,
      notes: p.notes,
      locRaw: p.locRaw,
      loc: p.loc,
      serviceIds: p.serviceIds,
      hours: p.hours,
      byRoute: p.byRoute,
    );
    t.dests.add(d);
    for (final id in p.specIds) {
      addSpecToTrip(t, id, save: false);
    }
    orderSpecs(t);
    lastDoneId = null;
    await save(now: true);
    return (p, d);
  }

  void addSpecToTrip(Trip t, String sid, {bool save = true}) {
    if (t.specs.any((s) => s.sid == sid)) return;
    final s = specialist(sid);
    if (s == null) return;
    // Their preset: paid now or later, and the price of the trip's services they give.
    t.specs.add(TripSpec(sid: sid, name: s.name, male: s.male, amount: specAmount(t, s), paidNow: !s.later));
    if (save) this.save(now: true);
  }

  /// A specialist's amount on [t]: their price per hour for its services,
  /// with each half hour after the first hour (1.5 hours = 1.5 times).
  int specAmount(Trip t, Specialist s) {
    final svc = [for (final d in t.dests) ...d.serviceIds];
    final units = t.dests.fold<double>(1, (a, d) => specUnits(d.hours) > a ? specUnits(d.hours) : a);
    return (s.amountFor(svc) * units).round();
  }

  /// The arrival time of [d]: now plus [minutes] of driving, rounded up to 5 minutes.
  void setEta(Dest d, DateTime at) {
    final r = DateTime(at.year, at.month, at.day, at.hour, at.minute);
    final up = r.minute % 5 == 0 ? r : r.add(Duration(minutes: 5 - r.minute % 5));
    d.eta = up;
    d.time = clockText(up);
    save(now: true);
  }

  /// The points of the drive to [d]: the specialists in order, then the customer.
  List<LatLng> drivePoints(Trip t, Dest d, LatLng? from) => [
    ?from,
    for (final x in t.specs) ?specialist(x.sid)?.loc,
    ?d.loc,
  ];

  /// A new length for [d]: the specialists' amounts follow.
  void setHours(Trip t, Dest d, double hours) {
    d.hours = hours;
    for (final x in t.specs) {
      final sp = specialist(x.sid);
      if (sp != null) x.amount = specAmount(t, sp);
    }
    save(now: true);
  }

  void setMapsKey(String k) {
    mapsKey = k.trim();
    save();
  }

  void setRates(TripRates r) {
    rates = r;
    // The open trip takes the new prices too.
    active?.rates = r;
    save();
  }

  /// Sessions of the finished trips in the freelance week of [t], before it.
  int weekBefore(Trip t, DateTime Function(DateTime) weekOf) {
    final w = weekOf(t.doneAt ?? DateTime.now());
    return trips
        .where((x) => x.done && x.id != t.id && weekOf(x.doneAt ?? x.createdAt) == w)
        .fold(0, (a, x) => a + x.remaining);
  }

  /// Copies [from]'s prices and way of payment to [to].
  void copyPrices(Specialist from, Iterable<Specialist> to) {
    for (final x in to) {
      x.prices = {...from.prices};
      x.later = from.later;
      x.fee = from.fee;
    }
    save(now: true);
  }

  /// Sets a customer's location and, if no district is set, finds it.
  void setDestLoc(Dest d, LatLng? loc) {
    d.loc = loc;
    if (loc != null && d.districtId.isEmpty) {
      final x = districtAt(loc, districts);
      if (x != null) {
        d.districtId = x.id;
        d.fee = districtPrice(x);
      }
    }
    save();
  }

  /// Specialists in the order that makes the shortest drive.
  void orderSpecs(Trip t, {LatLng? from}) {
    final withLoc = t.specs.where((s) => specialist(s.sid)?.loc != null).toList();
    final without = t.specs.where((s) => !withLoc.contains(s)).toList();
    final target = t.dests.where((d) => d.loc != null).firstOrNull?.loc;
    t.specs = [...bestOrder(withLoc, (s) => specialist(s.sid)!.loc!, origin: from, target: target), ...without];
  }

  (String url, List<String> missing) route(Trip t, {LatLng? from}) {
    final pts = <LatLng>[], miss = <String>[];
    for (final s in t.specs) {
      final l = specialist(s.sid)?.loc;
      l == null ? miss.add(s.name) : pts.add(l);
    }
    for (var i = 0; i < t.dests.length; i++) {
      final l = t.dests[i].loc;
      l == null ? miss.add(t.dests.length > 1 ? 'العميل ${i + 1}' : 'العميل') : pts.add(l);
    }
    return (routeUrl(pts, origin: from), miss);
  }

  String customerMsg(Dest d) => customerMessage(customerTemplate, d, districtName(d));

  /// Marks the trip as arrived; [weekOf] gives the freelance week of a moment
  /// (the group message adds up this week's sessions).
  Future<void> finish(
    Trip t, {
    required DateTime Function(DateTime) weekOf,
    required String fin,
    required String accountId,
  }) async {
    t.done = true;
    t.doneAt = DateTime.now();
    t.fin = fin;
    t.accountId = accountId;
    t.groupMsg = groupMessage(t, previous: weekBefore(t, weekOf));
    lastDoneId = t.id;
    await save(now: true);
  }

  /// Back to an open trip (its money records are removed first by the caller).
  Future<void> reopen(Trip t) async {
    t.done = false;
    t.fin = '';
    t.groupMsg = '';
    if (lastDoneId == t.id) lastDoneId = null;
    await save(now: true);
  }

  Future<void> deleteTrip(Trip t) async {
    trips.remove(t);
    if (lastDoneId == t.id) lastDoneId = null;
    await save(now: true);
  }

  Future<void> hideGroupMessage() {
    lastDoneId = null;
    return save(now: true);
  }
}
