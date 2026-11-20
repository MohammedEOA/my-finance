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

/// The message for the WhatsApp group when the trip ends.
String groupMessage(Trip t, {required int previous, required String Function(Dest) districtName}) {
  final l = <String>[];
  l.add('✅ تم الوصول — مشوار رقم ${t.no}');
  l.add('📅 ${formatWhen(t.doneAt ?? DateTime.now())}');
  final ds = t.dests.map(districtName).where((e) => e.isNotEmpty).toSet();
  if (ds.isNotEmpty) l.add('📍 حي ${ds.join(' / ')}');
  l.add('');
  l.add('👥 المختصين:');
  for (final s in t.specs) {
    l.add('• ${s.name}: ${tripMoney(s.amount)} ${s.paidNow ? '✅ استلم' : '⏳ على المركز'}');
  }
  l.add('');
  if (t.dests.length > 1) {
    for (var i = 0; i < t.dests.length; i++) {
      final d = t.dests[i], n = districtName(d);
      l.add('🏠 عميل ${i + 1}${n.isEmpty ? '' : ' ($n)'}: ${d.prepaid ? 'مدفوع مسبقاً' : tripMoney(d.amount)}');
    }
  } else if (t.dests.isNotEmpty && t.dests.first.prepaid) {
    l.add('🏠 العميل: مدفوع مسبقاً');
  }
  l.add('💵 المحصّل من العميل: ${tripMoney(t.collected)}');
  l.add('🚗 التوصيل: ${tripMoney(t.fees)}');
  l.add('💰 المتبقي من المشوار: ${tripMoney(t.remaining)}');
  l.add('📊 مجموع المتبقي مع المشاوير السابقة: ${tripMoney(previous + t.remaining)}');
  return l.join('\n');
}

/// A wa.me link; with no phone WhatsApp asks which chat (groups included).
String whatsappUrl(String phone, String text) => 'https://wa.me/$phone?text=${Uri.encodeComponent(text)}';
