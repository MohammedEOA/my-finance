import 'package:flutter_test/flutter_test.dart';
import 'package:my_finance/state/price_hunt.dart';

void main() {
  test('prices in Arabic and English forms', () {
    expect(parsePrice('SAR 12.50'), 1250);
    expect(parsePrice('١٢٫٥٠ ر.س'), 1250);
    expect(parsePrice('1,299 ريال'), 129900);
    expect(parsePrice('السعر 8.95 ر.س.'), 895);
    expect(parsePrice('﷼ 7'), 700);
    expect(parsePrice('12.5'), isNull);
    expect(parsePrice('12.5', bare: true), 1250);
  });

  test('pack sizes', () {
    expect(sizeOf('حليب المراعي 1 لتر')!.same(const PackSize(1000, 'ml')), isTrue);
    expect(sizeOf('Almarai Milk 1L')!.same(const PackSize(1000, 'ml')), isTrue);
    expect(sizeOf('أرز 5 كجم')!.same(const PackSize(5000, 'g')), isTrue);
    expect(sizeOf('عصير 6 × 200 مل')!.same(const PackSize(1200, 'ml')), isTrue);
    expect(sizeOf('Water 330ml x 12')!.same(const PackSize(3960, 'ml')), isTrue);
    expect(sizeOf('جبن ٥٠٠ جم')!.same(const PackSize(500, 'g')), isTrue);
    expect(sizeOf('بدون حجم'), isNull);
  });

  test('match: same brand and size only', () {
    const want = PriceWant('k', 'حليب', brand: 'المراعي', size: '1 لتر');
    expect(matchOf(want, 'حليب المراعي طازج كامل الدسم 1 لتر'), PriceMatch.exact);
    expect(matchOf(want, 'Almarai Fresh Milk Full Fat 1L'), PriceMatch.brand);
    expect(matchOf(want, 'حليب المراعي 2 لتر'), PriceMatch.brand);
    expect(matchOf(want, 'حليب نادك 1 لتر'), PriceMatch.other);
    expect(matchOf(want, 'مناديل فاين'), isNull);
    const plain = PriceWant('k', 'سكر', size: '2 كجم');
    expect(matchOf(plain, 'سكر الأسرة 2 كجم'), PriceMatch.exact);
    expect(matchOf(plain, 'سكر 5 كجم'), PriceMatch.other);
    const full = PriceWant('k', 'حليب كامل الدسم', brand: 'المراعي', size: '1 لتر');
    expect(matchOf(full, 'حليب المراعي كامل الدسم 1 لتر'), PriceMatch.exact);
    expect(matchOf(full, 'حليب المراعي قليل الدسم 1 لتر'), PriceMatch.brand);
  });

  test('offers read from the page script', () {
    const src = PriceSource('google', 'قوقل للتسوق', 'u{q}', many: true);
    final list = offersFromJs(
      src,
      '"[{\\"t\\":\\"حليب المراعي 1 لتر\\",\\"p\\":\\"SAR 6.25\\",\\"u\\":\\"https://x\\",\\"src\\":\\"dom\\",\\"s\\":\\"نعناع\\"},'
      '{\\"t\\":\\"حليب المراعي 1 لتر\\",\\"p\\":\\"SAR 7.00\\",\\"u\\":\\"https://y\\",\\"src\\":\\"dom\\",\\"s\\":\\"\\"},'
      '{\\"t\\":\\"Almarai 1L\\",\\"p\\":\\"5.9\\",\\"u\\":\\"https://z\\",\\"src\\":\\"ld\\"}]"',
    );
    expect(list.length, 2);
    expect(list.first.store, 'نعناع');
    expect(list.first.price, 625);
    expect(list.last.store, 'قوقل للتسوق');
    expect(list.last.price, 590);
  });

  test('memory: latest per store, hand-picked wins the same day', () {
    final now = DateTime(2026, 12, 29, 12);
    final mem = PriceMemory.instance
      ..reset({
        'k': [
          PriceRecord('نون', 'a', 700, '', now.subtract(const Duration(days: 30))),
          PriceRecord('نون', 'a', 650, '', now.subtract(const Duration(days: 2))),
          PriceRecord('أمازون', 'b', 600, '', now.subtract(const Duration(hours: 3)), sure: true),
          PriceRecord('أمازون', 'c', 550, '', now.subtract(const Duration(hours: 1))),
        ],
      });
    final l = mem.latestByStore('k', now: now);
    expect(l.map((r) => '${r.store}:${r.price}'), ['أمازون:600', 'نون:650']);
    expect(mem.previousAt('k', 'نون')!.price, 700);
  });

  test('auto records keep the cheapest exact match per store', () {
    const want = PriceWant('k', 'حليب', brand: 'المراعي', size: '1 لتر');
    final recs = PriceMemory.autoRecords(want, const [
      PriceOffer('a', 'نون', 'حليب المراعي 1 لتر', 700, ''),
      PriceOffer('a', 'نون', 'حليب المراعي 1 لتر قليل الدسم', 650, ''),
      PriceOffer('a', 'نون', 'حليب المراعي 2 لتر', 300, ''),
      PriceOffer('b', 'كارفور', 'حليب نادك 1 لتر', 100, ''),
    ], DateTime(2026));
    expect(recs.length, 1);
    expect(recs.single.price, 650);
  });

  test('basket: cheapest mix, single store and a pair', () {
    final at = DateTime(2026, 12, 29);
    PriceRecord r(String s, int p) => PriceRecord(s, '', p, '', at);
    final prices = {
      'milk': [r('A', 600), r('B', 650)],
      'rice': [r('A', 4000), r('B', 3500), r('C', 3000)],
      'eggs': [r('B', 1500), r('C', 1400)],
    };
    final res = priceBasket(const [
      BasketLine('milk', 'حليب', 2),
      BasketLine('rice', 'أرز', 1),
      BasketLine('eggs', 'بيض', 1),
    ], (k) => prices[k]!);
    expect(res.cheapest.total, 1200 + 3000 + 1400);
    expect(res.singles.first.stores, ['B']);
    expect(res.singles.first.total, 1300 + 3500 + 1500);
    expect(res.pair!.stores.toSet(), {'A', 'C'});
    expect(res.pair!.total, 1200 + 3000 + 1400);
  });
}
