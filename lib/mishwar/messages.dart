import 'models.dart';
import 'text.dart';

const defaultCustomerTemplate = '''السلام عليكم
معك مندوب التوصيل لخدمات سبا، عندكم موعد لخدمة: {الخدمة}

⏰ الساعة: {الوقت} بإذن الله
📍الموقع: حي {الحي}
💵 المبلغ: {المبلغ} ريال
الدفع عند الوصول (كاش أو تحويل بنكي)
🏢 أرجو التكرم بإرسال رقم أو صورة المنزل.''';

const defaultArrivedTemplate = '''السلام عليكم
معك مندوب التوصيل لخدمات سبا 🚗
وصلت عند موقعكم، أرجو التكرم بإبلاغي عند الجاهزية.''';

/// The appointment message for one customer, from the template.
String customerMessage(String template, Dest d, String districtName) {
  var lines = template.split('\n');
  if (d.prepaid) {
    lines = [
      for (final l in lines)
        if (!l.contains('الدفع عند الوصول')) l.contains('{المبلغ}') ? '💵 المبلغ: مدفوع مسبقاً ✅' : l,
    ];
  }
  String or(String s) => s.trim().isEmpty ? '***' : s.trim();
  return lines
      .join('\n')
      .replaceAll('{الخدمة}', or(d.services))
      .replaceAll('{الوقت}', or(d.time))
      .replaceAll('{الحي}', or(districtName))
      .replaceAll('{المبلغ}', tripMoney(d.amount, withCurrency: false));
}

/// The short message for the WhatsApp group when the trip ends, e.g.
/// كاش 350 / فلان 50 / فلانة 70 / مندوب 100 / تمام 130 / الجلسة 200 /
/// الاجمالي 900+200=1100. [previous] is this week's sessions before it.
String groupMessage(Trip t, {required int previous}) {
  String n(int h) => (h / 100).toStringAsFixed(h % 100 == 0 ? 0 : 2);
  final l = <String>[];
  if (t.collected > 0 || t.transferred == 0) l.add('كاش ${n(t.collected)}');
  if (t.transferred > 0) l.add('تحويل ${n(t.transferred)}');
  for (final s in t.specs) {
    l.add('${s.name} ${n(s.amount)}');
  }
  l.add('مندوب ${n(t.fees)}');
  if (t.transferred == 0) l.add('تمام ${n(t.tamam)}');
  final session = t.remaining;
  l.add('الجلسة ${n(session)}');
  final total = previous + session;
  if (previous == 0) {
    l.add('الاجمالي ${n(total)}');
  } else {
    l.add('الاجمالي ${n(previous)}${session < 0 ? '-' : '+'}${n(session.abs())}=${n(total)}');
  }
  return l.join('\n');
}

/// A wa.me link; with no phone WhatsApp asks which chat (groups included).
String whatsappUrl(String phone, String text) => 'https://wa.me/$phone?text=${Uri.encodeComponent(text)}';
