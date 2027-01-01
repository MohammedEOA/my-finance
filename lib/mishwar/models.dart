import 'dart:convert';

import 'geo.dart';

/// Someone picked up for a trip; their pickup place is saved once.
class Specialist {
  String id;
  String name;
  String aliases;
  bool male;
  int fee; // halalas
  String locRaw;
  LatLng? loc;

  /// Usually paid later (on the account) instead of on the spot.
  bool later;

  /// Nationality (some orders ask for one).
  String nationality;

  /// Their WhatsApp number, for the message with the service and pickup time.
  String phone;

  /// The number to call them on (empty: the WhatsApp one).
  String callPhone;

  /// What to dial: their calling number, else their WhatsApp one.
  String get dialNumber => callPhone.trim().isNotEmpty ? callPhone.trim() : phone.trim();

  /// The services they give (the keys), with their own amount for each: used
  /// only for those in [own], or where their category has no price.
  Map<String, int> prices;

  /// Services whose amount is theirs alone instead of their category's.
  Set<String> own;

  /// On salary, yet part of some services is paid in cash on the spot: that
  /// part for each such service (counted like its price); the rest stays on the account.
  Map<String, int> cashParts;

  /// Their price category: on salary or free, man or woman.
  String get category => specCategory(later: later, male: male);

  /// Other places they were picked up from lately (newest first, at most 3).
  List<OtherPlace> otherLocs;

  /// Working with me now; off: never suggested until put back by hand.
  bool available;

  /// A note of mine about them.
  String note;

  Specialist({
    required this.id,
    this.name = '',
    this.aliases = '',
    this.male = false,
    this.fee = 0,
    this.locRaw = '',
    this.loc,
    this.later = false,
    this.nationality = '',
    this.phone = '',
    this.callPhone = '',
    Map<String, int>? prices,
    Set<String>? own,
    Map<String, int>? cashParts,
    List<OtherPlace>? otherLocs,
    this.available = true,
    this.note = '',
  }) : prices = prices ?? {},
       own = own ?? {},
       cashParts = cashParts ?? {},
       otherLocs = otherLocs ?? [];

  /// What they get for service [id] (null: they don't give it): their own
  /// amount when it's an exception, else their category's [byCategory].
  int? priceOf(String id, Map<String, int> byCategory) {
    final p = prices[id];
    if (p == null) return null;
    return own.contains(id) ? p : byCategory[id] ?? p;
  }

  /// Keeps [p] first among their other places (at most 3).
  void rememberPlace(OtherPlace p) {
    otherLocs.removeWhere((x) => distanceKm(x.loc, p.loc) < 0.1);
    if (loc != null && distanceKm(loc!, p.loc) < 0.1) return;
    otherLocs.insert(0, p);
    if (otherLocs.length > 3) otherLocs.removeRange(3, otherLocs.length);
  }

  /// «امرأة · فلبينية»: shown next to the name in lists.
  String get about => [male ? 'رجل' : 'امرأة', if (nationality.trim().isNotEmpty) nationality.trim()].join(' · ');

  /// Their amount for an order with [serviceIds]: the prices of the services
  /// they give, else their usual amount.
  int amountFor(List<String> serviceIds, [Map<String, int> byCategory = const {}]) {
    final known = [for (final id in serviceIds) ?priceOf(id, byCategory)];
    return known.isEmpty ? fee : known.fold(0, (a, b) => a + b);
  }

  List<String> get names =>
      [name, ...aliases.split(RegExp('[,،]'))].map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'aliases': aliases,
    'male': male,
    'fee': fee,
    'locRaw': locRaw,
    'loc': loc?.toJson(),
    'later': later,
    'nationality': nationality,
    'phone': phone,
    'callPhone': callPhone,
    'prices': prices,
    if (own.isNotEmpty) 'own': own.toList(),
    if (cashParts.isNotEmpty) 'cashParts': cashParts,
    'otherLocs': [for (final x in otherLocs) x.toJson()],
    'available': available,
    'note': note,
  };

  factory Specialist.fromJson(Map<String, dynamic> j) => Specialist(
    id: j['id'] as String,
    name: (j['name'] ?? '') as String,
    aliases: (j['aliases'] ?? '') as String,
    male: j['male'] == true,
    fee: (j['fee'] as num?)?.toInt() ?? 0,
    locRaw: (j['locRaw'] ?? '') as String,
    loc: LatLng.fromJson(j['loc']),
    later: j['later'] == true,
    nationality: (j['nationality'] ?? '') as String,
    phone: (j['phone'] ?? '') as String,
    callPhone: (j['callPhone'] ?? '') as String,
    prices: {
      for (final e in ((j['prices'] as Map?) ?? const {}).entries)
        if (e.value is num) '${e.key}': (e.value as num).toInt(),
    },
    own: {for (final x in (j['own'] as List?) ?? const []) '$x'},
    cashParts: {
      for (final e in ((j['cashParts'] as Map?) ?? const {}).entries)
        if (e.value is num && (e.value as num) > 0) '${e.key}': (e.value as num).toInt(),
    },
    otherLocs: [for (final x in (j['otherLocs'] as List?) ?? const []) ?OtherPlace.fromJson(x)],
    available: j['available'] != false,
    note: (j['note'] ?? '') as String,
  );
}

/// The four price categories of specialists, in the order shown.
const specCategories = {'rm': 'مختص على الراتب', 'rf': 'مختصة على الراتب', 'fm': 'مختص حر', 'ff': 'مختصة حرة'};

String specCategory({required bool later, required bool male}) => '${later ? 'r' : 'f'}${male ? 'm' : 'f'}';

/// A place a specialist is at for a while instead of their usual one.
class OtherPlace {
  final String raw;
  final LatLng loc;
  const OtherPlace(this.raw, this.loc);

  Map<String, dynamic> toJson() => {'raw': raw, 'loc': loc.toJson()};

  static OtherPlace? fromJson(Object? j) {
    if (j is! Map) return null;
    final l = LatLng.fromJson(j['loc']);
    return l == null ? null : OtherPlace('${j['raw'] ?? ''}', l);
  }
}

/// How far a district is; its delivery price is set once for each.
const districtTiers = ['قريبة', 'متوسطة', 'بعيدة'];

/// A district priced by hand.
const specialTier = 3;

/// The name of a district's category ('' when not sorted).
String tierName(int tier) =>
    tier >= 0 && tier < districtTiers.length ? districtTiers[tier] : (tier == specialTier ? 'سعر خاص' : '');

/// A district with its distance category (or its own price) and its boundary (one point per line).
class District {
  String id;
  String name;
  String aliases;

  /// Its name in English as he spells it ('' = from the ready-made list).
  String en;

  /// Its own price, used when it has no category.
  int price; // halalas
  String polyText;

  /// Index in [districtTiers], [specialTier] for its own price («سعر خاص»),
  /// or -1 when not sorted yet.
  int tier;

  bool get hasTier => tier >= 0 && tier < districtTiers.length;
  bool get special => tier == specialTier;
  bool get sorted => hasTier || special;

  District({
    required this.id,
    this.name = '',
    this.aliases = '',
    this.en = '',
    this.price = 0,
    this.polyText = '',
    this.tier = -1,
  });

  /// Its delivery price with the category prices [tierPrices].
  int priceWith(List<int> tierPrices) => hasTier && tier < tierPrices.length ? tierPrices[tier] : price;

  List<String> get names =>
      [name, ...aliases.split(RegExp('[,،]'))].map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  List<LatLng> get polygon => polyText.split(RegExp(r'\n+')).map(parseLoc).whereType<LatLng>().toList();

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'aliases': aliases,
    if (en.isNotEmpty) 'en': en,
    'price': price,
    'polyText': polyText,
    'tier': tier,
  };

  factory District.fromJson(Map<String, dynamic> j) => District(
    id: j['id'] as String,
    name: (j['name'] ?? '') as String,
    aliases: (j['aliases'] ?? '') as String,
    en: (j['en'] ?? '') as String,
    price: (j['price'] as num?)?.toInt() ?? 0,
    polyText: (j['polyText'] ?? '') as String,
    tier: (j['tier'] as num?)?.toInt() ?? -1,
  );
}

class Service {
  String id;
  String name;
  String aliases;

  /// Its English name for the specialists' messages (empty = translated automatically).
  String en;

  /// Its section in the services list («مساج», «أظافر» …; empty = بدون قسم).
  String category;

  /// Counted per person (a bath, nails), not per hour (a massage).
  bool perPerson;

  Service({
    required this.id,
    this.name = '',
    this.aliases = '',
    this.en = '',
    this.category = '',
    this.perPerson = false,
  });

  List<String> get names =>
      [name, ...aliases.split(RegExp('[,،]'))].map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'aliases': aliases,
    'en': en,
    'category': category,
    'perPerson': perPerson,
  };

  factory Service.fromJson(Map<String, dynamic> j) => Service(
    id: j['id'] as String,
    name: (j['name'] ?? '') as String,
    aliases: (j['aliases'] ?? '') as String,
    en: (j['en'] ?? '') as String,
    category: (j['category'] ?? '') as String,
    perPerson: j['perPerson'] == true,
  );
}

/// Whether [ids] are all services counted per person (none: per hour).
bool perPersonOf(List<String> ids, List<Service> services) {
  if (ids.isEmpty) return false;
  for (final id in ids) {
    final x = services.where((s) => s.id == id).firstOrNull;
    if (x == null || !x.perPerson) return false;
  }
  return true;
}

/// «1.5 ساعة», «ساعتان» … as a plain number: «1 ساعة», «2 ساعة».
String hoursAr(double h) {
  final x = h <= 0 ? 1.0 : h;
  return '${x == x.roundToDouble() ? x.toInt() : x} ساعة';
}

/// A session's length for the customer: nothing for the usual hour, else
/// «ساعة ونصف», «ساعتان», «45 دقيقة», «3 ساعات ونصف».
String lengthAr(double h) {
  if (h <= 0 || h == 1) return '';
  if (h < 1) return '${(h * 60).round()} دقيقة';
  final whole = h.floor(), half = h - whole == 0.5;
  if (h != whole && !half) return '${(h * 60).round()} دقيقة';
  final w = whole == 1 ? 'ساعة' : (whole == 2 ? 'ساعتان' : '$whole ساعات');
  return half ? '$w ونصف' : w;
}

/// «لشخصين», «لـ3 أشخاص» (nothing for one).
String peopleAr(int n) => n <= 1 ? '' : (n == 2 ? 'لشخصين' : 'لـ$n أشخاص');

/// A service as the customer reads it: its name, for how many, and its
/// length when not the usual hour («مساج لشخصين (ساعة ونصف)»).
String serviceWithHours(String name, double hours, bool perPerson, {int people = 1}) {
  final n = name.trim();
  if (n.isEmpty) return n;
  final len = perPerson ? '' : lengthAr(hours);
  return [n, if (people > 1) peopleAr(people), if (len.isNotEmpty) people > 1 ? '($len لكل شخص)' : '($len)'].join(' ');
}

/// The services of [d] for the customer's message: the same service with the
/// same length said once, with for how many.
String destServicesAr(Dest d, List<Service> services) {
  if (d.jobs.isEmpty) return serviceWithHours(d.services, d.hours, perPersonOf(d.serviceIds, services));
  final groups = <String, (Job, int)>{};
  for (final j in d.jobs.where((j) => j.name.trim().isNotEmpty)) {
    final pp = jobPerPerson(j, services);
    // Per person: the people add up; by the hour: one line is one person.
    final key = pp ? '${j.name.trim()}|p' : '${j.name.trim()}|${j.hours <= 0 ? 1.0 : j.hours}';
    final n = pp ? (j.people < 1 ? 1 : j.people) : 1;
    final g = groups[key];
    groups[key] = g == null ? (j, n) : (g.$1, g.$2 + n);
  }
  return groups.values
      .map((g) => serviceWithHours(g.$1.name, g.$1.hours, jobPerPerson(g.$1, services), people: g.$2))
      .join(' + ');
}

/// A specialist on one trip, with what they get for it.
class TripSpec {
  String sid;
  String name;
  bool male;
  int amount; // halalas
  /// Paid on the spot (a second party, «الجهة الثانية»); otherwise it stays
  /// in what is owed to the freelance party («العمل الحر») and they pay it.
  bool paidNow;

  /// On the account, yet this part is paid in cash on the spot (rare: some
  /// services of some specialists); the rest stays on the account.
  int cash;

  /// What is paid on the spot, and what stays on the account.
  int get nowPart => paidNow ? amount : cash.clamp(0, amount);
  int get laterPart => amount - nowPart;

  /// Of what is paid on the spot, the part sent by transfer from
  /// [Trip.sentAccountId] (the rest from the trip's pay account).
  int sent;
  int get sentPart => sent.clamp(0, nowPart);

  /// When I pick them up (worked out back from the session time, or set by hand).
  DateTime? pickup;

  /// Picked up this time from somewhere else than their usual place (null: the usual).
  LatLng? from;

  /// Taken back to their usual place instead of [from].
  bool backUsual;

  /// Already with me: not picked up on the way.
  bool withMe;

  /// When this specialist finished (null: when the session ended, [Trip.sessionEnd]).
  DateTime? end;

  /// A reason was chosen for this specialist's long session (else the trip's
  /// [Trip.excuseSession] stands): [excused] with [excuseText] ('' = «ليس بسببه»).
  bool excuseSet;
  bool excused;
  String excuseText;

  TripSpec({
    required this.sid,
    required this.name,
    this.male = false,
    this.amount = 0,
    this.paidNow = true,
    this.cash = 0,
    this.sent = 0,
    this.pickup,
    this.from,
    this.backUsual = false,
    this.withMe = false,
    this.end,
    this.excuseSet = false,
    this.excused = false,
    this.excuseText = '',
  });

  Map<String, dynamic> toJson() => {
    'sid': sid,
    'name': name,
    'male': male,
    'amount': amount,
    'paidNow': paidNow,
    if (cash > 0) 'cash': cash,
    if (sent > 0) 'sent': sent,
    'pickup': pickup?.toIso8601String(),
    'from': from?.toJson(),
    'backUsual': backUsual,
    'withMe': withMe,
    if (end != null) 'end': end!.toIso8601String(),
    if (excuseSet) 'excuseSet': true,
    if (excused) 'excused': true,
    if (excuseText.isNotEmpty) 'excuseText': excuseText,
  };

  factory TripSpec.fromJson(Map<String, dynamic> j) => TripSpec(
    sid: j['sid'] as String,
    name: (j['name'] ?? '') as String,
    male: j['male'] == true,
    amount: (j['amount'] as num?)?.toInt() ?? 0,
    paidNow: j['paidNow'] != false,
    sent: (j['sent'] as num?)?.toInt() ?? 0,
    cash: (j['cash'] as num?)?.toInt() ?? 0,
    pickup: DateTime.tryParse('${j['pickup']}'),
    from: LatLng.fromJson(j['from']),
    backUsual: j['backUsual'] == true,
    withMe: j['withMe'] == true,
    end: DateTime.tryParse('${j['end']}'),
    excuseSet: j['excuseSet'] == true,
    excused: j['excused'] == true,
    excuseText: '${j['excuseText'] ?? ''}',
  );
}

/// One service of an order: who gives it and for how long.
class Job {
  String name;

  /// Its English for the specialist's message ('' = from the registered service or translated).
  String en;
  List<String> serviceIds;

  /// Hours (0 = not said: one hour).
  double hours;

  /// The specialists who give it.
  List<String> sids;

  /// How it is counted this time: 'hour', 'person', or '' (as its service is set).
  String per;

  /// How many people it is for, when counted per person.
  int people;

  /// Which person of the order it is for (1, 2…; 0 = a person of its own).
  /// One person's services are given one after the other.
  int who;

  Job({
    this.name = '',
    this.en = '',
    List<String>? serviceIds,
    this.hours = 0,
    List<String>? sids,
    this.per = '',
    this.people = 1,
    this.who = 0,
  }) : serviceIds = serviceIds ?? [],
       sids = sids ?? [];

  Job copy() => Job.fromJson(toJson());

  Map<String, dynamic> toJson() => {
    'name': name,
    'en': en,
    'serviceIds': serviceIds,
    'hours': hours,
    'sids': sids,
    if (per.isNotEmpty) 'per': per,
    if (people != 1) 'people': people,
    if (who > 0) 'who': who,
  };

  factory Job.fromJson(Map<String, dynamic> j) => Job(
    name: (j['name'] ?? '') as String,
    en: (j['en'] ?? '') as String,
    serviceIds: [for (final x in (j['serviceIds'] as List? ?? const [])) '$x'],
    hours: (j['hours'] as num?)?.toDouble() ?? 0,
    sids: [for (final x in (j['sids'] as List? ?? const [])) '$x'],
    per: (j['per'] ?? '') as String,
    people: (j['people'] as num?)?.toInt() ?? 1,
    who: (j['who'] as num?)?.toInt() ?? 0,
  );
}

/// Whether an order's services are kept one by one: several, or one counted
/// another way or for more people than one (otherwise the simple fields).
bool keepJobs(List<Job> jobs) => jobs.length > 1 || jobs.any((j) => j.per.isNotEmpty || j.people != 1);

/// Whether [j] is counted per person: as set for this order, else as its services are.
bool jobPerPerson(Job j, List<Service> services) =>
    j.per == 'person' || (j.per != 'hour' && perPersonOf(j.serviceIds, services));

List<Job> jobsFromJson(Object? j) => [
  for (final x in (j as List? ?? const []))
    if (x is Map) Job.fromJson(Map<String, dynamic>.from(x)),
];

/// How long [j] takes: its length once for each person, the people shared out
/// between its specialists (two people, one specialist: twice its length).
double jobLength(Job j) {
  final h = j.hours <= 0 ? 1.0 : j.hours;
  final people = j.people < 1 ? 1 : j.people;
  final specs = j.sids.isEmpty ? 1 : j.sids.length;
  return h * ((people + specs - 1) ~/ specs);
}

/// How long the customer's session lasts with these services: each specialist
/// gives theirs one after another, side by side with the others.
double sessionHours(List<Job> jobs) {
  final by = <String, double>{};
  var alone = 0.0;
  for (final j in jobs) {
    final h = jobLength(j);
    if (j.sids.isEmpty) {
      if (h > alone) alone = h;
      continue;
    }
    for (final s in j.sids) {
      by[s] = (by[s] ?? 0) + h;
    }
  }
  return [alone, ...by.values, ...personHours(jobs).values].fold(0.0, (a, b) => b > a ? b : a);
}

/// Hours of each person of the order ([Job.who]): their services one after the other.
Map<int, double> personHours(List<Job> jobs) {
  final out = <int, double>{};
  for (final j in jobs.where((j) => j.who > 0)) {
    out[j.who] = (out[j.who] ?? 0) + jobLength(j);
  }
  return out;
}

/// One customer on a trip.
class Dest {
  String id;
  String phone;
  String services;
  String time;
  int amount; // halalas
  bool prepaid;
  bool old;
  String districtId;
  String districtGuess;
  int fee; // delivery, halalas
  String address;
  String notes;
  String locRaw;
  LatLng? loc;

  /// Registered services read from the message (they set the specialists' amounts).
  List<String> serviceIds;

  /// Length of the session in hours (0 = not said: one hour).
  double hours;

  /// The message says the time depends on the drive: it is worked out from the route.
  bool byRoute;

  /// The arrival time worked out from the drive (its text goes in [time]).
  DateTime? eta;

  /// The service in English for the specialists (empty = translated automatically).
  String servicesEn;

  /// Its services one by one, each with its specialists and hours (empty = the one in [services]).
  List<Job> jobs;

  /// The session needs decorating and setting up: [decorMinutes] more.
  bool decor;

  /// Rarely, a prepaid customer pays part in cash on arrival: that part
  /// (the rest of [amount] was transferred beforehand).
  int cash;

  Dest({
    required this.id,
    this.phone = '',
    this.services = '',
    this.time = '',
    this.amount = 0,
    this.prepaid = false,
    this.cash = 0,
    this.old = false,
    this.districtId = '',
    this.districtGuess = '',
    this.fee = 0,
    this.address = '',
    this.notes = '',
    this.locRaw = '',
    this.loc,
    List<String>? serviceIds,
    this.hours = 0,
    this.byRoute = false,
    this.eta,
    this.servicesEn = '',
    List<Job>? jobs,
    this.decor = false,
  }) : serviceIds = serviceIds ?? [],
       jobs = jobs ?? [];

  /// After a change to [jobs]: the summary fields follow.
  void syncJobs() {
    if (jobs.isEmpty) return;
    services = jobs.map((j) => j.name.trim()).where((n) => n.isNotEmpty).join(' + ');
    serviceIds = {for (final j in jobs) ...j.serviceIds}.toList();
    hours = sessionHours(jobs);
  }

  /// Hours counted for prices: up to one hour is one; more is rounded up (1.5 and 2 are two).
  int get blocks => hourBlocks(hours);

  int get collected => prepaid ? cash.clamp(0, amount) : amount;

  /// Paid beforehand («تحويل»).
  int get transferred => prepaid ? amount - collected : 0;

  Map<String, dynamic> toJson() => {
    'id': id,
    'phone': phone,
    'services': services,
    'time': time,
    'amount': amount,
    'prepaid': prepaid,
    if (cash > 0) 'cash': cash,
    'old': old,
    'districtId': districtId,
    'districtGuess': districtGuess,
    'fee': fee,
    'address': address,
    'notes': notes,
    'locRaw': locRaw,
    'loc': loc?.toJson(),
    'serviceIds': serviceIds,
    'hours': hours,
    'byRoute': byRoute,
    'eta': eta?.toIso8601String(),
    'servicesEn': servicesEn,
    'jobs': [for (final x in jobs) x.toJson()],
    'decor': decor,
  };

  factory Dest.fromJson(Map<String, dynamic> j) => Dest(
    id: j['id'] as String,
    phone: (j['phone'] ?? '') as String,
    services: (j['services'] ?? '') as String,
    time: (j['time'] ?? '') as String,
    amount: (j['amount'] as num?)?.toInt() ?? 0,
    prepaid: j['prepaid'] == true,
    cash: (j['cash'] as num?)?.toInt() ?? 0,
    old: j['old'] == true,
    districtId: (j['districtId'] ?? '') as String,
    districtGuess: (j['districtGuess'] ?? '') as String,
    fee: (j['fee'] as num?)?.toInt() ?? 0,
    address: (j['address'] ?? '') as String,
    notes: (j['notes'] ?? '') as String,
    locRaw: (j['locRaw'] ?? '') as String,
    loc: LatLng.fromJson(j['loc']),
    serviceIds: [for (final x in (j['serviceIds'] as List? ?? const [])) '$x'],
    hours: (j['hours'] as num?)?.toDouble() ?? 0,
    byRoute: j['byRoute'] == true,
    eta: DateTime.tryParse('${j['eta']}'),
    servicesEn: (j['servicesEn'] ?? '') as String,
    jobs: jobsFromJson(j['jobs']),
    decor: j['decor'] == true,
  );
}

/// Minutes a session with decorating and setting up takes more.
const decorMinutes = 10;

/// Minutes over the set length a specialist may take before it counts as late.
const sessionGrace = 10;

/// Minutes more for a specialist for each further person or different service.
const extraPerUnit = 10;

/// Minutes after the customer's time my arrival may be before it counts as late.
const arriveGrace = 10;

/// Points off a trip's 100 for each minute late past what is allowed.
const latePenalty = 2;

/// A trip's score out of 100: [over] minutes past what is allowed, [latePenalty] each.
int timingScore(int over) => over <= 0 ? 100 : (100 - latePenalty * over).clamp(0, 100);

/// Hours counted for the driver: up to one hour is one; more is rounded up.
int hourBlocks(double hours) => hours <= 1 ? 1 : hours.ceil();

/// Times a specialist's hour price is counted: the first hour is whole, then
/// each half hour counts (1.5 hours = 1.5, 1.75 = 2, 2 = 2).
double specUnits(double hours) => hours <= 1 ? 1 : (hours * 2).ceil() / 2;

/// An accepted reason for being late, set up in the freelance settings:
/// for my arrival ([arrive]) or for a session's length.
class LateExcuse {
  String id;
  String text;
  bool arrive;
  LateExcuse({required this.id, required this.text, required this.arrive});

  Map<String, dynamic> toJson() => {'id': id, 'text': text, 'arrive': arrive};
  factory LateExcuse.fromJson(Map<String, dynamic> j) =>
      LateExcuse(id: '${j['id']}', text: '${j['text'] ?? ''}', arrive: j['arrive'] == true);
}

/// A fee some sessions carry, paid to someone else out of the session's money
/// (set up once in the freelance settings with its usual amount).
class SessionFee {
  String id;
  String name;
  int amount;
  SessionFee({required this.id, required this.name, this.amount = 0});

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'amount': amount};
  factory SessionFee.fromJson(Map<String, dynamic> j) =>
      SessionFee(id: '${j['id']}', name: '${j['name'] ?? ''}', amount: (j['amount'] as num?)?.toInt() ?? 0);
}

/// A fee of one trip: how much, and the account it was paid from. [txnId]
/// is its expense once recorded at «وصلت».
class TripCharge {
  String feeId;
  String name;
  int amount;
  String accountId;
  String txnId;
  TripCharge({required this.feeId, required this.name, this.amount = 0, this.accountId = '', this.txnId = ''});

  Map<String, dynamic> toJson() => {
    'feeId': feeId,
    'name': name,
    'amount': amount,
    'accountId': accountId,
    'txnId': txnId,
  };
  factory TripCharge.fromJson(Map<String, dynamic> j) => TripCharge(
    feeId: '${j['feeId']}',
    name: '${j['name'] ?? ''}',
    amount: (j['amount'] as num?)?.toInt() ?? 0,
    accountId: '${j['accountId'] ?? ''}',
    txnId: '${j['txnId'] ?? ''}',
  );
}

/// The driver's prices taken when the trip starts (later changes don't touch it).
class TripRates {
  /// Added for each hour after the first (same for every district).
  final int extraHour;

  /// Added for each specialist after the first.
  final int extraSpec;

  /// Fixed extra for the driver on every trip: not in the group message, kept from what is owed.
  final int bonus;
  const TripRates({this.extraHour = 0, this.extraSpec = 0, this.bonus = 0});

  Map<String, dynamic> toJson() => {'extraHour': extraHour, 'extraSpec': extraSpec, 'bonus': bonus};

  factory TripRates.fromJson(Object? j) {
    if (j is! Map) return const TripRates();
    int v(String k) => (j[k] as num?)?.toInt() ?? 0;
    return TripRates(extraHour: v('extraHour'), extraSpec: v('extraSpec'), bonus: v('bonus'));
  }
}

class Trip {
  String id;
  int no;
  bool done;
  DateTime createdAt;
  DateTime? doneAt;

  /// The freelance receipt recorded at «وصلت» (its key), and the account the cash went to.
  String fin;
  String accountId;
  String? payAccountId;

  /// Where the part of the specialists' money sent by transfer came from
  /// ([TripSpec.sent]), when the rest was paid from another account.
  String? sentAccountId;

  /// Part of the cash that went to another account (rare): [split] of it to
  /// [splitAccountId], recorded as a transfer from [accountId] ([splitTxnId]).
  String? splitAccountId;
  int split;
  String splitTxnId;

  /// While reopened for editing: the trip as it was (its JSON), for «خروج بدون تعديل».
  String? reopenedFrom;
  List<TripSpec> specs;
  List<Dest> dests;

  /// The session's fees paid to others (ticked on the trip).
  List<TripCharge> charges;
  String groupMsg;

  /// The second group message: the week's running total.
  String weekMsg;
  TripRates rates;

  /// Where I set off from (my location when the route or pickups were worked out).
  LatLng? startLoc;

  /// What [startLoc] is («موقعي», «المشوار 2», a saved place's name).
  String startName;

  /// Set off from the end of this trip (the one before, same day): its
  /// specialists still with me are not picked up, the others are taken home first.
  String fromTrip;

  /// [fromTrip]'s specialists not on this trip were taken home before it
  /// started ([startLoc] is the last one's home): none is dropped on the way.
  bool dropsDone;

  /// When to set off from [startLoc] to reach the first specialist on time.
  DateTime? leaveAt;

  /// The bank message that told of this trip's money reaching the account (it
  /// is not offered again for recording).
  String smsId;

  /// A stop on the way (a link), after the specialist number [viaAt] (0 = before them all).
  LatLng? via;
  String viaRaw;
  int viaAt;

  /// Kilometres driven: to the specialists, from them to the customers, and taking them back.
  double kmSpecs;
  double kmCustomers;
  double kmReturn;

  /// The last measure left out a stop with no place (or a leg failed): the
  /// kilometres are only part of the way.
  bool kmPartial;

  /// When «انتهت الجلسة» was pressed (the session starts at «وصلت», [doneAt]).
  DateTime? sessionEnd;

  /// The specialists were taken back after it.
  bool returned;

  /// The customer's time, kept at «وصلت» (to see whether I came on time).
  DateTime? dueAt;

  /// The specialists' order was changed by hand: it is not put in order again by itself.
  bool manualOrder;

  /// A delay not their fault (the customer, something else): not counted
  /// against me (arrival) or the specialists (session).
  bool excuseArrive;
  bool excuseSession;

  /// The reason picked for each (empty: «ليس بسببه» with no reason, or none).
  String excuseArriveText;
  String excuseSessionText;

  Trip({
    required this.id,
    required this.no,
    required this.createdAt,
    this.done = false,
    this.doneAt,
    this.fin = '',
    this.accountId = '',
    this.payAccountId,
    this.sentAccountId,
    this.splitAccountId,
    this.split = 0,
    this.splitTxnId = '',
    this.reopenedFrom,
    List<TripSpec>? specs,
    List<Dest>? dests,
    this.groupMsg = '',
    this.weekMsg = '',
    this.rates = const TripRates(),
    this.startLoc,
    this.startName = '',
    this.fromTrip = '',
    this.dropsDone = false,
    this.leaveAt,
    this.smsId = '',
    this.via,
    this.viaRaw = '',
    this.viaAt = 0,
    this.kmSpecs = 0,
    this.kmCustomers = 0,
    this.kmReturn = 0,
    this.kmPartial = false,
    this.sessionEnd,
    this.returned = false,
    this.dueAt,
    this.manualOrder = false,
    this.excuseArrive = false,
    this.excuseSession = false,
    this.excuseArriveText = '',
    this.excuseSessionText = '',
    List<TripCharge>? charges,
  }) : specs = specs ?? [],
       dests = dests ?? [],
       charges = charges ?? [];

  /// The fees paid to others out of this session.
  int get chargesTotal => charges.fold(0, (a, c) => a + c.amount);

  int get collected => dests.fold(0, (a, d) => a + d.collected);
  int get paidNow => specs.fold(0, (a, s) => a + s.nowPart);

  /// The part of [paidNow] sent by transfer from [sentAccountId].
  int get sentNow => specs.fold(0, (a, s) => a + s.sentPart);
  int get deferred => specs.fold(0, (a, s) => a + s.laterPart);
  int get allSpecs => paidNow + deferred;

  /// Some session was paid beforehand («تحويل»), even with no price written.
  bool get anyPrepaid => dests.any((d) => d.prepaid);

  /// Some session is paid in cash on arrival (or nothing is known yet).
  bool get anyCash => dests.isEmpty || dests.any((d) => !d.prepaid || d.collected > 0);

  /// Paid by the customer beforehand (to the freelance party): «تحويل».
  int get transferred => dests.fold(0, (a, d) => a + d.transferred);

  /// «مندوب»: each customer's district price with the hours after the first,
  /// and the extra for each specialist after the first.
  int get fees =>
      dests.fold(0, (a, d) => a + d.fee + rates.extraHour * (d.blocks - 1)) +
      rates.extraSpec * (specs.length > 1 ? specs.length - 1 : 0);

  /// «تمام»: what is left of the cash after every specialist and the driver.
  int get tamam => collected - allSpecs - fees;

  /// «الجلسة»: what this trip adds to what is owed to «العمل الحر»
  /// (cash − specialists paid now − «مندوب»); below zero when they hold the money.
  int get remaining => collected - paidNow - fees;

  /// What is really owed after the driver's fixed extra is kept.
  int get owed => remaining - rates.bonus;

  /// Decorating and setting up is needed at one of the customers.
  bool get decor => dests.any((d) => d.decor);

  /// The session's set length in minutes: the longest of the specialists'
  /// ([plannedFor]); with none, the longest customer's (one hour if not said)
  /// with [decorMinutes] more for decorating.
  int get plannedMinutes {
    if (specs.isNotEmpty) return specs.fold(0, (a, s) => plannedFor(s.sid) > a ? plannedFor(s.sid) : a);
    return _wholeMinutes;
  }

  int get _wholeMinutes {
    final h = dests.fold<double>(0, (a, d) => d.hours > a ? d.hours : a);
    return (h <= 0 ? 60 : (h * 60).round()) + (decor ? decorMinutes : 0);
  }

  /// The minutes set for one specialist: their work at the customer where it
  /// is longest, and [extraPerUnit] more for every further person or different
  /// service they give (one person, one service of two hours: just the two
  /// hours), with [decorMinutes] for decorating.
  int plannedFor(String sid) {
    var longest = 0.0, units = 0;
    for (final d in dests) {
      final split = d.jobs.any((j) => j.sids.isNotEmpty);
      if (!split) {
        // Not split between the specialists: each is there the whole session.
        final h = d.hours <= 0 ? 1.0 : d.hours;
        if (h > longest) longest = h;
        units += d.jobs.isEmpty ? 1 : d.jobs.fold(0, (a, j) => a + (j.people < 1 ? 1 : j.people));
        continue;
      }
      var h = 0.0;
      final persons = personHours(d.jobs);
      for (final j in d.jobs.where((j) => j.sids.contains(sid))) {
        h += jobLength(j);
        units += j.people < 1 ? 1 : j.people;
      }
      // A person given services by others too: they are there until that person is done.
      for (final j in d.jobs.where((j) => j.sids.contains(sid) && j.who > 0)) {
        if (persons[j.who]! > h) h = persons[j.who]!;
      }
      if (h > longest) longest = h;
    }
    if (units == 0) return _wholeMinutes; // on no service by name (added by hand)
    return (longest * 60).round() + extraPerUnit * (units - 1) + (decor ? decorMinutes : 0);
  }

  /// When [s] finished: their own time, else the session's end.
  DateTime? endOf(TripSpec s) => s.end ?? sessionEnd;

  /// Minutes [s]'s session went over what was set for them (below zero: shorter).
  int? overFor(TripSpec s) {
    final e = endOf(s);
    if (doneAt == null || e == null) return null;
    return e.difference(doneAt!).inMinutes - plannedFor(s.sid);
  }

  /// Whether [s]'s long session is not counted (a reason for them, else the trip's).
  bool excusedFor(TripSpec s) => s.excuseSet ? s.excused : excuseSession;

  /// The reason shown for [s] ('' = «ليس بسببه»).
  String excuseTextFor(TripSpec s) => s.excuseSet ? s.excuseText : excuseSessionText;

  /// Minutes counted late for [s]: over what was set, less [sessionGrace].
  int? lateFor(TripSpec s) {
    final o = overFor(s);
    if (o == null) return null;
    return o > sessionGrace && !excusedFor(s) ? o - sessionGrace : 0;
  }

  /// Minutes the session went over its set length (below zero: shorter): the
  /// most of the specialists'.
  int? get overMinutes {
    if (specs.isEmpty) return actualMinutes == null ? null : actualMinutes! - plannedMinutes;
    int? m;
    for (final s in specs) {
      final o = overFor(s);
      if (o != null && (m == null || o > m)) m = o;
    }
    return m;
  }

  /// Minutes counted late for the specialists: the most of theirs ([lateFor]).
  int? get sessionLate {
    if (specs.isEmpty) {
      final o = overMinutes;
      return o == null ? null : (o > sessionGrace && !excuseSession ? o - sessionGrace : 0);
    }
    int? m;
    for (final s in specs) {
      final l = lateFor(s);
      if (l != null && (m == null || l > m)) m = l;
    }
    return m;
  }

  /// The specialists whose session went over what is allowed (excused or not).
  List<TripSpec> get overSpecs => [
    for (final s in specs)
      if ((overFor(s) ?? 0) > sessionGrace) s,
  ];

  /// Minutes I came after the customer's time (below zero: early).
  /// The trip as it was before it was reopened (null when it was not).
  Trip? get before {
    final b = reopenedFrom;
    if (b == null) return null;
    try {
      return Trip.fromJson(Map<String, dynamic>.from(jsonDecode(b) as Map));
    } catch (_) {
      return null;
    }
  }

  /// Its JSON without the copy kept for editing.
  String get _plain => jsonEncode(toJson()..remove('reopenedFrom'));

  /// What an edit can change: without what reopening itself resets.
  static String _editable(Map<String, dynamic> j) =>
      jsonEncode(Map.of(j)..removeWhere((k, _) => const {'reopenedFrom', 'done', 'groupMsg', 'weekMsg'}.contains(k)));

  /// Reopened, and something in it changed since.
  bool get editChanged {
    final b = reopenedFrom;
    if (b == null) return false;
    try {
      return _editable(toJson()) != _editable(Map<String, dynamic>.from(jsonDecode(b) as Map));
    } catch (_) {
      return true;
    }
  }

  /// Keeps the trip as it is now, before editing it.
  void keepBeforeEditing() => reopenedFrom = _plain;

  int? get arriveLate => doneAt == null || dueAt == null ? null : doneAt!.difference(dueAt!).inMinutes;

  /// [arriveLate] as counted: none when excused.
  int? get arriveCounted => excuseArrive ? (arriveLate == null ? null : 0) : arriveLate;

  /// How long it really took, from «وصلت» to «انتهت الجلسة».
  int? get actualMinutes => doneAt == null || sessionEnd == null ? null : sessionEnd!.difference(doneAt!).inMinutes;

  /// Still in session: arrived, not ended, and not left open for more than a day.
  bool get inSession => done && sessionEnd == null && doneAt != null && DateTime.now().difference(doneAt!).inHours < 24;

  double get km => kmSpecs + kmCustomers + kmReturn;

  Map<String, dynamic> toJson() => {
    'id': id,
    'no': no,
    'done': done,
    'createdAt': createdAt.toIso8601String(),
    'doneAt': doneAt?.toIso8601String(),
    'fin': fin,
    'accountId': accountId,
    if (payAccountId != null) 'payAccountId': payAccountId,
    if (sentAccountId != null) 'sentAccountId': sentAccountId,
    if (splitAccountId != null && split > 0) 'splitAccountId': splitAccountId,
    if (split > 0) 'split': split,
    if (splitTxnId.isNotEmpty) 'splitTxnId': splitTxnId,
    if (reopenedFrom != null) 'reopenedFrom': reopenedFrom,
    'specs': specs.map((e) => e.toJson()).toList(),
    'dests': dests.map((e) => e.toJson()).toList(),
    'groupMsg': groupMsg,
    'weekMsg': weekMsg,
    'rates': rates.toJson(),
    'charges': [for (final c in charges) c.toJson()],
    'startLoc': startLoc?.toJson(),
    'startName': startName,
    'fromTrip': fromTrip,
    'dropsDone': dropsDone,
    'leaveAt': leaveAt?.toIso8601String(),
    'smsId': smsId,
    'via': via?.toJson(),
    'viaRaw': viaRaw,
    'viaAt': viaAt,
    'kmSpecs': kmSpecs,
    'kmCustomers': kmCustomers,
    'kmReturn': kmReturn,
    if (kmPartial) 'kmPartial': true,
    'sessionEnd': sessionEnd?.toIso8601String(),
    'returned': returned,
    'dueAt': dueAt?.toIso8601String(),
    'manualOrder': manualOrder,
    'excuseArrive': excuseArrive,
    'excuseSession': excuseSession,
    'excuseArriveText': excuseArriveText,
    'excuseSessionText': excuseSessionText,
  };

  factory Trip.fromJson(Map<String, dynamic> j) => Trip(
    id: j['id'] as String,
    no: (j['no'] as num?)?.toInt() ?? 0,
    done: j['done'] == true,
    createdAt: DateTime.tryParse('${j['createdAt']}') ?? DateTime.now(),
    doneAt: DateTime.tryParse('${j['doneAt']}'),
    fin: (j['fin'] ?? '') as String,
    accountId: (j['accountId'] ?? '') as String,
    payAccountId: j['payAccountId'] as String?,
    sentAccountId: j['sentAccountId'] as String?,
    splitAccountId: j['splitAccountId'] as String?,
    split: (j['split'] as num?)?.toInt() ?? 0,
    splitTxnId: (j['splitTxnId'] ?? '') as String,
    reopenedFrom: j['reopenedFrom'] as String?,
    specs: [for (final s in (j['specs'] as List? ?? const [])) TripSpec.fromJson(Map<String, dynamic>.from(s as Map))],
    dests: [for (final d in (j['dests'] as List? ?? const [])) Dest.fromJson(Map<String, dynamic>.from(d as Map))],
    groupMsg: (j['groupMsg'] ?? '') as String,
    weekMsg: (j['weekMsg'] ?? '') as String,
    rates: TripRates.fromJson(j['rates']),
    charges: [
      for (final c in (j['charges'] as List? ?? const [])) TripCharge.fromJson(Map<String, dynamic>.from(c as Map)),
    ],
    startLoc: LatLng.fromJson(j['startLoc']),
    startName: (j['startName'] ?? '') as String,
    fromTrip: (j['fromTrip'] ?? '') as String,
    dropsDone: j['dropsDone'] == true,
    leaveAt: DateTime.tryParse('${j['leaveAt']}'),
    smsId: (j['smsId'] ?? '') as String,
    via: LatLng.fromJson(j['via']),
    viaRaw: (j['viaRaw'] ?? '') as String,
    viaAt: (j['viaAt'] as num?)?.toInt() ?? 0,
    kmSpecs: (j['kmSpecs'] as num?)?.toDouble() ?? 0,
    kmCustomers: (j['kmCustomers'] as num?)?.toDouble() ?? 0,
    kmReturn: (j['kmReturn'] as num?)?.toDouble() ?? 0,
    kmPartial: j['kmPartial'] == true,
    sessionEnd: DateTime.tryParse('${j['sessionEnd']}'),
    returned: j['returned'] == true,
    dueAt: DateTime.tryParse('${j['dueAt']}'),
    manualOrder: j['manualOrder'] == true,
    excuseArrive: j['excuseArrive'] == true,
    excuseSession: j['excuseSession'] == true,
    excuseArriveText: '${j['excuseArriveText'] ?? ''}',
    excuseSessionText: '${j['excuseSessionText'] ?? ''}',
  );
}

/// A place to set off from, kept in the settings («البيت», «المكتب»).
class StartPlace {
  String id;
  String name;
  String raw;
  LatLng? loc;
  StartPlace({required this.id, this.name = '', this.raw = '', this.loc});

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'raw': raw, 'loc': loc?.toJson()};

  factory StartPlace.fromJson(Map<String, dynamic> j) => StartPlace(
    id: j['id'] as String,
    name: (j['name'] ?? '') as String,
    raw: (j['raw'] ?? '') as String,
    loc: LatLng.fromJson(j['loc']),
  );
}

/// What a field of an order is called in a learnt word («زمن الوصول» → the time).
const lessonFields = {'time': 'الوقت', 'amount': 'المبلغ', 'hours': 'مدة الجلسة'};

/// A word learnt from my corrections: the number after it in a message is
/// [field] («زمن الوصول 9» → the time is 9).
class LabelRule {
  final String id;
  String label;
  String field;
  bool on;
  int used;
  DateTime at;
  LabelRule({required this.id, required this.label, required this.field, this.on = true, this.used = 0, DateTime? at})
    : at = at ?? DateTime.now();

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'field': field,
    'on': on,
    'used': used,
    'at': at.toIso8601String(),
  };

  factory LabelRule.fromJson(Map<String, dynamic> j) => LabelRule(
    id: j['id'] as String,
    label: (j['label'] ?? '') as String,
    field: (j['field'] ?? 'time') as String,
    on: j['on'] != false,
    used: (j['used'] as num?)?.toInt() ?? 0,
    at: DateTime.tryParse('${j['at']}'),
  );
}

/// A message I corrected, with what it really says: shown to the smart
/// reading as an example before it reads a message like it.
class ReadExample {
  final String id;
  String message;

  /// The smart reading's keys (amount, service, hours, time, district, address) and their right values.
  Map<String, String> answer;
  bool on;
  DateTime at;
  ReadExample({required this.id, required this.message, required this.answer, this.on = true, DateTime? at})
    : at = at ?? DateTime.now();

  Map<String, dynamic> toJson() => {
    'id': id,
    'message': message,
    'answer': answer,
    'on': on,
    'at': at.toIso8601String(),
  };

  factory ReadExample.fromJson(Map<String, dynamic> j) => ReadExample(
    id: j['id'] as String,
    message: (j['message'] ?? '') as String,
    answer: {for (final e in ((j['answer'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'},
    on: j['on'] != false,
    at: DateTime.tryParse('${j['at']}'),
  );
}

/// Keeping to time over some trips: sessions (a specialist's) or arrivals (mine).
class Timing {
  /// Trips measured.
  final int count;

  /// The late ones, newest first, each with its minutes late (and the
  /// specialist, for sessions with more than one).
  final List<(Trip, int, TripSpec?)> late;

  /// Minutes late in all, and the minutes set for all (for the share late).
  final int lateMinutes;
  final int planned;

  /// Late ones not counted (not their fault).
  final List<(Trip, TripSpec?)> excused;

  /// The trips' scores added up (each out of 100: [timingScore]).
  final int? scoreSum;
  const Timing(this.count, this.late, this.lateMinutes, this.planned, {this.excused = const [], this.scoreSum});

  /// Keeping to time out of 100 (null: nothing measured): the average of the
  /// trips' scores, each losing [latePenalty] for every minute past what is allowed.
  int? get onTimePct => count == 0
      ? null
      : scoreSum != null
      ? (scoreSum! / count).round()
      : ((count - late.length) * 100 / count).round();

  /// The minutes late as a share of the minutes set, out of 100.
  int get latePct => planned == 0 ? 0 : (lateMinutes * 100 / planned).round();

  /// The average minutes late of the late ones.
  int get avgLate => late.isEmpty ? 0 : (lateMinutes / late.length).round();
}

/// The sessions of [trips] that [sid] was on and that were ended with «انتهت
/// الجلسة»: late when over the set length by more than [sessionGrace].
Timing sessionTiming(Iterable<Trip> trips, {String? sid}) {
  var count = 0, minutes = 0, planned = 0, score = 0;
  final late = <(Trip, int, TripSpec?)>[];
  final excused = <(Trip, TripSpec?)>[];
  for (final t in trips) {
    // Each specialist's session on its own.
    for (final x in t.specs) {
      if (sid != null && x.sid != sid) continue;
      final l = t.lateFor(x);
      if (l == null) continue;
      final who = t.specs.length > 1 ? x : null;
      count++;
      if (t.excusedFor(x) && t.overFor(x)! > sessionGrace) excused.add((t, who));
      planned += t.plannedFor(x.sid);
      score += timingScore(l);
      if (l > 0) {
        late.add((t, l, who));
        minutes += l;
      }
    }
  }
  late.sort((a, b) => (b.$1.doneAt ?? b.$1.createdAt).compareTo(a.$1.doneAt ?? a.$1.createdAt));
  return Timing(count, late, minutes, planned, excused: excused, scoreSum: score);
}

/// My arrivals at «وصلت» against the customers' times: late after [arriveGrace] minutes.
Timing arriveTiming(Iterable<Trip> trips) {
  var count = 0, minutes = 0, planned = 0, score = 0;
  final late = <(Trip, int, TripSpec?)>[];
  final excused = <(Trip, TripSpec?)>[];
  for (final t in trips) {
    final m = t.arriveCounted;
    if (m == null) continue;
    count++;
    if (t.excuseArrive && (t.arriveLate ?? 0) > arriveGrace) excused.add((t, null));
    planned += t.plannedMinutes;
    score += timingScore(m - arriveGrace);
    if (m > arriveGrace) {
      late.add((t, m, null));
      minutes += m;
    }
  }
  late.sort((a, b) => (b.$1.doneAt ?? b.$1.createdAt).compareTo(a.$1.doneAt ?? a.$1.createdAt));
  return Timing(count, late, minutes, planned, excused: excused, scoreSum: score);
}
