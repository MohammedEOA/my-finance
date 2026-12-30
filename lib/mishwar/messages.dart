import 'models.dart';
import 'text.dart';

const defaultCustomerTemplate = '''السلام عليكم
معك مندوب التوصيل لخدمات سبا، عندكم موعد لخدمة: {الخدمة}

⏰ الساعة: {الوقت} بإذن الله
📍الموقع: حي {الحي}
💵 المبلغ: {المبلغ} ⃁
الدفع عند الوصول (كاش أو تحويل بنكي)
🏢 أرجو التكرم بإرسال رقم أو صورة المنزل.''';

const defaultArrivedTemplate = '''السلام عليكم
معك مندوب التوصيل لخدمات سبا 🚗
وصلت عند موقعكم، أرجو التكرم بإبلاغي عند الجاهزية.''';

/// «اقتربت»: to a specialist as I get close (English, like their other messages).
const defaultApproachTemplate = "I'm almost there, please be ready 🚗";

/// Earlier defaults (with minutes): taken as the new one when never changed.
const oldApproachTemplates = {
  "Hi {الاسم}, I'm {الدقائق} minutes away, please be ready 🚗",
  "I'm {الدقائق} minutes away, please be ready 🚗",
};

/// The template's line asking for the house number or its photo.
final _askHouse = RegExp(r'🏢|(?:رقم|صورة)\s+المنزل|house number|photo of the house', caseSensitive: false);

/// The template's lines for [d]: the house is not asked for when its address is known.
List<String> customerLines(String template, Dest d) => [
  for (final l in template.split('\n'))
    if (d.address.trim().isEmpty || !_askHouse.hasMatch(l)) l,
];

/// The appointment message for one customer, from the template.
String customerMessage(String template, Dest d, String districtName, {List<Service> services = const []}) {
  var lines = customerLines(template, d);
  if (d.prepaid && d.collected > 0) {
    lines = [
      for (final l in lines)
        l.contains('{المبلغ}')
            ? '💵 المبلغ: ${tripMoney(d.collected, withCurrency: false)} عند الوصول (والباقي مدفوع مسبقاً ✅)'
            : l,
    ];
  } else if (d.prepaid) {
    lines = [
      for (final l in lines)
        if (!l.contains('الدفع عند الوصول')) l.contains('{المبلغ}') ? '💵 المبلغ: مدفوع مسبقاً ✅' : l,
    ];
  }
  String or(String s) => s.trim().isEmpty ? '***' : s.trim();
  return lines
      .join('\n')
      .replaceAll('{الخدمة}', or(destServicesAr(d, services)))
      .replaceAll('{الوقت}', or(d.time))
      .replaceAll('{الحي}', or(districtName))
      .replaceAll('{المبلغ}', tripMoney(d.amount, withCurrency: false));
}

/// The first group message when the trip ends, e.g.
/// كاش 300 / سارة 150 / مندوب 30 / تمام 120 (one item per line).
/// With a transfer: تحويل instead of كاش and no تمام. When every session was
/// prepaid, a specialist paid on the spot («حر», deducted) keeps their amount
/// and one on the account shows the name only.
String groupMessage(Trip t) {
  final l = <String>[];
  if (t.anyCash) l.add('كاش ${_n(t.collected)}');
  if (t.anyPrepaid) l.add(t.transferred > 0 ? 'تحويل ${_n(t.transferred)}' : 'تحويل');
  final prepaid = !t.anyCash;
  for (final s in t.specs) {
    l.add(prepaid && s.nowPart == 0 ? s.name : '${s.name} ${_n(prepaid ? s.nowPart : s.amount)}');
  }
  l.add('مندوب ${_n(t.fees)}');
  for (final c in t.charges) {
    if (c.amount > 0) l.add('${c.name} ${_n(c.amount)}');
  }
  if (!t.anyPrepaid) l.add('تمام ${_n(t.tamam - t.chargesTotal)}');
  return l.join('\n');
}

/// The second group message: this week's sessions before it, this one, and
/// the total, numbers only (900 / +120 / = 1020); the week's first trip:
/// «الأسبوع الجديد = 120».
String weekMessage(Trip t, {required int previous}) {
  final session = t.remaining - t.chargesTotal;
  if (previous == 0) return 'الأسبوع الجديد = ${_n(session)}';
  return '${_n(previous)}\n${session < 0 ? '-' : '+'}${_n(session.abs())}\n= ${_n(previous + session)}';
}

/// The same running total for an amount added by hand: «900\n+120\n= 1020».
String weekAddMessage(int previous, int added) {
  if (previous == 0) return 'الأسبوع الجديد = ${_n(added)}';
  return '${_n(previous)}\n${added < 0 ? '-' : '+'}${_n(added.abs())}\n= ${_n(previous + added)}';
}

String _n(int h) => (h / 100).toStringAsFixed(h % 100 == 0 ? 0 : 2);

/// A wa.me link; with no phone WhatsApp asks which chat (groups included).
String whatsappUrl(String phone, String text) => 'https://wa.me/$phone?text=${Uri.encodeComponent(text)}';
