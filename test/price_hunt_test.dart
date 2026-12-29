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
    expect(sizeOf('عصير 6 × 200 مل')!.same(const PackSize(200, 'ml', 6)), isTrue);
    expect(sizeOf('Water 330ml x 12')!.same(const PackSize(330, 'ml', 12)), isTrue);
    expect(sizeOf('جبن ٥٠٠ جم')!.same(const PackSize(500, 'g')), isTrue);
    expect(sizeOf('بدون حجم'), isNull);
  });

  test('sizes as stores wrote them for one yoghurt', () {
    const titles = {
      'زبادي الصافي كامل الدسم 120 غرام.': '120 جم',
      'زبادي كامل الدسم الصافي 170ج.': '170 جم',
      'زبادي الصافي كامل الدسم 170 جرام- (حبة).': '170 جم',
      'الصافي زبادي طازج كامل الدسم 120 جم × 6': '6 × 120 جم',
      'الصافي زبادي كامل الدسم 1 كجم': '1 كجم',
      'الصافي زبادي كامل الدسم كجم.': '1 كجم',
      'زبادي كامل الدسم الصافي 1 ك.': '1 كجم',
      'زبادي الصافي 1 كيلو.': '1 كجم',
      'زبادي طازج الصافي كامل الدسم 1 كيلو جرام': '1 كجم',
      'زبادي الصافي سادة كامل الدسم 150 جم، عبوة من 6.': '6 × 150 جم',
      'زبادي الصافي كامل الدسم 6*120جم- (شد6ح).': '6 × 120 جم',
      'زبادي الصافي 120جم*6حبات.': '6 × 120 جم',
      'زبادي الصافي اليوناني سادة، 150 جم – 3 عبوات..': '3 × 150 جم',
      'الصافي زبادي يوناني سادة 3 × 150 جرام': '3 × 150 جم',
      'زبادي الصافي الطازج كامل الدسم 170 غرام × 6 قطع alsafi.': '6 × 170 جم',
      'زبادي طازج الصافي كامل الدسم 2 كيلو.': '2 كجم',
      'الصافي زبادي يوناني للشرب بالتوت المشكل 280 مل': '280 مل',
      'الصافي زبادي يوناني سادة عبوة 150جرام': '150 جم',
      'الصافي زبادي كامل الدسم عبوة متعددة 6×170جرام': '6 × 170 جم',
      'زبادي الصافي كامل الدسم شدة': 'null',
    };
    expect({for (final t in titles.keys) t: '${sizeOf(t)}'}, titles);
    // What is shown is read back as the same size.
    for (final t in titles.keys) {
      final z = sizeOf(t);
      if (z != null) expect(sizeOf(z.label)!.same(z), isTrue, reason: t);
    }
    // Six pots of 170 g are not one kilo, though they weigh about the same.
    expect(const PackSize(170, 'g', 6).same(const PackSize(1000, 'g')), isFalse);
    expect(sizesIn(titles.keys).first.label, isIn(['1 كجم', '6 × 120 جم']));
  });

  test('words typed by hand narrow what counts as the same product', () {
    const want = PriceWant('k', 'زبادي', brand: 'الصافي');
    final t = want.typed('زبادي الصافي كامل الدسم 1 كيلو');
    expect(t.name, 'زبادي كامل الدسم');
    expect(t.brand, 'الصافي');
    expect(matchOf(t, 'الصافي زبادي كامل الدسم كجم'), PriceMatch.exact);
    expect(matchOf(t, 'الصافي زبادي قليل الدسم 1 كجم'), PriceMatch.brand);
    expect(matchOf(t, 'الصافي زبادي كامل الدسم 170 جم'), PriceMatch.brand);
    // Another brand typed: shown, but never kept as this product's price.
    final other = want.typed('زبادي نادك 1 كجم');
    expect(other.keep, isFalse);
    expect(
      PriceMemory.autoRecords(other, const [PriceOffer('a', 'نون', 'زبادي نادك 1 كجم', 800, '')], DateTime(2026)),
      isEmpty,
    );
    expect(want.typed(want.query), same(want));
  });

  test('no size known: nothing is kept on its own', () {
    const o = [
      PriceOffer('a', 'نون', 'زبادي الصافي 120 جم', 130, ''),
      PriceOffer('a', 'كارفور', 'زبادي الصافي 1 كجم', 850, ''),
    ];
    const want = PriceWant('k', 'زبادي', brand: 'الصافي');
    expect(PriceMemory.autoRecords(want, o, DateTime(2026)), isEmpty);
    expect(PriceMemory.autoRecords(want.withSize('1 كجم'), o, DateTime(2026)).single.store, 'كارفور');
  });

  test('one name for a store', () {
    expect(storeName('noon.com - Online Shopping'), 'نون');
    expect(storeName('Noon'), 'نون');
    expect(storeName('Carrefour KSA'), 'كارفور');
    expect(storeName('صالة تبوك الاقتصادية'), 'صالة تبوك الاقتصادية');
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
      '{\\"t\\":\\"حليب المراعي 1 لتر\\",\\"p\\":\\"SAR 7.00\\",\\"u\\":\\"https://y\\",\\"src\\":\\"dom\\",\\"s\\":\\"نعناع\\"},'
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
    expect(mem.lastAt('k', 'نون', 'a', before: now.subtract(const Duration(days: 2)))!.price, 700);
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

  test('best value among the sizes that suit him, never the giant pack', () async {
    const key = 'v';
    final at = DateTime.now();
    final mem = PriceMemory.instance..reset();
    const offers = [
      PriceOffer('a', 'كارفور', 'زبادي الصافي 1 كجم', 850, ''),
      PriceOffer('a', 'كارفور', 'زبادي الصافي 2 كجم', 1450, ''),
      PriceOffer('a', 'كارفور', 'زبادي الصافي 10 كجم', 5000, ''),
      PriceOffer('a', 'بنده', 'زبادي الصافي 500 جم', 500, ''),
      PriceOffer('a', 'بنده', 'زبادي الصافي 1 كجم', 825, ''),
    ];
    const want = PriceWant(key, 'زبادي', brand: 'الصافي');
    final sizes = [
      for (final t in ['500 جم', '1 كجم', '2 كجم']) sizeOf(t)!,
    ];
    await mem.setSizes(key, sizes);
    final w = want.withSize(mem.sizeFor(key));
    expect(w.query, 'زبادي الصافي'); // several sizes are not search words
    await mem.addAll(key, PriceMemory.autoRecords(w, offers, at));
    expect(mem.valueMode(key), isTrue);
    expect(unitPrice(1450, 'زبادي 2 كجم'), 725);
    expect(unitPrice(1200, 'بيض 30 حبة'), 40);
    // 7.25 a kilo at 2 kg; the 10 kg tub (5 a kilo) is not a size he wants.
    expect(mem.latestByStore(key).map((r) => '${r.store}:${r.price}'), ['كارفور:1450', 'بنده:825']);
    await mem.setValueMode(key, false);
    expect(mem.latestByStore(key).map((r) => '${r.store}:${r.price}'), ['بنده:500', 'كارفور:850']);
    await mem.setValueMode(key, true);
    // The basket pays the real price, and compares stores by the same amount.
    final res = priceBasket(const [BasketLine(key, 'زبادي', 1)], mem.latestByStore, rank: mem.rank);
    expect(res.singles.first.stores, ['كارفور']);
    expect(res.cheapest.total, 1450);
    // Fewer sizes picked: the others stay kept, but do not count.
    await mem.setSizes(key, [sizes[1]]);
    expect(mem.latestByStore(key).map((r) => r.price), [825, 850]);
    expect(mem.valueMode(key), isFalse);
  });

  test('a product opens at its store, never the help page Google puts in its cards', () {
    String host(String u) => Uri.parse(u).host;
    const help = 'https://support.google.com/faqs/answer/2987537?hl=ar';
    expect(productPage('https://shop.sa/p/1', 'متجر', 'زبادي'), 'https://shop.sa/p/1');
    expect(host(productPage(help, 'نون', 'زبادي الصافي')), 'www.noon.com');
    final site = Uri.parse(productPage(help, 'etaamexpress.com', 'زبادي الصافي 2 كجم'));
    expect(site.queryParameters['q'], 'site:etaamexpress.com زبادي الصافي 2 كجم');
    final named = Uri.parse(productPage('', 'شركة ايزي سيتي', 'زبادي الصافي 2 كجم'));
    expect(named.host, 'www.google.com');
    expect(named.queryParameters['q'], 'زبادي الصافي 2 كجم شركة ايزي سيتي');
  });

  const cream = [
    'Basbousa With Cream (بسبوسة قشطة) #Sponsored',
    'Puck Pure Natural Cream 5.6 Oz Pack Of 2 قشطة طبيعية و نقية',
    'بانافع 4 قطع قشطة ألما 9 جم Z2C863D87E50FD7B6042EZ',
    'بوك قشطة 80 جم',
    'قشطة المراعي 80 جم',
    'كيك لوزين بالقشطة 80 جم',
  ];

  test('kinds: the product itself, not what is made with it', () {
    const want = PriceWant('k', 'قشطة', size: '80 جم');
    expect([for (final t in cream) kindOf(want, t)], ['بسبوسه', '', 'بانافع', '', '', 'كيك']);
    expect(kindsIn(want, cream).first, '');
    expect(asWritten('بسبوسه', cream), 'بسبوسة');
    expect(matchOf(want, cream[5]), PriceMatch.kind);
    expect(matchOf(want, cream[3]), PriceMatch.exact);
    // Another kind picked instead.
    final cake = want.copyWith(filter: const PriceFilter(['كيك']));
    expect(matchOf(cake, cream[5]), PriceMatch.exact);
    expect(matchOf(cake, cream[3]), PriceMatch.kind);
    // A known brand and size say enough: an unknown word before the name is no other kind.
    const fine = PriceWant('k', 'مناديل', brand: 'فاين');
    expect(matchOf(fine, 'فاين كلاسيك مناديل'), PriceMatch.exact);
    // Devices are named every which way.
    expect(matchOf(const PriceWant('w', 'ايفون 15', kind: 'devices'), 'هاتف ايفون 15'), PriceMatch.exact);
  });

  test('brands: one, some or all of them', () {
    const own = PriceWant('k', 'قشطة', brand: 'نادك', ownBrand: 'نادك', size: '80 جم');
    expect(brandsIn(cream).toSet(), {'بوك', 'المراعي', 'لوزين'});
    final some = own.copyWith(filter: const PriceFilter([], ['بوك', 'المراعي']));
    expect(matchOf(some, cream[3]), PriceMatch.exact);
    expect(matchOf(some, cream[4]), PriceMatch.exact);
    expect(matchOf(some, 'قشطة نادك 80 جم'), PriceMatch.other);
    expect(some.query, 'قشطة 80 جم');
    // Words typed without a brand keep the brands picked.
    expect(some.typed('قشطة').brand, 'بوك|المراعي');
    final all = own.copyWith(filter: const PriceFilter([], []));
    expect(matchOf(all, 'قشطة نادك 80 جم'), PriceMatch.exact);
    expect(matchOf(all, cream[3]), PriceMatch.exact);
    expect(all.typed('قشطة 80 جم').keep, isTrue);
    expect(own.copyWith(filter: const PriceFilter()).brand, 'نادك');
    final f = PriceFilter.fromJson(const PriceFilter(['كيك'], [], ['ألما']).toJson());
    expect((f.types, f.brands, f.not).toString(), '([كيك], [], [ألما])');
    expect(PriceFilter.fromJson(const PriceFilter().toJson()).brands, isNull);
  });

  test('words ruled out, sellers abroad, and prices already kept', () async {
    final want = const PriceWant('k', 'قشطة', size: '80 جم').copyWith(filter: const PriceFilter([], null, ['المراعي']));
    expect(matchOf(want, cream[4]), isNull);
    expect(matchOf(want.open, cream[4]), PriceMatch.exact);
    expect(wordsToExclude(const PriceWant('k', 'قشطة'), cream[2]), ['بانافع', 'ألما']);
    expect(storeName('من اي باي'), 'اي باي');
    expect(storeName('من نون'), 'نون');
    expect(sellsFromAbroad('اي باي'), isTrue);
    expect(sellsFromAbroad('نون'), isFalse);
    final at = DateTime.now();
    final mem = PriceMemory.instance
      ..reset({
        'k': [
          PriceRecord('من اي باي', 'قشطة 80 جم', 146200, '', at),
          PriceRecord('نون', cream[5], 300, '', at),
          PriceRecord('نون', cream[4], 350, '', at, sure: true),
          PriceRecord('بنده', cream[3], 400, '', at),
        ],
      });
    await mem.prune(want);
    expect(mem.history('k').map((r) => r.price), [350, 400]);
  });

  test('an offer read twice, once without its seller, is one', () {
    const src = PriceSource('pricena', 'برايسنا', 'u{q}', many: true);
    final l = offersFromJs(
      src,
      '[{"t":"قشطة 80 جم","p":"5","src":"ld"},{"t":"قشطة 80 جم","p":"5 ر.س","s":"من نون","src":"dom"}]',
    );
    expect(l.single.store, 'نون');
  });
}
