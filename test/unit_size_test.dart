import 'package:flutter_test/flutter_test.dart';
import 'package:my_finance/data/purchases.dart';
import 'package:my_finance/util/unit_size.dart';

void main() {
  test('pack sizes: weight, volume, count, packs, Arabic digits', () {
    String? p(String s) => parsePackSize(s)?.toString();
    expect(p('500 غ'), '0.5 كغ');
    expect(p('500غرام'), '0.5 كغ');
    expect(p('1 كيلو'), '1.0 كغ');
    expect(p('كيلو'), '1.0 كغ');
    expect(p('1.5 لتر'), '1.5 لتر');
    expect(p('١٫٥ لتر'), '1.5 لتر');
    expect(p('330 مل'), '0.33 لتر');
    expect(p('6×330 مل'), '1.98 لتر');
    expect(p('6 حبات x 200 مل'), '1.2 لتر');
    expect(p('30 حبة'), '30.0 حبة');
    expect(p('12 حبة 1 كغ'), '1.0 كغ');
    expect(p('عبوة كبيرة'), isNull);
    expect(p(''), isNull);
    expect(unitPriceOf(1250, '500 غ'), 2500);
  });

  test('brands by unit price: the cheaper per kg wins, missing sizes and other units are asked for', () {
    const small = ShopBrand(id: 'a', itemId: 'i', brand: 'نادك', size: '500 غ', price: 1200, store: 'بنده');
    const big = ShopBrand(id: 'b', itemId: 'i', brand: 'المراعي', size: '1 كغ', price: 2000);
    const none = ShopBrand(id: 'c', itemId: 'i', brand: 'السعودية', price: 900);
    const liter = ShopBrand(id: 'd', itemId: 'i', brand: 'الصافي', size: '1 لتر', price: 700);
    final c = compareUnits([small, big, none, liter])!;
    expect(c.unit, 'كغ');
    expect(c.ranked.map((r) => (r.$1.brand, r.$2)), [('المراعي', 2000), ('نادك', 2400)]);
    expect(c.saving, 17);
    expect(c.noSize.map((b) => b.brand), ['السعودية']);
    expect(c.otherUnit.map((b) => b.brand), ['الصافي']);
    expect(compareUnits([small]), isNull);
  });
}
