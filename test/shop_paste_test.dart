import 'package:flutter_test/flutter_test.dart';
import 'package:my_finance/data/purchases.dart';
import 'package:my_finance/state/shop_paste.dart';

void main() {
  final items = [
    const ShopItem(id: '1', name: 'حليب طازج'),
    const ShopItem(id: '2', name: 'خبز'),
    const ShopItem(id: '3', name: 'أرز بسمتي'),
    const ShopItem(id: '4', name: 'معجون أسنان'),
    const ShopItem(id: '5', name: 'بيض'),
  ];

  test('lines, bullets and quantities', () {
    final l = splitPasted('- خبز\n2 حليب طازج\nبيض ×3\n1) أرز بسمتي، معجون اسنان\n\n');
    expect([for (final x in l) x.name], ['خبز', 'حليب طازج', 'بيض', 'أرز بسمتي', 'معجون اسنان']);
    expect([for (final x in l) x.qty], [0, 2, 3, 0, 0]);
  });

  test('same name, spelling slips and missing words', () {
    final m = matchPasted('الخبز\nحلييب طازج\nارز\nمعجون اسنان\nشامبو', items);
    expect(m[0].exact, isTrue, reason: 'ال is ignored');
    expect(m[1].match?.id, '1');
    expect(m[1].exact, isFalse);
    expect(m[2].match?.id, '3');
    expect(m[3].exact, isTrue, reason: 'أ/ا are the same');
    expect(m[4].match, isNull);
  });
}
