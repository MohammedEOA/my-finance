// The specialists' WhatsApp messages are in English: the service, its length
// and when they are picked up.
import 'messages.dart' show customerLines;
import 'models.dart';
import 'parser.dart' show norm;
import 'text.dart' show tripMoney, westernDigits;

/// Common service words and their English (longest first wins).
const serviceEnglish = <String, String>{
  'مساج علاجي': 'Therapeutic massage',
  'مساج استرخائي': 'Relaxing massage',
  'مساج سويدي': 'Swedish massage',
  'مساج تايلندي': 'Thai massage',
  'مساج بالاحجار': 'Hot stone massage',
  'مساج احجار': 'Hot stone massage',
  'احجار ساخنه': 'Hot stone massage',
  'مساج عميق': 'Deep tissue massage',
  'مساج رياضي': 'Sports massage',
  'مساج ظهر': 'Back massage',
  'مساج قدم': 'Foot massage',
  'مساج راس': 'Head massage',
  'مساج': 'Massage',
  'تدليك': 'Massage',
  'حمام مغربي': 'Moroccan bath',
  'حمام': 'Bath',
  'تنظيف بشره': 'Facial',
  'تنظيف': 'Facial',
  'بدكير': 'Pedicure',
  'باديكير': 'Pedicure',
  'منكير': 'Manicure',
  'مناكير': 'Manicure',
  'سنفره': 'Body scrub',
  'سكراب': 'Body scrub',
  'شمع': 'Waxing',
  'واكس': 'Waxing',
  'حجامه': 'Cupping',
  'رفلكسولوجي': 'Reflexology',
  'ساونا': 'Sauna',
  'جاكوزي': 'Jacuzzi',
  'ماسك': 'Mask',
  'اظافر': 'Nails',
  'صبغه': 'Hair dye',
  'حناء': 'Henna',
  'كيراتين': 'Keratin',
  'بروتين': 'Protein treatment',
  'سشوار': 'Blow-dry',
  'مكياج': 'Makeup',
  'رموش': 'Eyelashes',
  'حواجب': 'Eyebrows',
};

/// The English of Arabic service text by the words above ('' when none is known).
String autoEnglish(String text) {
  final n = norm(text);
  final keys = serviceEnglish.keys.toList()..sort((a, b) => b.length.compareTo(a.length));
  final hits = <(int, int, String)>[];
  for (final k in keys) {
    final key = norm(k);
    var from = 0;
    while (true) {
      final i = n.indexOf(key, from);
      if (i < 0) break;
      final end = i + key.length;
      if (!hits.any((h) => i < h.$2 && end > h.$1)) hits.add((i, end, serviceEnglish[k]!));
      from = end;
    }
  }
  hits.sort((a, b) => a.$1.compareTo(b.$1));
  final out = <String>[];
  for (final h in hits) {
    if (!out.contains(h.$3)) out.add(h.$3);
  }
  return out.join(' + ');
}

/// A registered service's English: as written in the settings, else translated.
String serviceEn(Service s) => s.en.trim().isNotEmpty ? s.en.trim() : autoEnglish(s.name);

/// The English of a customer's service: as corrected on the trip, else the
/// registered services', else translated from the message.
String destEnglish(Dest d, List<Service> services) {
  if (d.servicesEn.trim().isNotEmpty) return d.servicesEn.trim();
  final reg = [
    for (final id in d.serviceIds)
      for (final s in services)
        if (s.id == id && serviceEn(s).isNotEmpty) serviceEn(s),
  ];
  if (reg.isNotEmpty) return reg.toSet().join(' + ');
  final auto = autoEnglish(d.services);
  return auto.isEmpty ? d.services : auto;
}

/// One service's English: as corrected, else the registered service's, else translated.
String jobEnglish(Job j, List<Service> services) {
  if (j.en.trim().isNotEmpty) return j.en.trim();
  final reg = [
    for (final id in j.serviceIds)
      for (final s in services)
        if (s.id == id && serviceEn(s).isNotEmpty) serviceEn(s),
  ];
  if (reg.isNotEmpty) return reg.toSet().join(' + ');
  final auto = autoEnglish(j.name);
  return auto.isEmpty ? j.name : auto;
}

/// «(1 hour)», «(1.5 hours)».
String hoursEn(double h) {
  final x = h <= 0 ? 1.0 : h;
  if (x < 1) return '${(x * 60).round()} minutes';
  final t = x == x.roundToDouble() ? '${x.toInt()}' : '$x';
  return x == 1 ? '$t hour' : '$t hours';
}

/// A service's length for the specialist: «1.5 hours», or «1 person» for one counted per person.
String lengthEn(double h, bool perPerson, {int people = 1}) =>
    perPerson ? (people <= 1 ? '1 person' : '$people persons') : hoursEn(h);

/// «9:40 pm».
String clockEn(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'am' : 'pm'}';
}

/// The moment a customer's time text means («10:30 مساءً», «الساعة 9 م»),
/// today or, if already well past, tomorrow; null when it has no clock time.
/// No part of the day means the evening.
DateTime? parseClock(String text, DateTime now) {
  final t = norm(text);
  final m = RegExp(r'(\d{1,2})(?:[:.](\d{2}))?').firstMatch(t);
  if (m == null) return null;
  var h = int.parse(m[1]!);
  final min = int.tryParse(m[2] ?? '') ?? 0;
  if (h > 23 || min > 59) return null;
  final morning = RegExp(r'صباح|(?:^|\s)ص(?:\s|$)|فجر|am').hasMatch(t);
  if (h <= 12) {
    if (morning) {
      if (h == 12) h = 0;
    } else if (h < 12) {
      h += 12;
    }
  }
  var at = DateTime(now.year, now.month, now.day, h, min);
  if (at.isBefore(now.subtract(const Duration(hours: 2)))) at = at.add(const Duration(days: 1));
  return at;
}

/// The moment [text] means nearest to [around] (the day before, that day
/// or the day after): the customer's time of a trip already arrived.
DateTime? clockNear(String text, DateTime around) {
  final base = parseClock(text, DateTime(around.year, around.month, around.day));
  if (base == null) return null;
  final at = DateTime(around.year, around.month, around.day, base.hour, base.minute);
  final options = [at.subtract(const Duration(days: 1)), at, at.add(const Duration(days: 1))];
  options.sort((a, b) => a.difference(around).abs().compareTo(b.difference(around).abs()));
  return options.first;
}

/// Minutes taken off the session time for a drive of [minutes]: rounded up
/// to 5, plus 5 to be safe (22 → 30).
int pickupLead(int minutes) => (minutes + 4) ~/ 5 * 5 + 5;

/// A specialist's services, the same service of the same length said once:
/// «Massage for 2 persons (1 hour each)»; counted per person, the people add up.
List<String> _jobLines(List<Job> jobs, List<Service> services) {
  final groups = <String, (Job, int)>{};
  for (final j in jobs) {
    final pp = jobPerPerson(j, services);
    final key = '${jobEnglish(j, services)}|${pp ? 'p' : (j.hours <= 0 ? 1.0 : j.hours)}';
    final n = pp ? (j.people < 1 ? 1 : j.people) : 1;
    final g = groups[key];
    groups[key] = g == null ? (j, n) : (g.$1, g.$2 + n);
  }
  return [
    for (final (j, n) in groups.values)
      jobPerPerson(j, services)
          ? '${jobEnglish(j, services)} (${lengthEn(j.hours, true, people: n)})'
          : n > 1
          ? '${jobEnglish(j, services)} for $n persons (${hoursEn(j.hours)} each)'
          : '${jobEnglish(j, services)} (${hoursEn(j.hours)})',
  ];
}

/// The WhatsApp message for one specialist: each customer's service and length, and the pickup time.
String specialistMessage(Trip t, TripSpec sp, List<Service> services) {
  final lines = [
    for (final d in t.dests)
      if (d.jobs.any((j) => j.sids.isNotEmpty))
        // Only the services this specialist gives; the same one, as long, said once.
        ..._jobLines([
          for (final j in d.jobs)
            if (j.sids.contains(sp.sid)) j,
        ], services)
      else
        '${destEnglish(d, services)} (${lengthEn(d.hours, perPersonOf(d.serviceIds, services))})',
  ];
  if (t.decor) lines.add('with decoration');
  if (sp.pickup != null) lines.add("I'll come at ${clockEn(sp.pickup!)}");
  return lines.join('\n');
}

/// The appointment message to a customer who reads English.
const defaultCustomerTemplateEn = '''Assalam alaikum,
This is the driver of the spa services. You have an appointment for: {service}

⏰ Time: {time}
📍 Location: {district} district
💵 Amount: {amount} SAR
Payment on arrival (cash or bank transfer)
🏢 Please send the house number or a photo of the house.''';

/// A customer's services in English, with how long or for how many.
String destServicesEn(Dest d, List<Service> services) {
  final jobs = [
    for (final j in d.jobs)
      if (j.name.trim().isNotEmpty || j.en.trim().isNotEmpty) j,
  ];
  if (jobs.isEmpty) {
    if (d.services.trim().isEmpty && d.servicesEn.trim().isEmpty) return '';
    return '${destEnglish(d, services)} (${lengthEn(d.hours, perPersonOf(d.serviceIds, services))})';
  }
  return _jobLines(jobs, services).join(' + ');
}

/// «9:15 مساءً» → «9:15 pm»; a time without a clock is left with western digits.
String timeEn(String text, {DateTime? now}) {
  final c = parseClock(text, now ?? DateTime.now());
  if (c != null) return clockEn(c);
  return westernDigits(text).replaceAll('مساءً', 'pm').replaceAll('صباحاً', 'am').trim();
}

String customerMessageEn(String template, Dest d, String districtName, {List<Service> services = const []}) {
  var lines = customerLines(template, d);
  if (d.prepaid && d.collected > 0) {
    lines = [
      for (final l in lines)
        l.contains('{amount}')
            ? '💵 Amount: ${tripMoney(d.collected, withCurrency: false)} SAR on arrival (the rest is prepaid ✅)'
            : l,
    ];
  } else if (d.prepaid) {
    lines = [
      for (final l in lines)
        if (!l.toLowerCase().contains('payment on arrival')) l.contains('{amount}') ? '💵 Amount: prepaid ✅' : l,
    ];
  }
  String or(String s) => s.trim().isEmpty ? '***' : s.trim();
  return lines
      .join('\n')
      .replaceAll('{service}', or(destServicesEn(d, services)))
      .replaceAll('{time}', or(timeEn(d.time)))
      .replaceAll('{district}', or(districtName))
      .replaceAll('{amount}', tripMoney(d.amount, withCurrency: false));
}
