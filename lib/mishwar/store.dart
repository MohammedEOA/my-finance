import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../data/db.dart';
import '../state/freelance.dart' show freelanceWeekOf, freelanceWorkDay;
import '../util/format.dart';
import 'device.dart' show Drive, clockText, currentLocation, driveInfo, expandedLinks, roundUp5;
import 'english.dart';
import 'geo.dart';
import 'messages.dart';
import 'models.dart';
import 'smart.dart';
import 'text.dart' show westernDigits, withoutChatStamps;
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
  String customerTemplateEn = defaultCustomerTemplateEn;
  int _seq = 0;

  /// The driver's prices besides the districts' (set in the trips settings).
  TripRates rates = const TripRates();

  /// Each specialist category's amount for each service: category → service id → halalas.
  Map<String, Map<String, int>> categoryPrices = {};

  /// [sp]'s category's prices.
  Map<String, int> pricesOf(Specialist sp) => categoryPrices[sp.category] ?? const {};

  void setCategoryPrice(String category, String serviceId, int halalas) {
    final m = categoryPrices.putIfAbsent(category, () => {});
    halalas > 0 ? m[serviceId] = halalas : m.remove(serviceId);
    save();
  }

  /// Delivery price of each district category ([districtTiers]).
  List<int> tierPrices = List.filled(districtTiers.length, 0);

  /// Fees some sessions carry («رسوم الجلسات» in the settings).
  List<SessionFee> sessionFees = [];

  /// Accepted reasons for being late («أعذار التأخير» in the settings).
  List<LateExcuse> excuses = [];

  /// Orders kept to finish later (e.g. the specialist isn't known yet).
  List<SavedDraft> drafts = [];

  /// Minutes before a pickup that the «تحرّك الآن» notice comes.
  int alertLead = 10;

  /// «اقتربت»: WhatsApp to a specialist this many minutes before I reach them.
  int approachMinutes = 2;
  String approachTemplate = defaultApproachTemplate;

  /// Nationalities in the order the specialists list shows them (first = top).
  List<String> natOrder = ['اندونيسي', 'فلبيني'];

  /// The specialists' usual order: which column counts first ('pay', 'gender',
  /// 'nat', 'name'), and which side of pay and gender comes first.
  List<String> sortKeys = ['pay', 'gender', 'nat', 'name'];
  bool freeFirst = true;
  bool menFirst = true;

  /// Schedules the «تحرّك الآن» notices (set by the app; replaced on every save).
  static void Function(List<({DateTime when, String title, String body})>)? onAlerts;

  /// His own Google Maps key (Routes API): drive times with traffic. Empty = the free service.
  String mapsKey = '';

  /// The order-reading model in use ('' = none; see smart.dart).
  String smartModel = '';

  /// Set in tests instead of the model on the phone.
  static SmartEngine? smartEngine;

  /// Places to set off from, kept in the settings.
  List<StartPlace> places = [];

  /// «التصحيحات التلقائية»: words learnt from my corrections, and corrected
  /// messages shown to the smart reading as examples.
  List<LabelRule> rules = [];
  List<ReadExample> examples = [];

  /// The pickup times follow every change that moves them (off in tests: no network).
  static bool autoPickups = false;

  /// The finished trip whose group message is shown on the trips page.
  String? lastDoneId;

  Future<void> load() async {
    final raw = await db.getMeta(_key);
    if (raw != null) {
      try {
        _read(Map<String, dynamic>.from(jsonDecode(raw) as Map));
      } catch (_) {}
    }
    try {
      readyEnglish = readyDistrictEnglish(await jeddahDistricts());
    } catch (_) {}
    notifyListeners();
  }

  /// English names of the ready-made districts, by their Arabic names.
  Map<String, String> readyEnglish = {};

  /// The English of a district: as he spelled it, else the ready-made list's,
  /// else its Arabic name.
  String districtEn(District d) {
    if (d.en.trim().isNotEmpty) return d.en.trim();
    for (final n in d.names) {
      final e = readyEnglish[norm(n)];
      if (e != null) return e;
    }
    return d.name;
  }

  String districtNameEn(Dest d) {
    final x = district(d.districtId);
    if (x != null) return districtEn(x);
    return readyEnglish[norm(d.districtGuess)] ?? d.districtGuess;
  }

  void _read(Map<String, dynamic> j) {
    List<Map<String, dynamic>> list(String k) => [
      for (final e in (j[k] as List? ?? const [])) Map<String, dynamic>.from(e as Map),
    ];
    specialists = [for (final e in list('specialists')) Specialist.fromJson(e)];
    districts = [for (final e in list('districts')) District.fromJson(e)];
    services = [for (final e in list('services')) Service.fromJson(e)];
    trips = [for (final e in list('trips')) Trip.fromJson(e)];
    for (final t in trips) {
      if (t.doneAt != null && t.dueAt == null) t.dueAt = dueOf(t, t.doneAt!);
    }
    // The riyal sign instead of the word (asked on 2026-11-26).
    customerTemplate = ((j['tpl_customer'] as String?) ?? defaultCustomerTemplate).replaceAll(
      '{المبلغ} ريال',
      '{المبلغ} ⃁',
    );
    arrivedTemplate = (j['tpl_arrived'] as String?) ?? defaultArrivedTemplate;
    customerTemplateEn = (j['tpl_customer_en'] as String?) ?? defaultCustomerTemplateEn;
    _seq = (j['seq'] as num?)?.toInt() ?? trips.fold<int>(0, (a, t) => t.no > a ? t.no : a);
    lastDoneId = j['last_done'] as String?;
    rates = TripRates.fromJson(j['rates']);
    categoryPrices = {
      for (final e in ((j['category_prices'] as Map?) ?? const {}).entries)
        '${e.key}': {
          for (final p in ((e.value as Map?) ?? const {}).entries)
            if (p.value is num) '${p.key}': (p.value as num).toInt(),
        },
    };
    final tp = [for (final x in (j['tier_prices'] as List? ?? const [])) (x as num?)?.toInt() ?? 0];
    tierPrices = [for (var i = 0; i < districtTiers.length; i++) i < tp.length ? tp[i] : 0];
    sessionFees = [for (final e in list('session_fees')) SessionFee.fromJson(e)];
    excuses = [for (final e in list('excuses')) LateExcuse.fromJson(e)];
    mapsKey = (j['maps_key'] ?? '') as String;
    smartModel = (j['smart_model'] ?? '') as String;
    drafts = [for (final e in list('drafts')) SavedDraft.fromJson(e)];
    places = [for (final e in list('places')) StartPlace.fromJson(e)];
    rules = [for (final e in list('rules')) LabelRule.fromJson(e)];
    examples = [for (final e in list('examples')) ReadExample.fromJson(e)];
    seeded = j['seeded'] == true;
    fixes = {for (final x in (j['fixes'] as List? ?? const [])) '$x'};
    alertLead = (j['alert_lead'] as num?)?.toInt() ?? 10;
    approachMinutes = (j['approach_min'] as num?)?.toInt() ?? 2;
    approachTemplate = (j['tpl_approach'] as String?) ?? defaultApproachTemplate;
    if (oldApproachTemplates.contains(approachTemplate)) approachTemplate = defaultApproachTemplate;
    if (j['nat_order'] is List) natOrder = [for (final x in j['nat_order'] as List) '$x'];
    if (j['sort_keys'] is List) {
      final k = [for (final x in j['sort_keys'] as List) '$x'];
      if (k.toSet().containsAll(const ['pay', 'gender', 'nat', 'name'])) sortKeys = k;
    }
    freeFirst = j['free_first'] != false;
    menFirst = j['men_first'] != false;
    renumber();
    for (final t in openTrips) {
      refreshDistrictFees(t);
    }
    // Pickups worked out already (and maybe moved by hand) stay as they are.
    _pickupSig.clear();
    for (final t in trips) {
      if (!t.done && t.specs.any((x) => x.pickup != null)) _pickupSig[t.id] = pickupSig(t);
    }
  }

  Map<String, dynamic> toJson() => {
    'specialists': specialists.map((e) => e.toJson()).toList(),
    'districts': districts.map((e) => e.toJson()).toList(),
    'services': services.map((e) => e.toJson()).toList(),
    'trips': trips.map((e) => e.toJson()).toList(),
    'tpl_customer': customerTemplate,
    'tpl_arrived': arrivedTemplate,
    'tpl_customer_en': customerTemplateEn,
    'seq': _seq,
    'last_done': lastDoneId,
    'rates': rates.toJson(),
    'category_prices': categoryPrices,
    'tier_prices': tierPrices,
    'session_fees': [for (final f in sessionFees) f.toJson()],
    'excuses': [for (final e in excuses) e.toJson()],
    'maps_key': mapsKey,
    'smart_model': smartModel,
    'drafts': drafts.map((e) => e.toJson()).toList(),
    'places': places.map((e) => e.toJson()).toList(),
    'rules': rules.map((e) => e.toJson()).toList(),
    'examples': examples.map((e) => e.toJson()).toList(),
    'seeded': seeded,
    'fixes': fixes.toList(),
    'alert_lead': alertLead,
    'approach_min': approachMinutes,
    'tpl_approach': approachTemplate,
    'nat_order': natOrder,
    'sort_keys': sortKeys,
    'free_first': freeFirst,
    'men_first': menFirst,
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
    _alerts();
    _pickupsFollow();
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

  final _pickupSig = <String, String>{};
  Timer? _pickupTimer;

  /// What the pickup times of [t] depend on: the customer's place and time,
  /// the specialists, their order and places.
  String pickupSig(Trip t) {
    final d = t.dests.where((x) => x.loc != null).firstOrNull;
    if (d == null) return '';
    final session = d.eta ?? (d.byRoute ? null : parseClock(d.time, DateTime.now()));
    if (session == null) return '';
    return [
      '${d.loc!.lat},${d.loc!.lng}',
      '${session.hour}:${session.minute}',
      for (final x in t.specs) '${x.sid}@${x.withMe ? 'me' : '${pickLoc(x)?.lat},${pickLoc(x)?.lng}'}',
      'via${t.via?.lat},${t.via?.lng}@${t.viaAt}',
      'from${t.fromTrip}${t.dropsDone ? '-' : ''}',
    ].join('|');
  }

  /// A change that moves the pickups: they are worked out again a moment later.
  void _pickupsFollow() {
    if (!autoPickups) return;
    final due = [
      for (final t in openTrips)
        if (t.specs.isNotEmpty && pickupSig(t).isNotEmpty && _pickupSig[t.id] != pickupSig(t)) t,
    ];
    if (due.isEmpty) return;
    _pickupTimer?.cancel();
    _pickupTimer = Timer(const Duration(milliseconds: 1500), () async {
      for (final t in due) {
        final sig = pickupSig(t);
        if (sig.isEmpty || _pickupSig[t.id] == sig) continue;
        _pickupSig[t.id] = sig;
        try {
          // Nothing worked out (no network): tried again at the next change.
          final here = t.startLoc ?? await currentLocation().timeout(const Duration(seconds: 8), onTimeout: () => null);
          if (await setPickups(t, here: here) == 0) _pickupSig.remove(t.id);
        } catch (_) {
          _pickupSig.remove(t.id);
        }
      }
    });
  }

  String? _alertSig;

  /// «تحرّك الآن» before each pickup of the open trip still ahead.
  void _alerts() {
    final cb = onAlerts;
    if (cb == null) return;
    final now = DateTime.now();
    final list = [
      // Before setting off: the drive from the start to the first specialist, and [alertLead] more.
      for (final t in openTrips)
        if (t.leaveAt != null && t.leaveAt!.subtract(Duration(minutes: alertLead)).isAfter(now))
          if (t.specs.where((x) => x.pickup != null).firstOrNull case final x?)
            (
              when: t.leaveAt!.subtract(Duration(minutes: alertLead)),
              title: 'تحرّك بعد $alertLead دقائق إلى ${x.name}',
              body: 'انطلق ${clockText(t.leaveAt!)} لتصل له ${clockText(x.pickup!)} · مشوار ${t.no}',
            ),
      // The session's set time is over.
      for (final t in finished)
        if (t.inSession && t.doneAt!.add(Duration(minutes: t.plannedMinutes)).isAfter(now))
          (
            when: t.doneAt!.add(Duration(minutes: t.plannedMinutes)),
            title: 'انتهى وقت جلسة مشوار ${t.no}',
            body: 'المحددة ${t.plannedMinutes} دقيقة. اضغط «انتهت الجلسة» عند الخروج.',
          ),
    ];
    final sig = list.map((e) => '${e.when}|${e.title}|${e.body}').join(';');
    if (sig == _alertSig) return;
    _alertSig = sig;
    cb(list);
  }

  void setApproach({int? minutes, String? template}) {
    if (minutes != null) approachMinutes = minutes.clamp(1, 30);
    if (template != null) approachTemplate = template;
    save();
  }

  /// The «اقتربت» message to [sp].
  String approachMsg(TripSpec sp) =>
      approachTemplate.replaceAll('{الاسم}', sp.name).replaceAll('{الدقائق}', '$approachMinutes');

  void setAlertLead(int m) {
    alertLead = m;
    save();
  }

  /// Writes what is waiting (before leaving a page).
  Future<void> flush() => _timer == null ? Future.value() : _write();

  // ---------- lookups ----------
  /// Every trip not finished yet (several can be open at once).
  List<Trip> get openTrips => trips.where((t) => !t.done).toList();

  /// The trip shown: the one chosen, else the first open one. [startNewTrip]
  /// shows none, so the next order starts another trip.
  String? currentId;
  Trip? get active {
    if (currentId == '') return null;
    final open = openTrips;
    return open.where((t) => t.id == currentId).firstOrNull ?? open.firstOrNull;
  }

  void showTrip(String id) {
    currentId = id;
    notifyListeners();
  }

  /// The next order read starts a new trip, beside the open ones.
  void startNewTrip() {
    currentId = '';
    notifyListeners();
  }

  Specialist? specialist(String id) => specialists.where((s) => s.id == id).firstOrNull;
  District? district(String id) => districts.where((d) => d.id == id).firstOrNull;
  String districtName(Dest d) => district(d.districtId)?.name ?? d.districtGuess;

  /// A district's delivery price (its category's, or its own).
  int districtPrice(District d) => d.priceWith(tierPrices);

  /// Refresh the prices of an open trip before displaying or recording its total.
  void refreshDistrictFees(Trip t) {
    if (t.done) return;
    for (final d in t.dests) {
      final x = district(d.districtId);
      if (x != null) d.fee = districtPrice(x);
    }
  }

  /// A district sorted (or given its own price) from a trip: kept in the
  /// settings, and the open trips' customers in it follow.
  void setDistrictTier(District x, int tier, {int? price}) {
    x.tier = tier;
    if (price != null) x.price = price;
    for (final t in openTrips) {
      for (final d in t.dests) {
        if (d.districtId == x.id) d.fee = districtPrice(x);
      }
    }
    save(now: true);
  }

  void addExcuse({required bool arrive}) {
    excuses.add(LateExcuse(id: newId(), text: '', arrive: arrive));
    save();
  }

  void editExcuse(LateExcuse e, String text) {
    e.text = text;
    save();
  }

  void deleteExcuse(LateExcuse e) {
    excuses.remove(e);
    save();
  }

  /// The accepted reasons for my arrivals ([arrive]) or for sessions' length.
  List<LateExcuse> excusesFor({required bool arrive}) =>
      excuses.where((e) => e.arrive == arrive && e.text.trim().isNotEmpty).toList();

  /// Excuses [t]'s late arrival ([arrive]) or long session with [reason]
  /// (null: counted again); for one specialist when [spec] is given.
  void setExcuse(Trip t, {required bool arrive, String? reason, TripSpec? spec}) {
    if (spec != null) {
      spec
        ..excuseSet = true
        ..excused = reason != null
        ..excuseText = reason ?? '';
    } else if (arrive) {
      t.excuseArrive = reason != null;
      t.excuseArriveText = reason ?? '';
    } else {
      t.excuseSession = reason != null;
      t.excuseSessionText = reason ?? '';
    }
    save(now: true);
  }

  void addSessionFee(String name, int amount) {
    sessionFees.add(SessionFee(id: newId(), name: name, amount: amount));
    save();
  }

  void editSessionFee(SessionFee f, {String? name, int? amount}) {
    if (name != null) f.name = name;
    if (amount != null) f.amount = amount;
    save();
  }

  void deleteSessionFee(SessionFee f) {
    sessionFees.remove(f);
    save();
  }

  /// Ticks or unticks [f] on [t] (its usual amount, the account picked by hand).
  void toggleCharge(Trip t, SessionFee f, bool on) {
    t.charges.removeWhere((c) => c.feeId == f.id);
    if (on) t.charges.add(TripCharge(feeId: f.id, name: f.name, amount: f.amount));
    save(now: true);
  }

  /// A new price for a category: open trips' customers in it follow.
  void setTierPrice(int tier, int price) {
    tierPrices[tier] = price;
    for (final t in openTrips) {
      for (final d in t.dests) {
        if (district(d.districtId)?.tier == tier) d.fee = price;
      }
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

  void setTemplates({String? customer, String? arrived, String? customerEn}) {
    if (customer != null) customerTemplate = customer;
    if (customerEn != null) customerTemplateEn = customerEn;
    if (arrived != null) arrivedTemplate = arrived;
    save();
  }

  // ---------- trips ----------
  ParsedOrder parse(String text, String loc) {
    text = withoutChatStamps(text);
    final p = parseOrder(text, loc, specialists: specialists, services: services, districts: districts, rules: rules);
    for (final id in p.rulesUsed) {
      rules.where((x) => x.id == id).firstOrNull?.used++;
    }
    if (p.rulesUsed.isNotEmpty) save();
    return p;
  }

  /// The words before [number] on the message's line with it («زمن الوصول» in «زمن الوصول 9»).
  static String? labelBefore(String raw, String number) {
    for (final line in raw.split('\n')) {
      final t = westernDigits(line);
      final m = RegExp('(^|[^\\d.:])${RegExp.escape(number)}(?![\\d])').firstMatch(t);
      if (m == null) continue;
      final words = t
          .substring(0, m.start + m[1]!.length)
          .replaceAll(RegExp(r'[^ء-ي\s]'), ' ')
          .trim()
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toList();
      if (words.isEmpty) continue;
      return words.skip(words.length > 3 ? words.length - 3 : 0).join(' ');
    }
    return null;
  }

  /// Saves what my corrections of an order teach: the word before a number
  /// I set by hand, and the message itself as an example.
  List<String> _learnFields(ParsedOrder before, ParsedOrder after) {
    final out = <String>[];
    final raw = after.raw.isNotEmpty ? after.raw : before.raw;
    if (raw.trim().isEmpty) return out;
    String n(double v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';
    final changed = <String, String>{
      if (after.time != before.time && RegExp(r'\d').hasMatch(westernDigits(after.time)))
        'time': RegExp(r'\d{1,2}(?::\d{2})?').firstMatch(westernDigits(after.time))![0]!,
      if (after.amount != before.amount && after.amount > 0) 'amount': n(after.amount / 100),
      if (after.hours != before.hours && after.hours > 0) 'hours': n(after.hours),
    };
    for (final e in changed.entries) {
      final label = labelBefore(raw, e.value);
      if (label == null) continue;
      if (rules.any((x) => x.field == e.key && norm(x.label) == norm(label))) continue;
      rules.add(LabelRule(id: newId(), label: label, field: e.key));
      out.add('«$label» = ${lessonFields[e.key]}');
    }
    final fixed =
        changed.isNotEmpty ||
        after.services.trim() != before.services.trim() ||
        after.districtId != before.districtId ||
        after.address.trim() != before.address.trim();
    if (fixed) {
      final at = parseClock(after.time, DateTime.now());
      examples.add(
        ReadExample(
          id: newId(),
          message: raw.length > 800 ? raw.substring(0, 800) : raw,
          answer: {
            if (after.amount > 0) 'amount': n(after.amount / 100),
            if (after.services.trim().isNotEmpty) 'service': after.services.trim(),
            if (after.hours > 0) 'hours': n(after.hours),
            if (at != null) 'time': '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}',
            if ((district(after.districtId)?.name ?? after.districtGuess).isNotEmpty)
              'district': district(after.districtId)?.name ?? after.districtGuess,
            if (after.address.trim().isNotEmpty) 'address': after.address.trim(),
          },
        ),
      );
      // The latest 40 are kept.
      if (examples.length > 40) examples.removeRange(0, examples.length - 40);
    }
    return out;
  }

  /// The corrected messages most like [text] (by shared words), for the smart reading.
  List<ReadExample> examplesFor(String text, {int max = 2}) {
    Set<String> words(String t) => norm(t).split(RegExp(r'[^ء-ي]+')).where((w) => w.length >= 3).toSet();
    final mine = words(text);
    final scored = [
      for (final x in examples)
        if (x.on) (x, words(x.message).intersection(mine).length),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    return [
      for (final (x, n) in scored.take(max))
        if (n > 0) x,
    ];
  }

  void saveRule(LabelRule x) {
    if (!rules.contains(x)) rules.add(x);
    save(now: true);
  }

  void removeRule(LabelRule x) {
    rules.remove(x);
    save(now: true);
  }

  void removeExample(ReadExample x) {
    examples.remove(x);
    save(now: true);
  }

  /// Learns from what was corrected on the check after reading, so the same
  /// wording is read right next time. Returns what was learnt (for a note).
  List<String> learn(ParsedOrder before, ParsedOrder after) {
    final out = <String>[];
    void alias(dynamic x, String name) {
      final names = (x.names as List<String>).map(norm).toSet();
      if (names.contains(norm(name))) return;
      x.aliases = [if ((x.aliases as String).trim().isNotEmpty) (x.aliases as String).trim(), name].join('، ');
      out.add('«$name» = ${x.name}');
    }

    // A district written another way: «غير مسجّل: ملقا» corrected to Al-Malqa.
    final d = district(after.districtId);
    if (d != null && before.districtId.isEmpty && before.districtGuess.trim().isNotEmpty) {
      alias(d, before.districtGuess.trim());
    }
    // One specialist added by hand and one unknown short line left in the message: their other name.
    final added = after.specIds.where((id) => !before.specIds.contains(id)).toList();
    final unknown = [
      for (final l in before.notes.split(' • '))
        if (l.trim().isNotEmpty &&
            !RegExp(r'\d').hasMatch(l) &&
            l.trim().split(RegExp(r'\s+')).length <= 2 &&
            !nationalities.any((n) => sameNationality(n, l.trim())) &&
            !RegExp('مختص|معالج|مدلك|امراه|رجل|بنت').hasMatch(norm(l)))
          l.trim(),
    ];
    if (added.length == 1 && unknown.length == 1) {
      final x = specialist(added.single);
      if (x != null) alias(x, unknown.single.replaceFirst(RegExp(r'^(?:مع|المختصه|المختص)\s+'), ''));
    }
    // A service read from nothing, typed as one of the message's own lines: a new service.
    final svc = after.services.trim();
    if (before.services.trim().isEmpty && svc.isNotEmpty && before.notes.split(' • ').any((l) => l.trim() == svc)) {
      if (!services.any((x) => x.names.any((n) => norm(n) == norm(svc)))) {
        services.add(Service(id: newId(), name: svc));
        out.add('خدمة «$svc»');
      }
    }
    out.addAll(_learnFields(before, after));
    save(now: true);
    return out;
  }

  /// Keeps [p] as a draft ([id] updates that one).
  /// Keeps [p] as a draft (the one with [id] when there is one); returns its id.
  Future<String> saveDraft(ParsedOrder p, {String? id}) async {
    final old = id == null ? null : drafts.where((d) => d.id == id).firstOrNull;
    final key = old?.id ?? newId();
    if (old != null) {
      old.order = p;
    } else {
      drafts.insert(0, SavedDraft(id: key, at: DateTime.now(), order: p));
    }
    await save(now: true);
    return key;
  }

  Future<void> removeDraft(String id) {
    drafts.removeWhere((d) => d.id == id);
    return save(now: true);
  }

  /// The ready-made districts were added once (they aren't added again if removed).
  bool seeded = false;

  /// Adds Jeddah's districts the first time (with nothing of his own yet).
  Future<void> seedJeddah() async {
    fixDistricts();
    if (seeded || districts.isNotEmpty) return;
    seeded = true;
    importDistricts(await jeddahDistricts());
  }

  /// Corrections to the ready-made districts, each made once on this phone.
  Set<String> fixes = {};

  /// «الاصالة» («الأصيل»): its boundary joined with the one he drew around the stadium (2026-12-03).
  static const asalahBoundary =
      '21.77772,39.17196\n21.78172,39.16831\n21.78475,39.16392\n21.78681,39.15888\n21.78765,39.15454\n21.78779,39.15109\n21.78552,39.13473\n21.78194,39.13964\n21.7758,39.14559\n21.77093,39.14841\n21.7658,39.1499\n21.76881,39.15859\n21.75398,39.16144\n21.73837,39.15336\n21.73168,39.15773\n21.73938,39.18326\n21.77271,39.16983\n21.77416,39.17401';

  void fixDistricts() {
    if (fixes.contains('asalah-3')) return;
    fixes.addAll(['asalah-2', 'asalah-3']);
    final same = districts.where((x) => norm(x.name) == norm('الاصالة')).toList();
    if (same.isNotEmpty) {
      // «الاصالة» and «الأصالة» were two districts: keep one (the priced one first), the trips follow it.
      final d = same.firstWhere((x) => x.sorted, orElse: () => same.first);
      d.polyText = asalahBoundary;
      for (final x in same) {
        if (x == d) continue;
        for (final n in [...x.names, 'الأصيل']) {
          if (!d.names.any((m) => n == m)) d.aliases = [d.aliases.trim(), n].where((y) => y.isNotEmpty).join('، ');
        }
        for (final t in trips) {
          for (final dest in t.dests) {
            if (dest.districtId == x.id) dest.districtId = d.id;
          }
        }
        districts.remove(x);
      }
      if (!d.names.any((n) => norm(n) == norm('الأصيل'))) {
        d.aliases = [d.aliases.trim(), 'الأصيل'].where((x) => x.isNotEmpty).join('، ');
      }
    }
    save(now: true);
  }

  /// Adds the ready-made districts (name and boundary) that are not here yet;
  /// a district already here with no boundary takes its boundary. Returns how many were added.
  int importDistricts(List<dynamic> items) {
    var added = 0;
    for (final raw in items) {
      final j = Map<String, dynamic>.from(raw as Map);
      final name = '${j['name']}';
      final poly = [for (final p in (j['poly'] as List)) '${(p as List)[0]},${p[1]}'].join('\n');
      final here = districts.where((d) => norm(d.name) == norm(name)).firstOrNull;
      if (here != null) {
        if (here.polyText.trim().isEmpty) here.polyText = poly;
        continue;
      }
      districts.add(District(id: newId(), name: name, aliases: '${j['aliases'] ?? ''}', polyText: poly));
      added++;
    }
    save(now: true);
    return added;
  }

  /// When each specialist is picked up. With a session time: back from it,
  /// by the drive from them (past those after them) to the customer, rounded
  /// up to 5 and 5 more to be safe. With the time «by the drive»: on from
  /// [here]. Returns how many got a time.
  Future<int> setPickups(Trip t, {LatLng? here, DateTime? now, Future<int?> Function(List<LatLng>)? drive}) async {
    final at = now ?? DateTime.now();
    final go = drive ?? (pts) async => (await driveInfo(pts, googleKey: mapsKey))?.minutes;
    if (here != null) t.startLoc = here;
    final d = t.dests.where((x) => x.loc != null).firstOrNull;
    if (d == null) return 0;
    final session = d.eta ?? (d.byRoute ? null : parseClock(d.time, at));
    final withMe = carried(t);
    final locs = [for (final x in t.specs) withMe.contains(x.sid) ? null : pickLoc(x)];
    for (final x in t.specs) {
      if (withMe.contains(x.sid)) x.pickup = null;
    }
    var n = 0;
    for (var i = 0; i < t.specs.length; i++) {
      if (locs[i] == null) continue;
      if (session != null) {
        // On from them past the later stops (the stop on the way too) to the customer.
        final pts = [
          locs[i]!,
          for (var k = i + 1; k < locs.length; k++) ...[if (t.via != null && t.viaAt == k) t.via!, ?locs[k]],
          if (t.via != null && t.viaAt >= locs.length && t.viaAt > i) t.via!,
          d.loc!,
        ];
        final m = await go(pts);
        if (m == null) continue;
        t.specs[i].pickup = session.subtract(Duration(minutes: pickupLead(m)));
      } else {
        if (here == null) continue;
        final m = await go([here, for (var k = 0; k <= i; k++) ?locs[k]]);
        if (m == null) continue;
        final r = at.add(Duration(minutes: roundUp5(m)));
        t.specs[i].pickup = DateTime(r.year, r.month, r.day, r.hour, r.minute);
      }
      n++;
    }
    // When to leave the start to reach the first one on time.
    t.leaveAt = null;
    final first = [
      for (var i = 0; i < t.specs.length; i++)
        if (locs[i] != null && t.specs[i].pickup != null) i,
    ].firstOrNull;
    if (session != null && first != null) {
      final pts = [?t.startLoc, ...dropsFirst(t), locs[first]!];
      final m = pts.length >= 2 ? await go(pts) : null;
      t.leaveAt = t.specs[first].pickup!.subtract(Duration(minutes: roundUp5(m ?? 15)));
    }
    await save(now: true);
    return n;
  }

  /// The kilometres of [t] at «وصلت»: from where I set off past the
  /// specialists, then on to the customers. A leg that can't be measured
  /// keeps what it had. True when both legs were measured.
  Future<bool> measure(Trip t, {Future<Drive?> Function(List<LatLng>)? drive}) async {
    final go = drive ?? (pts) => driveInfo(pts, googleKey: mapsKey);
    final specs = [for (final x in t.specs) ?pickLoc(x)];
    final custs = [for (final d in t.dests) ?d.loc];
    var whole = specs.length == t.specs.length && custs.length == t.dests.length && t.startLoc != null;
    final toSpecs = [?t.startLoc, ...specs];
    if (toSpecs.length >= 2) {
      final d = await go(toSpecs);
      if (d != null) t.kmSpecs = d.km;
      whole &= d != null;
    } else {
      whole = false;
    }
    final last = specs.isNotEmpty ? specs.last : t.startLoc;
    final toCusts = [?last, ...custs];
    if (toCusts.length >= 2) {
      final d = await go(toCusts);
      if (d != null) t.kmCustomers = d.km;
      whole &= d != null;
    } else {
      whole = false;
    }
    t.kmPartial = !whole;
    await save(now: true);
    return whole;
  }

  /// Off in tests (no network there).
  static bool autoMeasure = true;
  static final _measureTried = <String>{};

  /// Trips whose distance is missing though their places are there (no
  /// network at «وصلت», the app closed too soon): measured again in the
  /// background, each once while the app is open.
  Future<void> measureMissing() async {
    if (!autoMeasure) return;
    for (final t in finished) {
      if (!lacksDistance(t) || _measureTried.contains(t.id)) continue;
      final placed =
          t.startLoc != null && t.specs.every((x) => pickLoc(x) != null) && t.dests.every((d) => d.loc != null);
      if (!placed) continue;
      _measureTried.add(t.id);
      try {
        await remeasure(t);
      } catch (_) {}
    }
  }

  /// No distance yet, or only part of it (a leg not measured, or a stop left
  /// out for want of its place).
  static bool lacksDistance(Trip t) => t.kmSpecs == 0 || t.kmCustomers == 0 || t.kmPartial;

  /// Measures again (after places were added by hand): the drives there, and
  /// the way back when the specialists were taken back. True when every leg was measured.
  Future<bool> remeasure(Trip t, {Future<Drive?> Function(List<LatLng>)? drive}) async {
    final whole = await measure(t, drive: drive);
    if (t.returned) {
      final pts = returnPoints(t);
      if (pts.length >= 2) {
        final go = drive ?? (p) => driveInfo(p, googleKey: mapsKey);
        t.kmReturn = (await go(pts))?.km ?? t.kmReturn;
        await save(now: true);
      }
    }
    return whole;
  }

  LatLng? returnOrigin(Trip t) => t.dests.where((d) => d.loc != null).lastOrNull?.loc;

  List<LatLng> returnStops(Trip t) {
    final homes = [for (final x in t.specs) ?backLoc(x)];
    return bestOrder(homes, (p) => p, origin: returnOrigin(t));
  }

  /// Return points for distance measurement, which requires a known start.
  List<LatLng> returnPoints(Trip t) {
    final from = returnOrigin(t);
    if (from == null) return const [];
    final stops = returnStops(t);
    return stops.isEmpty ? const [] : [from, ...stops];
  }

  /// «أرجع المختصين ثم المشوار التالي»: one route from this customer, past the
  /// homes of the specialists not going on to [next], then [next]'s pickups
  /// and customer (not one opened [byLink]). Those going on stay in the car.
  List<LatLng> returnThenNext(Trip t, Trip next) {
    final from = returnOrigin(t);
    final going = {for (final x in next.specs) x.sid};
    final homes = [
      for (final x in t.specs)
        if (!going.contains(x.sid)) ?backLoc(x),
    ];
    final ahead = _routePoints(next, inCar: {for (final x in t.specs) x.sid}, drops: false, links: false);
    return [?from, ...bestOrder(homes, (p) => p, origin: from), ...ahead];
  }

  /// «انتهت الجلسة»: the real length is kept; with [back] the drive taking the
  /// specialists home is counted too.
  Future<void> endSession(
    Trip t, {
    bool back = false,
    DateTime? at,
    Future<Drive?> Function(List<LatLng>)? drive,
  }) async {
    t.sessionEnd = at ?? DateTime.now();
    t.returned = back;
    await save(now: true);
    if (!back) return;
    final pts = returnPoints(t);
    if (pts.length < 2) return;
    final go = drive ?? (p) => driveInfo(p, googleKey: mapsKey);
    t.kmReturn = (await go(pts))?.km ?? 0;
    await save(now: true);
  }

  /// Corrects a session's times by hand (a «وصلت» or «انتهت الجلسة» pressed late or forgotten).
  /// [ends]: each specialist's own end, by id (null: the session's).
  Future<void> setSessionTimes(Trip t, DateTime start, DateTime? end, {Map<String, DateTime?>? ends}) async {
    t.doneAt = start;
    t.sessionEnd = end;
    if (ends != null) {
      for (final x in t.specs) {
        if (ends.containsKey(x.sid)) x.end = ends[x.sid];
      }
    }
    await save(now: true);
  }

  /// Customers served before with this phone, one per place (newest first).
  List<Dest> placesOf(String phone) {
    final p = normPhone(phone);
    if (p.length < 9) return const [];
    final out = <Dest>[];
    for (final t in trips.reversed) {
      for (final d in t.dests) {
        if (normPhone(d.phone) != p || (d.loc == null && d.address.isEmpty)) continue;
        final same = out.any(
          (o) =>
              (o.loc != null && d.loc != null && distanceKm(o.loc!, d.loc!) < 0.15) ||
              (o.loc == null && o.address == d.address),
        );
        if (!same) out.add(d);
      }
    }
    return out;
  }

  /// «Are you available at 10:00 pm?» with the service and its length.
  String availabilityMsg(ParsedOrder p, DateTime? at, {String sid = ''}) {
    final d = Dest(id: '', services: p.services, serviceIds: p.serviceIds, hours: p.hours);
    // With several services: only theirs when chosen already, else all of them.
    final mine = p.jobs.where((j) => j.sids.contains(sid)).toList();
    final jobs = p.jobs.length > 1 ? (mine.isEmpty ? p.jobs : mine) : const <Job>[];
    return [
      at == null ? 'Are you available now?' : 'Are you available at ${clockEn(at)}?',
      if (jobs.isEmpty)
        '${destEnglish(d, services)} (${lengthEn(p.hours, perPersonOf(p.serviceIds, services))})'
      else
        for (final j in jobs)
          if (j.name.trim().isNotEmpty)
            '${jobEnglish(j, services)} (${lengthEn(j.hours, jobPerPerson(j, services), people: j.people)})',
    ].join('\n');
  }

  /// When I'd pick [x] up for [p]: back from its time by the drive to the customer.
  Future<DateTime?> pickupFor(ParsedOrder p, Specialist x, {Future<Drive?> Function(List<LatLng>)? drive}) async {
    final session = p.byRoute ? null : parseClock(p.time, DateTime.now());
    if (session == null) return null;
    int minutes;
    if (x.loc != null && p.loc != null) {
      final go = drive ?? (pts) => driveInfo(pts, googleKey: mapsKey);
      minutes = (await go([x.loc!, p.loc!]))?.minutes ?? (distanceKm(x.loc!, p.loc!) * 1.4 / 40 * 60).ceil();
    } else {
      minutes = 20;
    }
    return session.subtract(Duration(minutes: pickupLead(minutes)));
  }

  /// Moves a pickup time by [minutes]. The first pickup of a trip moves the
  /// time to leave (and its «تحرّك» alert) with it.
  void shiftPickup(TripSpec sp, int minutes) {
    if (sp.pickup == null) return;
    final t = trips.where((t) => t.specs.contains(sp)).firstOrNull;
    final first = t?.specs
        .map((x) => x.pickup)
        .nonNulls
        .fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a);
    if (t?.leaveAt != null && first == sp.pickup) t!.leaveAt = t.leaveAt!.add(Duration(minutes: minutes));
    sp.pickup = sp.pickup!.add(Duration(minutes: minutes));
    save(now: true);
  }

  String specialistMsg(Trip t, TripSpec sp) => specialistMessage(t, sp, services);

  /// How many trips I took each specialist on: what I tend to choose.
  Map<String, int> get chosenCount {
    final n = <String, int>{};
    for (final t in trips) {
      for (final x in t.specs) {
        n[x.sid] = (n[x.sid] ?? 0) + 1;
      }
    }
    return n;
  }

  /// Specialists to offer for [p]: those named in the message ([first]) on
  /// top, then the asked nationality and gender, then the ones I choose most,
  /// then the nearest.
  List<Specialist> suggested(ParsedOrder p, {Set<String> first = const {}}) {
    final chosen = chosenCount;
    int score(Specialist x) =>
        (first.contains(x.id) ? 0 : 8) +
        // The centre's own (paid later) come after the others.
        (x.later && !first.contains(x.id) ? 4 : 0) +
        (p.nationality.isNotEmpty && sameNationality(x.nationality, p.nationality) ? 0 : 2) +
        (p.male != null && x.male != p.male ? 1 : 0);
    double far(Specialist x) => x.loc == null || p.loc == null ? 1e6 : distanceKm(x.loc!, p.loc!);
    return [
      for (final x in specialists)
        if (x.available || p.specIds.contains(x.id)) x,
    ]..sort((a, b) {
      var c = score(a).compareTo(score(b));
      if (c == 0) c = (chosen[b.id] ?? 0).compareTo(chosen[a.id] ?? 0);
      return c != 0 ? c : far(a).compareTo(far(b));
    });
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
      currentId = t.id;
      renumber();
    }
    final d = Dest(
      id: newId(),
      phone: p.phone,
      services: p.services,
      time: p.time,
      amount: p.amount,
      prepaid: p.prepaid,
      decor: p.decor,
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
      // One service is kept the simple way (its fields); several, one by one.
      jobs: keepJobs(p.jobs) ? [for (final j in p.jobs) j.copy()] : null,
    );
    d.syncJobs();
    t.dests.add(d);
    for (final id in p.specIds) {
      addSpecToTrip(t, id, save: false);
    }
    orderSpecs(t);
    lastDoneId = null;
    await save(now: true);
    return (p, d);
  }

  /// The trip before [t] on the same working day (the day runs 4 am to 4 am)
  /// that has a customer's place: [t] can set off from there.
  Trip? previousTrip(Trip t) {
    DateTime day(DateTime d) => freelanceWorkDay(d);
    final same = [
      for (final x in trips)
        if (x.id != t.id &&
            x.createdAt.isBefore(t.createdAt) &&
            day(x.createdAt) == day(t.createdAt) &&
            x.dests.any((d) => d.loc != null))
          x,
    ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return same.lastOrNull;
  }

  /// [t] sets off from [at] (called [name]): the specialists are put in order from there.
  void startFrom(Trip t, LatLng at, String name, {String fromTrip = '', bool dropsDone = false}) {
    t.startLoc = at;
    t.startName = name;
    t.fromTrip = fromTrip;
    t.dropsDone = dropsDone;
    orderSpecs(t, from: at, force: true);
    save(now: true);
  }

  /// The place for [t]'s stop on the way that makes the drive shortest.
  int bestViaAt(Trip t) {
    if (t.via == null) return 0;
    var best = t.specs.length;
    var bestKm = double.infinity;
    final keep = t.viaAt;
    for (var i = 0; i <= t.specs.length; i++) {
      t.viaAt = i;
      final pts = [?t.startLoc, ..._routePoints(t)];
      var km = 0.0;
      for (var k = 1; k < pts.length; k++) {
        km += distanceKm(pts[k - 1], pts[k]);
      }
      if (km < bestKm - 0.01) {
        bestKm = km;
        best = i;
      }
    }
    t.viaAt = keep;
    return best;
  }

  /// The last day [x] worked on a trip with me (null: never).
  DateTime? lastWorked(Specialist x) {
    DateTime? last;
    for (final t in trips) {
      if (!t.specs.any((y) => y.sid == x.id)) continue;
      final at = t.doneAt ?? t.createdAt;
      if (last == null || at.isAfter(last)) last = at;
    }
    return last;
  }

  /// Specialists of [t] already with me: from the trip it sets off after, or
  /// marked «معي»; they are not picked up.
  Set<String> carried(Trip t) {
    final mine = {
      for (final x in t.specs)
        if (x.withMe) x.sid,
    };
    final prev = t.fromTrip.isEmpty ? null : trip(t.fromTrip);
    if (prev == null) return mine;
    return {
      ...mine,
      ...{for (final x in prev.specs) x.sid}.intersection({for (final x in t.specs) x.sid}),
    };
  }

  /// [sp] is with me (or not any more): the route, the pickup times and an
  /// arrival worked out from the road follow.
  Future<void> setWithMe(Trip t, TripSpec sp, bool on) async {
    sp.withMe = on;
    if (on) sp.pickup = null;
    orderSpecs(t, from: t.startLoc);
    save(now: true);
    final due = t.dests.where((d) => d.byRoute && d.eta != null && d.loc != null).toList();
    if (due.isEmpty) return;
    final from = t.startLoc ?? await currentLocation();
    for (final d in due) {
      final m = (await driveInfo(drivePoints(t, d, from), googleKey: mapsKey))?.minutes;
      if (m != null) setEta(d, DateTime.now().add(Duration(minutes: roundUp5(m))));
    }
  }

  /// The last of [prev]'s specialists not on [t] to be taken home, going
  /// from [prev]'s customer: [t] can set off from that home.
  (TripSpec, LatLng)? lastDrop(Trip t, Trip prev) {
    final mine = {for (final x in t.specs) x.sid};
    final from = prev.dests.where((d) => d.loc != null).lastOrNull?.loc;
    final homes = [
      for (final x in prev.specs)
        if (!mine.contains(x.sid) && backLoc(x) != null) (x, backLoc(x)!),
    ];
    if (homes.isEmpty) return null;
    return bestOrder(homes, (h) => h.$2, origin: from).last;
  }

  /// The previous trip's specialists who are not on [t]: taken home first.
  List<LatLng> dropsFirst(Trip t) {
    final prev = t.fromTrip.isEmpty || t.dropsDone ? null : trip(t.fromTrip);
    if (prev == null) return const [];
    final mine = {for (final x in t.specs) x.sid};
    final homes = [
      for (final x in prev.specs)
        if (!mine.contains(x.sid)) ?backLoc(x),
    ];
    return bestOrder(homes, (p) => p, origin: t.startLoc);
  }

  /// Trips are numbered from 1 each working day (4 am to 4 am), in the order
  /// they were made; a trip deleted moves those after it up.
  void renumber() {
    final byWeek = <DateTime, int>{};
    for (final t in [...trips]..sort((a, b) => a.createdAt.compareTo(b.createdAt))) {
      final w = freelanceWorkDay(t.createdAt);
      t.no = byWeek[w] = (byWeek[w] ?? 0) + 1;
    }
  }

  /// A customer of [t] back as «هذا ما فهمته», to look over again.
  ParsedOrder orderOf(Trip t, Dest d) {
    final mine = {for (final j in d.jobs) ...j.sids};
    return ParsedOrder()
      ..phone = d.phone
      ..services = d.services
      ..amount = d.amount
      ..prepaid = d.prepaid
      ..decor = d.decor
      ..old = d.old
      ..time = d.time
      ..districtId = d.districtId
      ..districtGuess = d.districtGuess
      ..address = d.address
      ..notes = d.notes
      ..locRaw = d.locRaw
      ..loc = d.loc
      ..serviceIds = [...d.serviceIds]
      ..hours = d.hours
      ..byRoute = d.byRoute
      ..jobs = d.jobs.isNotEmpty ? [for (final j in d.jobs) j.copy()] : []
      ..specIds = [
        for (final x in t.specs)
          if (t.dests.length == 1 || mine.contains(x.sid)) x.sid,
      ];
  }

  /// [p] looked over again: [d] takes it, and the specialists follow.
  Future<void> applyOrder(Trip t, Dest d, ParsedOrder p) async {
    final placeMoved = d.loc != p.loc;
    d
      ..phone = p.phone
      ..services = p.services
      ..amount = p.amount
      ..prepaid = p.prepaid
      ..decor = p.decor
      ..old = p.old
      ..districtGuess = p.districtGuess
      ..address = p.address
      ..notes = p.notes
      ..locRaw = p.locRaw
      ..loc = p.loc
      ..serviceIds = [...p.serviceIds]
      ..hours = p.hours
      ..byRoute = p.byRoute
      ..jobs = keepJobs(p.jobs) ? [for (final j in p.jobs) j.copy()] : [];
    if (d.time != p.time) {
      d.time = p.time;
      d.eta = null;
    }
    if (d.districtId != p.districtId) {
      d.districtId = p.districtId;
      final x = district(p.districtId);
      d.fee = x == null ? 0 : districtPrice(x);
    }
    d.syncJobs();
    // With one customer the trip's specialists are those ticked.
    if (t.dests.length == 1) t.specs.removeWhere((x) => !p.specIds.contains(x.sid));
    for (final id in p.specIds) {
      addSpecToTrip(t, id, save: false);
    }
    for (final x in t.specs) {
      final sp = specialist(x.sid);
      if (sp != null) {
        x.amount = specAmount(t, sp);
        x.cash = specCash(t, sp);
      }
    }
    if (placeMoved) orderSpecs(t);
    await save(now: true);
  }

  /// The registered services named in [text].
  List<String> serviceIdsIn(String text) {
    final t = norm(text);
    return [
      for (final x in services)
        if (x.names.any((n) => norm(n).isNotEmpty && t.contains(norm(n)))) x.id,
    ];
  }

  /// Another specialist taken by hand: a customer's one service stays with those
  /// already there, and the newcomer is given a service in the customer's box.
  void addAnotherSpec(Trip t, String sid) {
    if (t.specs.isNotEmpty) {
      for (final d in t.dests) {
        if (d.jobs.isNotEmpty) continue;
        d.jobs = [
          Job(
            name: d.services,
            en: d.servicesEn,
            serviceIds: [...d.serviceIds],
            hours: d.hours,
            sids: [for (final x in t.specs) x.sid],
          ),
        ];
      }
    }
    addSpecToTrip(t, sid);
  }

  void addSpecToTrip(Trip t, String sid, {bool save = true}) {
    if (t.specs.any((s) => s.sid == sid)) return;
    final s = specialist(sid);
    if (s == null) return;
    // Their preset: paid now or later, and the price of the trip's services they give.
    t.specs.add(
      TripSpec(sid: sid, name: s.name, male: s.male, amount: specAmount(t, s), paidNow: !s.later, cash: specCash(t, s)),
    );
    orderSpecs(t);
    if (save) this.save(now: true);
  }

  /// Each specialist given services they don't give, with those services (one
  /// whose services aren't set yet is not judged).
  List<({Specialist sp, List<Service> no})> unskilledOf(
    Iterable<({List<String> sids, List<String> serviceIds})> asked,
  ) {
    final out = <({Specialist sp, List<Service> no})>[];
    for (final a in asked) {
      for (final sid in a.sids) {
        final sp = specialist(sid);
        if (sp == null || sp.prices.isEmpty) continue;
        final no = [
          for (final id in a.serviceIds)
            if (!sp.prices.containsKey(id)) ?services.where((x) => x.id == id).firstOrNull,
        ];
        if (no.isEmpty) continue;
        final i = out.indexWhere((x) => x.sp == sp);
        if (i < 0) {
          out.add((sp: sp, no: no));
        } else {
          out[i].no.addAll(no.where((v) => !out[i].no.contains(v)));
        }
      }
    }
    return out;
  }

  /// «سارة غير مختصة في مساج».
  static String unskilledLine(({Specialist sp, List<Service> no}) x) =>
      '${x.sp.name} ${x.sp.male ? 'غير مختص' : 'غير مختصة'} في ${[for (final v in x.no) v.name].join(' و')}';

  List<String> unskilled(Iterable<({List<String> sids, List<String> serviceIds})> asked) => [
    for (final x in unskilledOf(asked)) unskilledLine(x),
  ];

  /// «يعرفها»: [services] become ones [sp] gives, at their category's price.
  void teach(Specialist sp, Iterable<Service> services) {
    for (final v in services) {
      sp.prices[v.id] = pricesOf(sp)[v.id] ?? sp.fee;
    }
    save(now: true);
  }

  /// Who is given what in [t]: by each service, or all of them for all.
  List<({List<String> sids, List<String> serviceIds})> tripAsked(Trip t) => [
    for (final d in t.dests)
      if (d.jobs.isNotEmpty)
        for (final j in d.jobs) (sids: j.sids, serviceIds: j.serviceIds)
      else
        (sids: [for (final x in t.specs) x.sid], serviceIds: d.serviceIds),
  ];

  /// What looks wrong or missing in [t] before «وصلت» records it: one line each.
  List<String> tripIssues(Trip t) {
    final out = <String>[];
    final many = t.dests.length > 1;
    if (t.specs.isEmpty) out.add('لا يوجد مختص في المشوار.');
    final names = <String>{};
    for (final x in t.specs) {
      if (!names.add(x.sid)) out.add('${x.name} مكرر في المشوار.');
      final sp = specialist(x.sid);
      if (x.amount <= 0) {
        out.add('${x.name} بلا مبلغ.');
      } else if (sp != null) {
        final expected = specAmount(t, sp);
        if (expected > 0 && expected != x.amount) {
          out.add('مبلغ ${x.name} ${formatMoney(x.amount)}، والمسجل في إعداداته لهذه الخدمة ${formatMoney(expected)}.');
        } else if (expected == 0) {
          out.add('لا سعر مسجل لـ${x.name} في هذه الخدمة (المبلغ كُتب يدوياً).');
        }
      }
      if (sp == null) out.add('${x.name} غير مسجل في قائمة المختصين.');
    }
    for (var i = 0; i < t.dests.length; i++) {
      final d = t.dests[i];
      final who = many ? ' (العميل ${i + 1})' : '';
      if (d.amount <= 0 && !d.prepaid) out.add('سعر الجلسة غير مكتوب$who.');
      if (d.serviceIds.isEmpty && d.jobs.every((j) => j.serviceIds.isEmpty)) {
        out.add('الخدمة غير مسجلة في قائمة الخدمات$who.');
      }
      if (d.districtId.isEmpty) out.add('الحي غير محدد، فلا سعر للمندوب$who.');
      if (d.fee <= 0 && d.districtId.isNotEmpty) out.add('سعر المندوب صفر$who.');
      if (d.time.trim().isEmpty && d.eta == null) out.add('موعد الوصول غير محدد$who.');
      if (d.phone.trim().isEmpty) out.add('رقم جوال العميل غير موجود$who.');
      if (d.loc == null) out.add('موقع العميل غير محدد$who.');
      for (final j in d.jobs) {
        if (j.sids.isEmpty) out.add('خدمة «${j.name}» بلا مختص$who.');
      }
    }
    for (final x in unskilled(tripAsked(t))) {
      out.add('$x.');
    }
    final total = t.collected + t.transferred;
    if (total > 0 && t.allSpecs + t.fees > total) {
      out.add('المختصون والمندوب (${formatMoney(t.allSpecs + t.fees)}) أكثر من سعر الجلسة (${formatMoney(total)}).');
    }
    return out;
  }

  /// A specialist's amount on [t]: their price per hour for its services,
  /// with each half hour after the first hour (1.5 hours = 1.5 times).
  /// The part of [s]'s amount in [t] paid in cash though they are on salary
  /// (their [Specialist.cashParts], counted like the prices).
  int specCash(Trip t, Specialist s) {
    if (!s.later || s.cashParts.isEmpty) return 0;
    int part(List<String> ids) => ids.fold(0, (a, id) => a + (s.prices.containsKey(id) ? s.cashParts[id] ?? 0 : 0));
    final mine = [
      for (final d in t.dests)
        for (final j in d.jobs)
          if (j.sids.contains(s.id)) j,
    ];
    if (mine.isNotEmpty) {
      return mine.fold(
        0,
        (a, j) =>
            a +
            (part(j.serviceIds) * (jobPerPerson(j, services) ? (j.people < 1 ? 1 : j.people) : specUnits(j.hours)))
                .round(),
      );
    }
    final plain = t.dests.where((d) => d.jobs.isEmpty).toList();
    if (plain.isEmpty) return 0;
    final units = plain.fold<double>(1, (a, d) => specUnits(d.hours) > a ? specUnits(d.hours) : a);
    return (part([for (final d in plain) ...d.serviceIds]) * units).round();
  }

  int specAmount(Trip t, Specialist s) {
    // With the services one by one: only those they give, each for its hours.
    final mine = [
      for (final d in t.dests)
        for (final j in d.jobs)
          if (j.sids.contains(s.id)) j,
    ];
    if (mine.isNotEmpty) {
      return mine.fold(
        0,
        (a, j) =>
            a +
            (s.amountFor(j.serviceIds, pricesOf(s)) *
                    (jobPerPerson(j, services) ? (j.people < 1 ? 1 : j.people) : specUnits(j.hours)))
                .round(),
      );
    }
    // Services given one by one, and none of them theirs: nothing for them there.
    final plain = t.dests.where((d) => d.jobs.isEmpty).toList();
    if (plain.isEmpty) return 0;
    final svc = [for (final d in plain) ...d.serviceIds];
    final units = plain.fold<double>(1, (a, d) => specUnits(d.hours) > a ? specUnits(d.hours) : a);
    return (s.amountFor(svc, pricesOf(s)) * units).round();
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
  List<LatLng> drivePoints(Trip t, Dest d, LatLng? from) {
    final withMe = carried(t);
    return [
      ?from,
      for (final x in t.specs)
        if (!withMe.contains(x.sid)) ?pickLoc(x),
      ?d.loc,
    ];
  }

  /// After a change to [d]'s services: its summary, length and the specialists' amounts follow.
  void jobsChanged(Trip t, Dest d) {
    d.syncJobs();
    for (final x in t.specs) {
      final sp = specialist(x.sid);
      if (sp != null) {
        x.amount = specAmount(t, sp);
        x.cash = specCash(t, sp);
      }
    }
    save(now: true);
  }

  /// [x] is replaced by [sid] in [t]: the newcomer takes their services, with
  /// their own price and way of payment; the pickup is worked out again.
  void replaceSpecInTrip(Trip t, TripSpec x, String sid) {
    final s = specialist(sid);
    final i = t.specs.indexOf(x);
    if (s == null || i < 0 || t.specs.any((y) => y.sid == sid)) return;
    for (final d in t.dests) {
      for (final j in d.jobs) {
        final k = j.sids.indexOf(x.sid);
        if (k >= 0) j.sids[k] = sid;
      }
      d.syncJobs();
    }
    t.specs[i] = TripSpec(
      sid: sid,
      name: s.name,
      male: s.male,
      amount: specAmount(t, s),
      paidNow: !s.later,
      cash: specCash(t, s),
    );
    orderSpecs(t);
    save(now: true);
  }

  /// [sid] leaves [t]: off its services too.
  void removeSpecFromTrip(Trip t, TripSpec x) {
    t.specs.remove(x);
    for (final d in t.dests) {
      for (final j in d.jobs) {
        j.sids.remove(x.sid);
      }
      d.syncJobs();
    }
    save(now: true);
  }

  /// A new length for [d]: the specialists' amounts follow.
  void setHours(Trip t, Dest d, double hours) {
    d.hours = hours;
    for (final x in t.specs) {
      final sp = specialist(x.sid);
      if (sp != null) {
        x.amount = specAmount(t, sp);
        x.cash = specCash(t, sp);
      }
    }
    save(now: true);
  }

  void setSmartModel(String id) {
    smartModel = id;
    save(now: true);
  }

  /// The model fills what the rules missed in [p] (read from [text]); the
  /// names of what it filled, or null when it could not answer.
  Future<List<String>?> smartFill(ParsedOrder p, String text) async {
    final m = smartModelById(smartModel);
    final engine = smartEngine ?? (m == null ? null : GemmaEngine(m));
    if (engine == null) return null;
    final j = smartJson(await engine.ask(smartSystem, smartPrompt(text, examples: examplesFor(text))));
    if (j == null) return null;
    return applySmart(p, j, specialists: specialists, services: services, districts: districts);
  }

  void setMapsKey(String k) {
    mapsKey = k.trim();
    save();
  }

  void setRates(TripRates r) {
    final hadBonus = rates.bonus > 0;
    rates = r;
    // The open trip takes the new prices too (a trip he took the fixed extra off stays without it).
    for (final t in openTrips) {
      t.rates = hadBonus && t.rates.bonus == 0 ? _noBonus(r) : r;
    }
    save();
  }

  static TripRates _noBonus(TripRates r) => TripRates(extraHour: r.extraHour, extraSpec: r.extraSpec);

  /// The fixed extra on [t] or off it (it is on every trip unless taken off).
  void setTripBonus(Trip t, bool on) {
    final r = t.rates;
    t.rates = on ? TripRates(extraHour: r.extraHour, extraSpec: r.extraSpec, bonus: rates.bonus) : _noBonus(r);
    save();
    notifyListeners();
  }

  /// Sessions of the finished trips in the freelance week of [t], before it.
  /// What the week's trips that arrived before [moment] left for the weekly party.
  int weekTotalBefore(DateTime moment, DateTime Function(DateTime) weekOf) {
    final w = weekOf(moment);
    var total = 0;
    for (final x in trips) {
      final arrived = x.doneAt ?? x.createdAt;
      if (x.done && weekOf(arrived) == w && arrived.isBefore(moment)) total += x.remaining;
    }
    return total;
  }

  int weekBefore(Trip t, DateTime Function(DateTime) weekOf, {DateTime? at}) {
    final moment = at ?? t.doneAt ?? DateTime.now();
    final w = weekOf(moment);
    final position = trips.indexOf(t);
    var total = 0;
    for (var i = 0; i < trips.length; i++) {
      final x = trips[i], arrived = trips[i].doneAt ?? trips[i].createdAt;
      if (!x.done || x.id == t.id || weekOf(arrived) != w) continue;
      if (arrived.isBefore(moment) || (arrived == moment && (!t.done || i < position))) total += x.remaining;
    }
    return total;
  }

  /// Copies [from]'s prices and way of payment to [to].
  /// Puts the services' sections in [order]; services with no section stay last.
  void orderSections(List<String> order) {
    int rank(Service x) {
      final i = order.indexOf(x.category.trim());
      return i < 0 ? order.length : i;
    }

    final sorted = [for (final (i, x) in services.indexed) (i, x)]
      ..sort((a, b) => rank(a.$2) != rank(b.$2) ? rank(a.$2).compareTo(rank(b.$2)) : a.$1.compareTo(b.$1));
    services
      ..clear()
      ..addAll([for (final x in sorted) x.$2]);
    save(now: true);
  }

  /// Renames a section; into an existing one, the two become one.
  void renameSection(String from, String to) {
    final order = {
      for (final x in services)
        if (x.category.trim().isNotEmpty) x.category.trim(),
    }.toList();
    for (final x in services) {
      if (x.category.trim() == from) x.category = to;
    }
    orderSections({for (final k in order) k == from ? to : k}.toList());
  }

  /// With [pricesOnly], only the prices of the services each already gives change.
  void copyPrices(Specialist from, Iterable<Specialist> to, {bool pricesOnly = false}) {
    for (final x in to) {
      if (pricesOnly) {
        for (final k in x.prices.keys.toList()) {
          if (!from.prices.containsKey(k)) continue;
          x.prices[k] = from.prices[k]!;
          from.own.contains(k) ? x.own.add(k) : x.own.remove(k);
        }
        continue;
      }
      x.prices = {...from.prices};
      x.own = {...from.own};
      x.later = from.later;
      x.fee = from.fee;
    }
    save(now: true);
  }

  /// Sets a customer's location and, if no district is set, finds it.
  void setDestLoc(Dest d, LatLng? loc) {
    d.loc = loc;
    if (loc != null && d.districtId.isEmpty) {
      final x = districtOfPlace(loc, expandedLinks[findUrl(d.locRaw)] ?? d.locRaw, districts);
      if (x != null) {
        d.districtId = x.id;
        d.fee = districtPrice(x);
      }
    }
    save();
  }

  /// Where [x] is picked up on this trip: the other place if set, else their usual one.
  LatLng? pickLoc(TripSpec x) => x.from ?? specialist(x.sid)?.loc;

  /// Where [x] is taken back to: their usual place if asked, else where they were picked up.
  LatLng? backLoc(TripSpec x) => x.backUsual ? specialist(x.sid)?.loc ?? x.from : pickLoc(x);

  /// [x] is at [p] this time (null: back to their usual place); remembered for next time.
  void setSpecPlace(TripSpec x, OtherPlace? p) {
    x.from = p?.loc;
    if (p == null) x.backUsual = false;
    if (p != null) specialist(x.sid)?.rememberPlace(p);
    save(now: true);
  }

  /// Every nationality: the ordered ones first, then the others written for a specialist.
  List<String> get natList {
    final out = [...natOrder];
    for (final x in specialists) {
      final n = x.nationality.trim();
      if (n.isNotEmpty && !out.any((o) => sameNationality(o, n))) out.add(n);
    }
    return out;
  }

  void setNatOrder(List<String> order, {List<String>? keys, bool? free, bool? men}) {
    natOrder = [...order];
    if (keys != null) sortKeys = [...keys];
    if (free != null) freeFirst = free;
    if (men != null) menFirst = men;
    save(now: true);
  }

  /// The specialists in his usual order: paid on the spot before salaried,
  /// men before women, then by nationality as ordered, then by name.
  List<Specialist> get specialistsInOrder {
    final nats = natList;
    int nat(Specialist x) {
      final i = nats.indexWhere((n) => sameNationality(n, x.nationality));
      return i < 0 ? nats.length : i;
    }

    int by(String k, Specialist a, Specialist b) => switch (k) {
      'pay' => ((a.later ? 1 : 0) - (b.later ? 1 : 0)) * (freeFirst ? 1 : -1),
      'gender' => ((a.male ? 0 : 1) - (b.male ? 0 : 1)) * (menFirst ? 1 : -1),
      'nat' => nat(a) - nat(b),
      _ => a.name.compareTo(b.name),
    };
    return [...specialists]..sort((a, b) {
      for (final k in sortKeys) {
        final c = by(k, a, b);
        if (c != 0) return c;
      }
      return 0;
    });
  }

  /// Specialists in the order that makes the shortest drive.
  /// Once changed by hand it stays, unless [force] (the order asked for again).
  void orderSpecs(Trip t, {LatLng? from, bool force = false}) {
    if (t.manualOrder && !force) return;
    if (force) t.manualOrder = false;
    from ??= t.startLoc;
    final withMe = carried(t);
    final here = t.specs.where((s) => withMe.contains(s.sid)).toList();
    final withLoc = t.specs.where((s) => !withMe.contains(s.sid) && pickLoc(s) != null).toList();
    final without = t.specs.where((s) => !here.contains(s) && !withLoc.contains(s)).toList();
    final target = t.dests.where((d) => d.loc != null).firstOrNull?.loc;
    final drops = dropsFirst(t);
    final start = drops.isNotEmpty ? drops.last : from;
    t.specs = [...here, ...bestOrder(withLoc, (s) => pickLoc(s)!, origin: start, target: target), ...without];
  }

  /// [inCar]: specialists already with me (from the trip before), not picked up.
  /// Without [links], customers opened [byLink] are left out.
  List<LatLng> _routePoints(Trip t, {Set<String> inCar = const {}, bool drops = true, bool links = true}) => [
    if (drops) ...dropsFirst(t),
    for (var i = 0; i < t.specs.length; i++) ...[
      if (t.via != null && t.viaAt == i) t.via!,
      if (!carried(t).contains(t.specs[i].sid) && !inCar.contains(t.specs[i].sid)) ?pickLoc(t.specs[i]),
    ],
    if (t.via != null && t.viaAt >= t.specs.length) t.via!,
    for (final d in t.dests)
      if (links || !byLink(d)) ?d.loc,
  ];

  (String url, List<String> missing) route(Trip t, {LatLng? from}) {
    final pts = <LatLng>[...dropsFirst(t)], miss = <String>[];
    final withMe = carried(t);
    for (var i = 0; i < t.specs.length; i++) {
      if (t.via != null && t.viaAt == i) pts.add(t.via!);
      if (withMe.contains(t.specs[i].sid)) continue;
      final l = pickLoc(t.specs[i]);
      l == null ? miss.add(t.specs[i].name) : pts.add(l);
    }
    if (t.via != null && t.viaAt >= t.specs.length) pts.add(t.via!);
    for (var i = 0; i < t.dests.length; i++) {
      final l = t.dests[i].loc;
      // Only approximate: its own link is opened instead (see [approxDests]).
      if (byLink(t.dests[i])) continue;
      l == null ? miss.add(t.dests.length > 1 ? 'العميل ${i + 1}' : 'العميل') : pts.add(l);
    }
    return (routeUrl(pts, origin: from?.approx == true ? null : from), miss);
  }

  /// [d]'s spot is only approximate (it can be km away) and their link is
  /// there: the link is opened, never the spot.
  bool byLink(Dest d) => d.loc != null && d.loc!.approx && findUrl(d.locRaw).isNotEmpty;

  /// What opens the way to [d] in Google Maps ('' when their place is unknown).
  String destUrl(Dest d) => d.loc == null || byLink(d) ? findUrl(d.locRaw) : routeUrl([d.loc!]);

  /// Customers whose spot is only approximate: the route stops before them,
  /// and their link is opened as it is, exactly as Maps shows it.
  List<Dest> approxDests(Trip t) => [
    for (final d in t.dests)
      if (byLink(d)) d,
  ];

  String customerMsg(Dest d) => customerMessage(customerTemplate, d, districtName(d), services: services);
  String customerMsgEn(Dest d) => customerMessageEn(customerTemplateEn, d, districtNameEn(d), services: services);

  /// The trips of a freelance [week] (arrived): how many, what they add
  /// before the fixed extra, and the fixed extra of each.
  ({int sessions, int total, int bonus, int withBonus}) weekTrips(DateTime week) {
    final list = [
      for (final t in finished)
        if (t.doneAt != null && freelanceWeekOf(freelanceWorkDay(t.doneAt!)) == week) t,
    ];
    final withBonus = list.where((t) => t.rates.bonus > 0).toList();
    return (
      sessions: list.length,
      total: list.fold(0, (a, t) => a + t.remaining),
      bonus: withBonus.isEmpty ? rates.bonus : withBonus.last.rates.bonus,
      withBonus: withBonus.length,
    );
  }

  /// A bank message of money coming in that is a trip's cash already recorded
  /// at «وصلت» into that account: the same amount, from 3 hours before arriving
  /// to 3 hours after (it may come before, at, or after the session).
  bool tripMoneyInBank(String smsId, int amount, DateTime at, {bool income = true}) {
    if (!income) return false;
    if (trips.any((t) => t.smsId == smsId)) return true;
    for (final t in finished) {
      if (t.smsId.isNotEmpty || t.accountId.isEmpty || t.doneAt == null) continue;
      // Cash split between two accounts: either part.
      final parts = [
        t.collected,
        t.collected + t.transferred,
        if (t.split > 0) ...[t.split, t.collected - t.split],
      ];
      if (!parts.contains(amount)) continue;
      if (at.difference(t.doneAt!).inMinutes.abs() > 180) continue;
      t.smsId = smsId;
      save();
      return true;
    }
    return false;
  }

  /// The customer's time of [t] (the first with a time), nearest to [around].
  static DateTime? dueOf(Trip t, DateTime around) {
    for (final d in t.dests) {
      if (d.eta != null) return d.eta;
      final at = d.byRoute ? null : clockNear(d.time, around);
      if (at != null) return at;
    }
    return null;
  }

  /// The specialists of [t] swapped by hand: the order stays as set.
  void swapSpecs(Trip t, int a, int b) {
    final x = t.specs[a];
    t.specs[a] = t.specs[b];
    t.specs[b] = x;
    t.manualOrder = true;
    save(now: true);
  }

  /// Marks the trip as arrived; [weekOf] gives the freelance week of a moment
  /// (the group message adds up this week's sessions).
  Future<void> finish(
    Trip t, {
    required DateTime Function(DateTime) weekOf,
    required String fin,
    required String accountId,
    String? payAccountId,
    int costs = 0,
    DateTime? at,
    bool keepSessionTimes = false,
  }) async {
    t.done = true;
    if (!keepSessionTimes || t.doneAt == null) {
      t.doneAt = at ?? DateTime.now();
      // A new arrival starts another session, including after reopening.
      if (t.sessionEnd != null) {
        t.sessionEnd = null;
        t.returned = false;
        t.kmReturn = 0;
      }
    }
    // The appointment may have been corrected while reopened: the arrival stays,
    // the lateness follows the corrected time.
    t.dueAt = dueOf(t, t.doneAt!);
    t.reopenedFrom = null;
    t.fin = fin;
    t.accountId = accountId;
    t.payAccountId = payAccountId;
    t.groupMsg = groupMessage(t);
    t.weekMsg = weekMessage(t, previous: weekBefore(t, weekOf) - costs);
    lastDoneId = t.id;
    if (currentId == t.id) currentId = null;
    await save(now: true);
  }

  /// Back to an open trip (its money records are removed first by the caller).
  /// Opens [t] again for editing. What it recorded ([Trip.fin], its fees) stays
  /// in the register until the edit is saved or the trip is deleted.
  Future<void> reopen(Trip t) async {
    t.keepBeforeEditing();
    t.done = false;
    t.groupMsg = '';
    t.weekMsg = '';
    if (lastDoneId == t.id) lastDoneId = null;
    currentId = t.id;
    await save(now: true);
  }

  /// «خروج بدون تعديل»: the reopened trip goes back to how it was (its records
  /// were never touched). Returns it, or null when there is no copy to go back to.
  Future<Trip?> cancelEdit(Trip t) async {
    final old = t.before;
    final i = trips.indexOf(t);
    if (old == null || i < 0) return null;
    trips[i] = old;
    if (currentId == t.id) currentId = null;
    await save(now: true);
    return old;
  }

  Future<void> deleteTrip(Trip t) async {
    trips.remove(t);
    renumber();
    if (lastDoneId == t.id) lastDoneId = null;
    await save(now: true);
  }

  Future<void> hideGroupMessage() {
    lastDoneId = null;
    return save(now: true);
  }
}

/// An order kept to be finished later.
class SavedDraft {
  final String id;
  final DateTime at;
  ParsedOrder order;
  SavedDraft({required this.id, required this.at, required this.order});

  Map<String, dynamic> toJson() => {'id': id, 'at': at.toIso8601String(), 'order': order.toJson()};

  factory SavedDraft.fromJson(Map<String, dynamic> j) => SavedDraft(
    id: j['id'] as String,
    at: DateTime.tryParse('${j['at']}') ?? DateTime.now(),
    order: ParsedOrder.fromJson(Map<String, dynamic>.from((j['order'] as Map?) ?? const {})),
  );
}

/// «Az Zomorod Dist.» → «Az Zomorod», by each Arabic name and alias.
Map<String, String> readyDistrictEnglish(List<dynamic> list) {
  final out = <String, String>{};
  for (final e in list.cast<Map>()) {
    final en = '${e['en'] ?? ''}'.replaceAll(RegExp(r'\s*Dist\.?$'), '').trim();
    if (en.isEmpty) continue;
    for (final n in ['${e['name'] ?? ''}', ...'${e['aliases'] ?? ''}'.split(RegExp('[,،]'))]) {
      if (n.trim().isNotEmpty) out[norm(n)] = en;
    }
  }
  return out;
}

/// The ready-made districts of Jeddah with their boundaries.
Future<List<dynamic>> jeddahDistricts() async =>
    jsonDecode(await rootBundle.loadString('assets/jeddah_districts.json')) as List<dynamic>;
