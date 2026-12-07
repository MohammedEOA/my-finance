import 'dart:math' as math;

import 'models.dart';
import 'text.dart';
import 'geo.dart';

/// What was read from one order message.
class ParsedOrder {
  String phone = '';
  String services = '';
  int amount = 0; // halalas
  bool prepaid = false;

  /// Decorating and setting up asked for (ديكور / تزيين / زينة).
  bool decor = false;

  /// Services split between specialists for one person, one after the other.
  bool onePerson = false;
  bool old = false;
  String time = '';

  /// The learnt words that read this order (not kept).
  final rulesUsed = <String>[];
  String districtId = '';
  String districtGuess = '';
  String address = '';
  String notes = '';
  String locRaw = '';
  LatLng? loc;
  List<String> specIds = [];

  /// Registered services named in the message.
  List<String> serviceIds = [];

  /// Length of the session in hours (0 = not said).
  double hours = 0;

  /// «حسب مسافة الطريق»: the time is worked out from the drive.
  bool byRoute = false;

  /// A nationality asked for (one written for a specialist), and a gender if said.
  String nationality = '';
  bool? male;

  /// Its services one by one, each with its specialists and hours.
  List<Job> jobs = [];

  /// The message and location as pasted (a draft goes back to them).
  String raw = '';
  String rawLoc = '';

  ParsedOrder();

  /// Kept as a draft until it is finished.
  Map<String, dynamic> toJson() => {
    'phone': phone,
    'services': services,
    'amount': amount,
    'prepaid': prepaid,
    'decor': decor,
    if (onePerson) 'onePerson': true,
    'old': old,
    'time': time,
    'districtId': districtId,
    'districtGuess': districtGuess,
    'address': address,
    'notes': notes,
    'locRaw': locRaw,
    'loc': loc?.toJson(),
    'specIds': specIds,
    'serviceIds': serviceIds,
    'hours': hours,
    'byRoute': byRoute,
    'nationality': nationality,
    'male': male,
    'jobs': [for (final x in jobs) x.toJson()],
    'raw': raw,
    'rawLoc': rawLoc,
  };

  factory ParsedOrder.fromJson(Map<String, dynamic> j) {
    String str(String k) => (j[k] ?? '') as String;
    return ParsedOrder()
      ..phone = str('phone')
      ..services = str('services')
      ..amount = (j['amount'] as num?)?.toInt() ?? 0
      ..prepaid = j['prepaid'] == true
      ..decor = j['decor'] == true
      ..onePerson = j['onePerson'] == true
      ..old = j['old'] == true
      ..time = str('time')
      ..districtId = str('districtId')
      ..districtGuess = str('districtGuess')
      ..address = str('address')
      ..notes = str('notes')
      ..locRaw = str('locRaw')
      ..loc = LatLng.fromJson(j['loc'])
      ..specIds = [for (final x in (j['specIds'] as List? ?? const [])) '$x']
      ..serviceIds = [for (final x in (j['serviceIds'] as List? ?? const [])) '$x']
      ..hours = (j['hours'] as num?)?.toDouble() ?? 0
      ..byRoute = j['byRoute'] == true
      ..nationality = str('nationality')
      ..male = j['male'] as bool?
      ..jobs = jobsFromJson(j['jobs'])
      ..raw = str('raw')
      ..rawLoc = str('rawLoc');
  }

  /// The fields found, for the message shown after reading.
  List<String> get found => [
    if (phone.isNotEmpty) 'الجوال',
    if (amount > 0) 'المبلغ',
    if (time.isNotEmpty) 'الوقت',
    if (services.isNotEmpty) 'الخدمة',
    if (specIds.isNotEmpty) '${specIds.length} مختص',
    if (loc != null) 'الموقع',
    if (decor) 'الديكور',
  ];
}

/// Arabic text made comparable: no diacritics, one form of alef/ta marbuta/ya.
String norm(String s) =>
    westernDigits(s)
        .replaceAll(RegExp('[ً-ْـٰ]'), '')
        .replaceAll(RegExp('[أإآٱ]'), 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll('ؤ', 'و')
        .replaceAll('ئ', 'ي')
        .toLowerCase();

const _letters = r'ء-يa-z0-9';

/// A name as a whole word, allowing a leading و / ل / ب ("ونورة").
RegExp nameRe(String name) {
  final e = RegExp.escape(norm(name).trim()).replaceAll(RegExp(r'\s+'), r'\s+');
  return RegExp('(?:^|[^$_letters])(?:و|ل|ب|ال)?$e(?![$_letters])');
}

/// 05xxxxxxxx / 5xxxxxxxx / 00966… → 9665xxxxxxxx (what wa.me expects).
String normPhone(String p) {
  var d = westernDigits(p).replaceAll(RegExp(r'[^\d]'), '');
  if (d.startsWith('00')) d = d.substring(2);
  if (d.startsWith('05') && d.length == 10) return '966${d.substring(1)}';
  if (d.startsWith('5') && d.length == 9) return '966$d';
  return d;
}

/// A number to dial: Saudi mobiles as 05…, others as written (digits and +).
String telNumber(String p) {
  final d = normPhone(p);
  if (d.startsWith('9665') && d.length == 12) return '0${d.substring(3)}';
  return westernDigits(p).replaceAll(RegExp(r'[^\d+]'), '');
}

const _serviceWords = [
  'مساج',
  'بدكير',
  'باديكير',
  'منكير',
  'مناكير',
  'حمام',
  'مغربي',
  'تنظيف',
  'بشره',
  'شمع',
  'سنفره',
  'حجامه',
  'ساونا',
  'جاكوزي',
  'استرخائي',
  'علاجي',
  'تدليك',
  'اظافر',
  'صبغه',
  'حناء',
  'رفلكسولوجي',
  'سكراب',
  'ماسك',
  'كيراتين',
  'بروتين',
  'سشوار',
  'مكياج',
  'رموش',
  'حواجب',
  'واكس',
];

final _addressRe = RegExp('دور|شقه|شقة|عماره|عمارة|فيلا|منزل|بيت|مبنى|مبني|بوابه|بوابة|مدخل|طابق');

/// Reads an order message (formats vary) and a separate location text.
ParsedOrder parseOrder(
  String text,
  String locText, {
  List<Specialist> specialists = const [],
  List<Service> services = const [],
  List<District> districts = const [],
  List<LabelRule> rules = const [],
  DateTime? now,
}) {
  final r = ParsedOrder();
  final lines = text.split(RegExp(r'\n+')).map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
  final nl = lines.map(norm).toList();
  final used = List.filled(lines.length, false);
  final all = norm(text);

  /// A word learnt from my corrections for [field]: the number after it (and the line it is on).
  (String, String?, int)? learnt(String field) {
    for (final x in rules) {
      final label = norm(x.label).trim();
      if (!x.on || x.field != field || label.isEmpty) continue;
      final re = RegExp('(?:^|\\s)${RegExp.escape(label)}\\s*[:=\\-]?\\s*(\\d{1,5}(?:[:.]\\d{1,2})?)\\s*([ء-ي]+)?');
      for (var i = 0; i < nl.length; i++) {
        final m = re.firstMatch(westernDigits(nl[i]));
        if (m == null) continue;
        r.rulesUsed.add(x.id);
        used[i] = true;
        return (m[1]!, m[2], i);
      }
    }
    return null;
  }

  // Phone
  for (var i = 0; i < lines.length; i++) {
    final t = westernDigits(lines[i]);
    final m =
        RegExp(r'(?:\+|00)?966[\s-]*5[\d\s*-]{8,14}').firstMatch(t) ??
        RegExp(r'(?:^|[^\d])(05[\d\s-]{8,11})').firstMatch(t);
    if (m == null) continue;
    final p = normPhone(m.groupCount >= 1 && m[1] != null ? m[1]! : m[0]!);
    if (p.length >= 11) {
      r.phone = p;
      if (t.replaceAll(RegExp(r'[\d\s+*-]'), '').length < 6) used[i] = true;
      break;
    }
  }

  // Location
  final url = findUrl(locText).isNotEmpty ? findUrl(locText) : findUrl(text);
  r.loc = parseLoc(locText) ?? parseLoc(url);
  r.locRaw = locText.trim().isNotEmpty ? locText.trim() : url;
  for (var i = 0; i < lines.length; i++) {
    if (lines[i].contains(RegExp(r'https?://'))) used[i] = true;
  }

  // Flags
  r.prepaid = RegExp('مدفوع|مسبق|تم الدفع|تم التحويل|محول|دفعت').hasMatch(all);
  r.decor = RegExp('ديكور|ديكوره|تزيين|تزين|زينه|زينة').hasMatch(all);
  r.old = RegExp(r'(زبونه|زبون|عميله|عميل)\s*قديم').hasMatch(all);

  // Amount: a number with ريال / ر.س / the riyal sign, else a bare number line.
  for (var i = 0; i < lines.length && r.amount == 0; i++) {
    final t = westernDigits(lines[i]).replaceAll(RegExp(r'(?:\+|00)?966[\d\s*-]+|05\d[\d\s-]{7,}'), '');
    final m =
        RegExp(r'(\d{2,5}(?:\.\d+)?)\s*(?:ريال|ريالا|ر\.?\s?س|sar|rs|⃁|﷼)', caseSensitive: false).firstMatch(t) ??
        // «المبلغ 350», «سعر الجلسة: 350», «الاجمالي 350», «التكلفه 350» (up to two words between).
        RegExp(
          r'(?:المبلغ|مبلغ|السعر|بمبلغ|سعر|الحساب|الاجمالي|اجمالي|المجموع|التكلفه|تكلفه|الكلفه|القيمه|قيمه|الدفع)'
          r'(?:\s+[ء-ي]+){0,2}\s*[:=\-]?\s*(\d{2,5})',
        ).firstMatch(norm(t));
    if (m != null) {
      r.amount = (double.parse(m[1]!) * 100).round();
      used[i] = true;
    }
  }
  if (r.amount == 0) {
    final x = learnt('amount');
    final v = x == null ? null : double.tryParse(x.$1.replaceAll(':', '.'));
    if (v != null) r.amount = (v * 100).round();
  }
  if (r.amount == 0) {
    for (var i = 0; i < lines.length; i++) {
      if (used[i]) continue;
      final t = westernDigits(lines[i]);
      if (RegExp('ساع|دور|شقه|شقة|عمار|فيلا').hasMatch(norm(t))) continue;
      final m = RegExp(r'^\s*(\d{2,5})(?!\s*[:.]\d)(?:\s|$|[^\d])').firstMatch(t);
      if (m != null && int.parse(m[1]!) >= 30) {
        r.amount = int.parse(m[1]!) * 100;
        used[i] = true;
        break;
      }
    }
  }

  // Time
  var afterLine = -1;
  const period = 'صباحا|صباح|مساء|مساءا|م|ص|عصرا|عصر|ظهرا|ظهر|الظهر|العصر|المغرب|العشاء|الليل|الفجر';
  for (var i = 0; i < lines.length; i++) {
    final n = nl[i];
    final m =
        RegExp(
          '(?:الساعه|ساعه|(?:زمن|وقت|موعد)\\s*(?:ال)?وصول|الموعد)\\s*:?\\s*(?:الساعه\\s*)?(\\d{1,2}(?:[:.]\\d{2})?)(?!\\d)\\s*($period)?(?![\\u0621-\\u064A])',
        ).firstMatch(n) ??
        RegExp(
          '(?:^|\\s)(\\d{1,2}(?:[:.]\\d{2})?)\\s*(صباحا|مساء|مساءا|عصرا|ظهرا|الظهر|العصر|المغرب|العشاء)(?![\\u0621-\\u064A])',
        ).firstMatch(n);
    if (m != null) {
      var p = m[2] ?? '';
      if (RegExp(r'^(صباح|صباحا|ص)$').hasMatch(p)) p = 'صباحاً';
      if (RegExp(r'^(مساء|مساءا|م)$').hasMatch(p)) p = 'مساءً';
      // A time with no part of the day («10:30», «الساعة 9») means the evening.
      if (p.isEmpty && (int.tryParse(m[1]!.split(RegExp('[:.]')).first) ?? 0) <= 12) p = 'مساءً';
      r.time = '${m[1]} $p'.trim();
      used[i] = true;
      break;
    }
    final bare = RegExp(r'(?:^|[^\d:])(\d{1,2}):(\d{2})(?![\d:])').firstMatch(n);
    if (bare != null && int.parse(bare[1]!) <= 12 && int.parse(bare[2]!) < 60) {
      r.time = '${bare[1]}:${bare[2]} مساءً';
      used[i] = true;
      break;
    }
    if (n.startsWith(RegExp(r'بعد\s')) || n.startsWith(RegExp('الان|حالا|فوري'))) {
      r.time = afterNow(lines[i], now ?? DateTime.now()) ?? lines[i];
      used[i] = true;
      if (r.time != lines[i]) afterLine = i;
      break;
    }
  }

  if (r.time.isEmpty) {
    final x = learnt('time');
    if (x != null) {
      final clock = x.$1.replaceAll('.', ':');
      final h = int.tryParse(clock.split(':').first) ?? 99;
      final word = x.$2 ?? '';
      final p = RegExp(r'^(صباح|صباحا|ص)$').hasMatch(word)
          ? 'صباحاً'
          : RegExp(r'^(مساء|مساءا|م)$').hasMatch(word) || h <= 12
          ? 'مساءً'
          : '';
      if (h <= 23) r.time = '$clock $p'.trim();
    }
  }

  // Length: «ساعتين», «ساعة ونص», «90 دقيقة», «1.5 ساعة» (not «الساعة 6»).
  // («بعد ساعة» is when, not how long.)
  r.hours = readHours(
    afterLine < 0
        ? all
        : [
            for (var i = 0; i < nl.length; i++)
              if (i != afterLine) nl[i],
          ].join('\n'),
  );
  if (r.hours == 0) {
    final x = learnt('hours');
    final v = x == null ? null : double.tryParse(x.$1.replaceAll(':', '.'));
    if (v != null && v > 0 && v <= 6) r.hours = v;
  }
  r.byRoute = byRouteRe.hasMatch(all);
  if (r.byRoute && r.time.isEmpty) r.time = 'حسب الطريق';
  // That line is the time: not an address or a note too.
  for (var i = 0; i < nl.length; i++) {
    if (byRouteRe.hasMatch(nl[i])) used[i] = true;
  }

  // Nationality and gender asked for.
  for (final x in specialists) {
    final n = x.nationality.trim();
    if (n.isEmpty || r.nationality.isNotEmpty) continue;
    final stem = nationalityStem(n);
    if (stem.length >= 3 &&
        RegExp('(?:^|[^$_letters])(?:ال)?$stem(?:يه|يات|يين|ي|ه)?(?![$_letters])').hasMatch(' $all ')) {
      r.nationality = n;
    }
  }
  if (RegExp('(?:مختص|معالج|مدلك)(?![$_letters])|(?:^|\\s)رجل(?![$_letters])').hasMatch(all)) r.male = true;
  if (RegExp('مختصه|معالجه|مدلكه|امراه|بنت|نسائي').hasMatch(all)) r.male = false;
  if (RegExp('رجالي').hasMatch(all)) r.male = true;

  // Specialists: longest names first so "أم خالد" wins over "خالد".
  final specs = List.of(specialists)..sort((a, b) => b.name.length.compareTo(a.name.length));
  for (final s in specs) {
    for (final name in s.names) {
      final re = nameRe(name);
      for (var i = 0; i < nl.length; i++) {
        if (re.hasMatch(' ${nl[i]} ')) {
          if (!r.specIds.contains(s.id)) r.specIds.add(s.id);
          if (!RegExp('مساج|ريال').hasMatch(nl[i])) used[i] = true;
        }
      }
    }
  }

  // Services: registered names, or common service words.
  final svc = <String>[], genderNotes = <String>[];
  for (var i = 0; i < lines.length; i++) {
    if (used[i] && !RegExp('مساج|بدكير|منكير').hasMatch(nl[i])) continue;
    final hits = services.where((s) => s.names.any((n) => nl[i].contains(norm(n))));
    for (final s in hits) {
      if (!r.serviceIds.contains(s.id)) r.serviceIds.add(s.id);
    }
    final reg = hits.isNotEmpty;
    final word = _serviceWords.any((w) => nl[i].contains(w));
    if (reg || word) {
      var line = lines[i].replaceAll(RegExp('[🌹🌸💅]'), '').replaceAll(_amountRe, ' ');
      // «رجالي / نسائي» is for the notes, not the service's name.
      for (final g in _genderRe.allMatches(line)) {
        genderNotes.add(g[0]!.trim());
      }
      line = line.replaceAll(_genderRe, ' ');
      // A registered service written another way («إسترخائي») takes its own name.
      for (final s in hits) {
        for (final n in s.names) {
          line = line.replaceAll(looseRe(n), s.name);
        }
      }
      line = line.replaceAll(RegExp(r'\s{2,}'), ' ').replaceAll(RegExp(r'^[\s\-–:،,]+|[\s\-–:،,]+$'), '');
      if (line.isNotEmpty) svc.add(line);
      used[i] = true;
    }
  }
  r.jobs = guessJobs(svc, r, services);
  for (final j in r.jobs) {
    j.name = withoutHours(j.name);
  }
  // «مساج لشخصين» above the details is only a title.
  r.services = (r.jobs.length > 1 ? r.jobs.map((j) => j.name) : svc.map(withoutHours)).join(' + ');

  // District: by name, else by where the location falls.
  final dm = RegExp(r'حي\s+([^\n،,.\-]+)').firstMatch(text);
  if (dm != null) r.districtGuess = dm[1]!.trim();
  for (final d in districts) {
    if (d.names.any((n) => nameRe(n).hasMatch(' $all '))) {
      r.districtId = d.id;
      break;
    }
  }
  if (r.districtId.isEmpty && r.loc != null) r.districtId = districtOfPlace(r.loc!, r.locRaw, districts)?.id ?? '';
  for (var i = 0; i < lines.length; i++) {
    if (!used[i] && r.districtGuess.isNotEmpty && lines[i].contains(RegExp(r'حي\s'))) used[i] = true;
  }

  // The rest: address lines, then notes.
  final addr = <String>[], notes = <String>[];
  for (var i = 0; i < lines.length; i++) {
    if (used[i]) continue;
    (_addressRe.hasMatch(lines[i]) ? addr : notes).add(lines[i]);
  }
  r.address = addr.join(' – ');
  r.notes = [...genderNotes, ...notes].join(' • ');
  return r;
}

/// An amount written with its currency («200 ⃁», «200 ريال»), kept out of a service's name.
final _amountRe = RegExp(
  r'[\d٠-٩]{2,5}(?:[.,][\d٠-٩]+)?\s*(?:ريالاً|ريالا|ريال|ر\.?\s?س|sar|⃁|﷼)',
  caseSensitive: false,
);

/// «رجالي», «نسائي» and the like.
final _genderRe = RegExp(r'(?:^|\s)(?:لل)?(?:رجالي|رجالى|نسائي|نسائى|رجال|نساء)(?=\s|$|[،,.])');

/// [name] matched however its alef, ta marbuta, ya and hamza are written.
RegExp looseRe(String name) {
  final b = StringBuffer();
  for (final ch in norm(name).split('')) {
    b.write(switch (ch) {
      'ا' => '[اأإآٱ]',
      'ه' => '[هة]',
      'ي' => '[يىئ]',
      'و' => '[وؤ]',
      ' ' => r'\s+',
      _ => RegExp.escape(ch),
    });
    b.write('[ً-ْـ]*');
  }
  return RegExp(b.toString(), caseSensitive: false);
}

/// «حسب مسافة الطريق»: the time follows the drive (on normalised text).
final byRouteRe = RegExp(r'حسب\s*(?:ال)?(?:مسافه|طريق|مشوار|وصول)|مسافه\s*الطريق');

/// «لشخصين», «لـ3 أشخاص»: a line that only says how many people.
final _forPeople = RegExp(r'ل\s*(?:ـ\s*)?(?:شخصين|\d+\s*(?:اشخاص|شخص)|(?:ثلاث|ثلاثه|اربع|اربعه)\s*اشخاص)');

/// The order's services one by one. Each line is one person (a number before
/// it is how many); «+» in a line is another service for the same person.
/// The specialists named are given in order, one per person; when it is not
/// clear who gives what it is a guess, put right on the review screen.
List<Job> guessJobs(List<String> lines, ParsedOrder p, List<Service> services) {
  var rows = [...lines];
  if (rows.length > 1) rows = rows.where((l) => !_forPeople.hasMatch(norm(l))).toList();
  if (rows.isEmpty) rows = [...lines];
  // Split one by one only when the message shows who gets what: a «لشخصين» title,
  // a count before a line, or one line for each specialist named.
  final shaped =
      rows.length < lines.length ||
      rows.any((l) => RegExp(r'^\s*[\d٠-٩]').hasMatch(l)) ||
      (rows.length > 1 && rows.length == p.specIds.length);
  if (!shaped) rows = [rows.join(' + ')];
  List<String> idsOf(String t) => [
    for (final s in services)
      if (s.names.any((n) => norm(t).contains(norm(n)))) s.id,
  ];
  Job job(String part, double lineHours) {
    final name = part.replaceFirst(RegExp(r'^[\d٠-٩]+\s*'), '').trim();
    final h = readHours(norm(part));
    return Job(name: name, serviceIds: idsOf(part), hours: h > 0 ? h : (lineHours > 0 ? lineHours : p.hours));
  }

  // One line, one service: everyone named gives it (two specialists for a couple's massage).
  if (rows.length == 1 && (!shaped || !rows.single.contains('+'))) {
    final j = job(rows.single, 0)
      ..name = rows.single.trim()
      ..serviceIds = p.serviceIds.isNotEmpty ? [...p.serviceIds] : idsOf(rows.single)
      ..sids = [...p.specIds];
    return [j];
  }
  final out = <Job>[];
  var next = 0;
  for (final line in rows) {
    final m = RegExp(r'^\s*([\d٠-٩]+)').firstMatch(line);
    final people = m == null ? 1 : (int.tryParse(westernDigits(m[1]!)) ?? 1).clamp(1, 6);
    final who = <String>[];
    for (var k = 0; k < people && next < p.specIds.length; k++) {
      who.add(p.specIds[next++]);
    }
    final lineHours = readHours(norm(line));
    for (final part in line.split('+')) {
      if (part.trim().isEmpty) continue;
      out.add(job(part, line.contains('+') ? 0 : lineHours)..sids = [...who]);
    }
  }
  return out;
}

/// «فلبينية» → «فلبين»: a nationality without its endings, to match its forms.
String nationalityStem(String n) {
  var x = norm(n).trim().replaceFirst(RegExp('^ال'), '');
  x = x.replaceFirst(RegExp(r'(يه|يات|يين|ي|ه)$'), '');
  return RegExp.escape(x);
}

bool sameNationality(String a, String b) =>
    a.trim().isNotEmpty && b.trim().isNotEmpty && nationalityStem(a) == nationalityStem(b);

District? districtAt(LatLng p, List<District> districts) {
  for (final d in districts) {
    final poly = d.polygon;
    if (poly.length >= 3 && inPolygon(p, poly)) return d;
  }
  return null;
}

/// The district of a place: the one it falls in, else the one whose name the
/// link's address carries («…، طيبة، جدة»), else the nearest border within 1.5 km
/// (the drawn borders leave small gaps).
District? districtOfPlace(LatLng p, String link, List<District> districts) {
  final inside = p.approx ? null : districtAt(p, districts);
  if (inside != null) return inside;
  var text = link;
  try {
    text = Uri.decodeFull(link.replaceAll('+', ' '));
  } catch (_) {}
  final place = RegExp(r'/place/([^/@]+)').firstMatch(text)?[1] ?? '';
  if (place.isNotEmpty) {
    final parts = place.split(RegExp('[،,]')).map((e) => norm(e.trim())).where((e) => e.isNotEmpty);
    for (final part in parts) {
      for (final d in districts) {
        if (d.names.any((n) => norm(n) == part || norm('حي $n') == part)) return d;
      }
    }
  }
  if (p.approx) return null;
  District? best;
  var bestKm = 1.5;
  for (final d in districts) {
    final poly = d.polygon;
    for (var i = 0; i < poly.length; i++) {
      final km = _segmentKm(p, poly[i], poly[(i + 1) % poly.length]);
      if (km < bestKm) {
        bestKm = km;
        best = d;
      }
    }
  }
  return best;
}

double _segmentKm(LatLng p, LatLng a, LatLng b) {
  final kx = 111.32 * math.cos(p.lat * math.pi / 180), ky = 110.57;
  final ax = (a.lng - p.lng) * kx, ay = (a.lat - p.lat) * ky;
  final bx = (b.lng - p.lng) * kx, by = (b.lat - p.lat) * ky;
  final dx = bx - ax, dy = by - ay;
  final len = dx * dx + dy * dy;
  final t = len == 0 ? 0.0 : (-(ax * dx + ay * dy) / len).clamp(0.0, 1.0);
  final x = ax + t * dx, y = ay + t * dy;
  return math.sqrt(x * x + y * y);
}

/// «بعد ساعة», «بعد ساعتين», «بعد نص ساعة», «بعد 40 دقيقة»: the clock time it
/// means from [now], rounded up to 5 minutes; null when it is not that.
String? afterNow(String text, DateTime now) {
  final t = norm(text).trim();
  if (!t.startsWith(RegExp(r'بعد\s'))) return null;
  final h = readHours(t);
  if (h <= 0) return null;
  final at = now.add(Duration(minutes: (h * 60).round()));
  final m = at.minute % 5 == 0 ? 0 : 5 - at.minute % 5;
  return clockText(DateTime(at.year, at.month, at.day, at.hour, at.minute).add(Duration(minutes: m)));
}

/// A service's name without its length («مساج تايلندي لمدة ساعة ونصف» → «مساج تايلندي»):
/// the length has its own box.
String withoutHours(String name) {
  const n = r'[\d٠-٩]+(?:[.,][\d٠-٩]+)?';
  final re = RegExp(
    '[(\\[]?\\s*(?:(?:ل|ب)?\\s*مد[ةه]\\s*)?'
    '(?:$n\\s*(?:ساع[ةه]|ساعات|دقيق[ةه]|دقايق|دقائق)|ساعتين|ساعتان|(?:نص|نصف)\\s*ساع[ةه]|(?<!ال)ساع[ةه])'
    '(?:\\s*و\\s*(?:نصف|نص|ربع))?\\s*[)\\]]?',
  );
  final out = name
      .replaceAll(re, ' ')
      .replaceAll(RegExp(r'\s{2,}'), ' ')
      .replaceAll(RegExp(r'\s*[-–:،,]\s*$'), '')
      .trim();
  return out.isEmpty ? name.trim() : out;
}

/// The length of a session named in [text] (normalised), in hours; 0 when none.
double readHours(String text) {
  const half = r'(\s*و\s*(?:نص|نصف))?';
  final two = RegExp('ساعتين$half').firstMatch(text);
  if (two != null) return two[1] == null ? 2 : 2.5;
  final n = RegExp('(?<![\\d:.])(\\d+(?:\\.\\d+)?)\\s*(?:ساعه|ساعات)$half').firstMatch(text);
  if (n != null) return double.parse(n[1]!) + (n[2] == null ? 0 : 0.5);
  final min = RegExp(r'(\d{2,3})\s*(?:دقيقه|دقايق|دقائق|د\b)').firstMatch(text);
  if (min != null) return int.parse(min[1]!) / 60;
  if (RegExp('(?:نص|نصف)\\s*ساعه').hasMatch(text)) return 0.5;
  final one = RegExp('(?<!ال)ساعه$half(?![ \\t]*\\d)').firstMatch(text);
  if (one != null) return one[1] == null ? 1 : 1.5;
  return 0;
}
