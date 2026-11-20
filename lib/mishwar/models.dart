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

  /// What they get for each service they give: service id → halalas.
  Map<String, int> prices;

  Specialist({
    required this.id,
    this.name = '',
    this.aliases = '',
    this.male = false,
    this.fee = 0,
    this.locRaw = '',
    this.loc,
    this.later = false,
    Map<String, int>? prices,
  }) : prices = prices ?? {};

  /// Their amount for an order with [serviceIds]: the prices of the services
  /// they give, else their usual amount.
  int amountFor(List<String> serviceIds) {
    final known = [for (final id in serviceIds) ?prices[id]];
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
    'prices': prices,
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
    prices: {
      for (final e in ((j['prices'] as Map?) ?? const {}).entries)
        if (e.value is num) '${e.key}': (e.value as num).toInt(),
    },
  );
}

/// A district with its delivery price and its boundary (one point per line).
class District {
  String id;
  String name;
  String aliases;
  int price; // halalas
  String polyText;

  District({required this.id, this.name = '', this.aliases = '', this.price = 0, this.polyText = ''});

  List<String> get names =>
      [name, ...aliases.split(RegExp('[,،]'))].map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  List<LatLng> get polygon => polyText.split(RegExp(r'\n+')).map(parseLoc).whereType<LatLng>().toList();

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'aliases': aliases, 'price': price, 'polyText': polyText};

  factory District.fromJson(Map<String, dynamic> j) => District(
    id: j['id'] as String,
    name: (j['name'] ?? '') as String,
    aliases: (j['aliases'] ?? '') as String,
    price: (j['price'] as num?)?.toInt() ?? 0,
    polyText: (j['polyText'] ?? '') as String,
  );
}

class Service {
  String id;
  String name;
  String aliases;

  Service({required this.id, this.name = '', this.aliases = ''});

  List<String> get names =>
      [name, ...aliases.split(RegExp('[,،]'))].map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'aliases': aliases};

  factory Service.fromJson(Map<String, dynamic> j) =>
      Service(id: j['id'] as String, name: (j['name'] ?? '') as String, aliases: (j['aliases'] ?? '') as String);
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

  TripSpec({required this.sid, required this.name, this.male = false, this.amount = 0, this.paidNow = true});

  Map<String, dynamic> toJson() => {'sid': sid, 'name': name, 'male': male, 'amount': amount, 'paidNow': paidNow};

  factory TripSpec.fromJson(Map<String, dynamic> j) => TripSpec(
    sid: j['sid'] as String,
    name: (j['name'] ?? '') as String,
    male: j['male'] == true,
    amount: (j['amount'] as num?)?.toInt() ?? 0,
    paidNow: j['paidNow'] != false,
  );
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

  Dest({
    required this.id,
    this.phone = '',
    this.services = '',
    this.time = '',
    this.amount = 0,
    this.prepaid = false,
    this.old = false,
    this.districtId = '',
    this.districtGuess = '',
    this.fee = 0,
    this.address = '',
    this.notes = '',
    this.locRaw = '',
    this.loc,
    List<String>? serviceIds,
  }) : serviceIds = serviceIds ?? [];

  int get collected => prepaid ? 0 : amount;

  Map<String, dynamic> toJson() => {
    'id': id,
    'phone': phone,
    'services': services,
    'time': time,
    'amount': amount,
    'prepaid': prepaid,
    'old': old,
    'districtId': districtId,
    'districtGuess': districtGuess,
    'fee': fee,
    'address': address,
    'notes': notes,
    'locRaw': locRaw,
    'loc': loc?.toJson(),
    'serviceIds': serviceIds,
  };

  factory Dest.fromJson(Map<String, dynamic> j) => Dest(
    id: j['id'] as String,
    phone: (j['phone'] ?? '') as String,
    services: (j['services'] ?? '') as String,
    time: (j['time'] ?? '') as String,
    amount: (j['amount'] as num?)?.toInt() ?? 0,
    prepaid: j['prepaid'] == true,
    old: j['old'] == true,
    districtId: (j['districtId'] ?? '') as String,
    districtGuess: (j['districtGuess'] ?? '') as String,
    fee: (j['fee'] as num?)?.toInt() ?? 0,
    address: (j['address'] ?? '') as String,
    notes: (j['notes'] ?? '') as String,
    locRaw: (j['locRaw'] ?? '') as String,
    loc: LatLng.fromJson(j['loc']),
    serviceIds: [for (final x in (j['serviceIds'] as List? ?? const [])) '$x'],
  );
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
  List<TripSpec> specs;
  List<Dest> dests;
  String groupMsg;

  Trip({
    required this.id,
    required this.no,
    required this.createdAt,
    this.done = false,
    this.doneAt,
    this.fin = '',
    this.accountId = '',
    List<TripSpec>? specs,
    List<Dest>? dests,
    this.groupMsg = '',
  }) : specs = specs ?? [],
       dests = dests ?? [];

  int get collected => dests.fold(0, (a, d) => a + d.collected);
  int get paidNow => specs.fold(0, (a, s) => a + (s.paidNow ? s.amount : 0));
  int get deferred => specs.fold(0, (a, s) => a + (s.paidNow ? 0 : s.amount));
  int get fees => dests.fold(0, (a, d) => a + d.fee);

  /// What is owed to «العمل الحر» for this trip: collected − specialists paid now − delivery.
  int get remaining => collected - paidNow - fees;

  Map<String, dynamic> toJson() => {
    'id': id,
    'no': no,
    'done': done,
    'createdAt': createdAt.toIso8601String(),
    'doneAt': doneAt?.toIso8601String(),
    'fin': fin,
    'accountId': accountId,
    'specs': specs.map((e) => e.toJson()).toList(),
    'dests': dests.map((e) => e.toJson()).toList(),
    'groupMsg': groupMsg,
  };

  factory Trip.fromJson(Map<String, dynamic> j) => Trip(
    id: j['id'] as String,
    no: (j['no'] as num?)?.toInt() ?? 0,
    done: j['done'] == true,
    createdAt: DateTime.tryParse('${j['createdAt']}') ?? DateTime.now(),
    doneAt: DateTime.tryParse('${j['doneAt']}'),
    fin: (j['fin'] ?? '') as String,
    accountId: (j['accountId'] ?? '') as String,
    specs: [for (final s in (j['specs'] as List? ?? const [])) TripSpec.fromJson(Map<String, dynamic>.from(s as Map))],
    dests: [for (final d in (j['dests'] as List? ?? const [])) Dest.fromJson(Map<String, dynamic>.from(d as Map))],
    groupMsg: (j['groupMsg'] ?? '') as String,
  );
}
