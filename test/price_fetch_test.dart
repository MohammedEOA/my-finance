import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_finance/state/price_fetch.dart';
import 'package:my_finance/state/price_guide.dart';
import 'package:my_finance/state/price_hunt.dart';

/// Shops read without opening their pages, and the guide to what products mean.
void main() {
  PriceSource src(String id) => PriceSource.defaults.firstWhere((s) => s.id == id);
  tearDown(() => PriceFetch.fake = null);

  test('Panda: the list inside the page, with brackets and quotes in names', () {
    final data = jsonEncode([
      {
        'id': 7,
        'name': 'المراعي "زبادي" [كامل] الدسم 1 كجم',
        'varieties': [
          {'price': '7.5', 'size': '1', 'unit': 'كيلو', 'availability': 1, 'imageURL': 'https://i/7.jpg'},
        ],
      },
      {
        'id': 8,
        'name': 'طماطم',
        'varieties': [
          {'price': '5.99', 'size': '500', 'unit': 'جرام', 'availability': 1},
          {'price': '3', 'size': '1', 'unit': 'كيلو', 'availability': 0},
        ],
      },
    ]);
    final push = jsonEncode('2e:{"search_result_count":2,"products":$data,"next":[1]}');
    final html = '<script>self.__next_f.push([1,$push])</script><script>x</script>';
    final l = PriceFetch.panda(src('panda'), html)!;
    expect(l.map((o) => (o.title, o.price)), [('المراعي "زبادي" [كامل] الدسم 1 كجم', 750), ('طماطم 500 جرام', 599)]);
    expect((l.first.url, l.first.image), ('https://panda.sa/ar/p/7', 'https://i/7.jpg'));
    expect(PriceFetch.panda(src('panda'), '<html></html>'), isNull);
  });

  test('Danube and Tamimi: what is out of stock is left out', () {
    final d = PriceFetch.danube(
      src('danube'),
      jsonEncode({
        'hits': [
          {
            'full_name_ar': 'عدس أحمر ٨٠٠غرام',
            'price': 13.99,
            'url_ar': '/products/a',
            'in_stock': true,
            'image': 'https://i',
          },
          {'full_name_ar': 'عدس', 'price': 1, 'url_ar': '/products/b', 'in_stock': false},
        ],
      }),
    )!;
    expect(d.map((o) => (o.title, o.price, o.url)), [('عدس أحمر ٨٠٠غرام', 1399, 'https://danube.sa/ar/products/a')]);
    final t = PriceFetch.tamimi(
      src('tamimi'),
      jsonEncode({
        'response': {
          'results': [
            {
              'value': 'Yoghurt Full Fat',
              'data': {
                'brand': 'Al Safi',
                'variant': '5 + 1 free x 120g',
                'url': 'https://t/1',
                'price': {'V152': 9.95},
                'net_price': {'V152': 8.95},
                'in_stock': {'V152': true},
              },
            },
          ],
        },
      }),
    )!;
    expect((t.single.title, t.single.price), ('Al Safi Yoghurt Full Fat 6 x 120g', 895));
  });

  test('Nahdi: the answer in its page, as data or inside a script', () {
    final hits = jsonEncode([
      {
        'name': 'فيدروب فيتامين د  15 مل نقط',
        'price': {
          'SAR': {'default': 9.3},
        },
        'sku': '100033758',
        'url': 'https://ecombe.nahdionline.com/ar/vidrop-oral-drop',
        'image_url': 'https://i/v.jpg',
        '_x': 'a ] "b" [',
      },
    ]);
    final plain = '<script>window[1]={"results":[{"hits":$hits,"nbHits":1}]}</script>';
    final pushed = '<script>self.__next_f.push([1,${jsonEncode('{"results":[{"hits":$hits,"nbHits":1}]}')}])</script>';
    for (final html in [plain, pushed]) {
      final o = PriceFetch.nahdi(src('nahdi'), html)!.single;
      expect((o.title, o.price), ('فيدروب فيتامين د 15 مل نقط', 930));
      expect(o.url, 'https://www.nahdionline.com/ar-sa/vidrop-oral-drop/pdp/100033758');
    }
    expect(PriceFetch.nahdi(src('nahdi'), '<html></html>'), isNull);
  });

  test('medicines go to pharmacies, care products to beauty shops as well', () {
    Set<String> at(String place) => {
      for (final s in PriceSource.defaults)
        if (PriceWant('k', 'x', place: place).searchedAt(s)) s.id,
    };
    final medicine = at('صيدلية يحيى'), care = at('العناية بالجسم العناية بالشعر'), food = at('طعام الألبان');
    expect(medicine, containsAll(['nahdi', 'dawaa', 'whites', 'google', 'amazon']));
    expect(medicine.intersection({'panda', 'danube', 'tamimi', 'carrefour', 'goldenscent'}), isEmpty);
    expect(care, containsAll(['nahdi', 'goldenscent', 'niceone', 'panda']));
    expect(food.intersection({'nahdi', 'goldenscent'}), isEmpty);
    expect(at('الأدوات المنزلية العناية بالأرضيات'), food);
    // Added once to a list saved before they were known.
    final old = PriceSource.defaults.where((s) => s.kind != 'pharmacy' && s.kind != 'care').toList();
    expect(PriceSource.renewed(old).length, PriceSource.defaults.length);
    final less = PriceSource.defaults.where((s) => s.id != 'dawaa').toList();
    expect(PriceSource.renewed(less).length, less.length);
  });

  test('Amazon: name without «ممول», the price now and not the old one', () {
    const html =
        '<div data-asin="B0BNC2N3J7" data-component-type="s-search-result" class="x">'
        '<img class="s-image" src="https://i/a.jpg?a=1&amp;b=2" alt="الإعلان المدعوم - نادا زبادي يوناني 360 جرام"/>'
        '<span class="a-price" data-a-size="xl"><span class="a-offscreen">‏8.50 ر.س.‏</span></span>'
        '<span class="a-price" data-a-strike="true"><span class="a-offscreen">‏12.00 ر.س.‏</span></span></div>';
    final o = PriceFetch.amazon(src('amazon'), html)!.single;
    expect((o.title, o.price, o.url), ('نادا زبادي يوناني 360 جرام', 850, 'https://www.amazon.sa/dp/B0BNC2N3J7'));
    expect(o.image, 'https://i/a.jpg?a=1&b=2');
    expect(PriceFetch.amazon(src('amazon'), '<html>robot</html>'), isNull);
  });

  test('a shop that fails is asked again once, and left alone after three times', () async {
    var asked = 0;
    PriceFetch.fake = (u, b) async {
      asked++;
      throw const FormatException();
    };
    for (var i = 0; i < 5; i++) {
      expect(await PriceFetch.search(src('panda'), 'x'), isNull);
    }
    expect(asked, 6);
  });

  test('tissues in several boxes count together', () {
    expect(sizeOf('فاين مناديل 10 × 150 منديل')!.total, 1500);
    expect(sizeOf('بيض 30 حبة')!.total, 30);
  });

  group('guide', () {
    const beans = PriceGuide(
      'فاصوليا',
      ar: 'فاصوليا بيضاء',
      en: 'white beans',
      must: ['فاصوليا|beans'],
      not: 'خضراء|صلصه|معلب|coffee',
      low: 5,
      high: 34,
      unit: 'kg',
      from: 400,
      to: 2500,
      form: 'f:dry',
    );
    const want = PriceWant('k', 'فاصوليا', guide: beans);

    test('goes to a file and back; another file is refused', () {
      final back = PriceGuide.read(PriceGuide.write(const [beans]));
      expect(back['فاصوليا']!.toJson(), beans.toJson());
      expect(() => PriceGuide.read('{"a":1}'), throwsFormatException);
      expect(() => PriceGuide.read('PK'), throwsFormatException);
    });

    test('its words are searched, and nonsense prices and sizes are left out', () {
      expect((want.query, want.latinQuery), ('فاصوليا بيضاء', 'white beans'));
      final kept = PriceMemory.autoRecords(want, const [
        PriceOffer('p', 'برايسنا', 'فاصوليا 2 حبة', 24700, ''),
        PriceOffer('p', 'أ', 'فاصوليا بيضاء 800 جم', 699, ''),
        PriceOffer('p', 'ب', 'فاصوليا بيضاء 5 كجم', 4000, ''),
        PriceOffer('p', 'ج', 'فاصوليا خضراء 800 جم', 400, ''),
        PriceOffer('p', 'د', 'White Kidney Beans 500g', 650, ''),
      ], DateTime(2026));
      expect(kept.map((r) => r.store).toSet(), {'أ', 'د'});
    });

    test('a brand he wrote his way is found the way shops write it', () {
      const g = PriceGuide(
        'شابورة',
        ar: 'شابورة',
        en: 'rusk',
        must: ['شابوره|rusk'],
        brands: {'سمراء': 'بر|سمراء|brown', 'فارلين': 'فارلين|farlin'},
      );
      final w = PriceWant('k', 'شابورة', brand: 'سمراء', guide: PriceGuide.read(PriceGuide.write(const [g]))['شابوره']);
      expect((w.query, w.latinQuery), ('شابورة بر', 'rusk brown'));
      expect(matchOf(w, 'قراميش شابورة بر 375 جم'), PriceMatch.exact);
      expect(matchOf(w, 'شابورة بيضاء 375 جم'), PriceMatch.other);
    });

    test('nappies are counted in pieces, whatever weight they are for', () {
      const g = PriceGuide('حفاظات', must: ['حفاضات'], unit: 'pc', low: 0.3, high: 2.2, from: 18, to: 300);
      final kept = PriceMemory.autoRecords(const PriceWant('k', 'حفاظات', guide: g), const [
        PriceOffer('p', 'أ', 'حفاضات مقاس 4 84 قطعة', 8399, ''),
        PriceOffer('p', 'ب', 'حفاضات 9 كجم', 8000, ''),
        PriceOffer('p', 'ج', 'حفاضات 14 كجم', 9000, ''),
      ], DateTime(2026));
      expect(kept.map((r) => r.store), ['أ']);
    });

    test('the size worn: only nappies of that size', () {
      expect(
        [
          for (final t in [
            'بامبي حفاضات أطفال مقاس ٤ كبير (٨-١٦ كيلو) ٦٢حفاضة',
            'بيبي جوي مقاس +٤ كبير بلس (١٢-٢١ كيلو) ٤٤حفاضة',
            'ميجا مقاس كبير (4+) 70 حفاضة',
            'Baby joy | Size 5 | Weight 14 - 25 Kg 66 diapers',
            'مقاس كبير 8-16 كيلو',
            'قفازات مقاس L كبير 100 حبة',
          ])
            fitOf(t),
        ],
        ['4', '4+', '4+', '5', null, null],
      );
      const g = PriceGuide('حفاظات', ar: 'حفاضات', en: 'diapers', must: ['حفاضات|diapers'], unit: 'pc');
      for (final size in ['مقاس 4', '4', '٤']) {
        final w = PriceWant('k', 'حفاظات', size: size, ownSize: size, guide: g);
        expect(w.query, startsWith('حفاضات مقاس'));
        expect(w.latinQuery, 'diapers size 4');
        expect(matchOf(w, 'حفاضات مقاس 4 84 قطعة'), PriceMatch.exact);
        expect(matchOf(w, 'حفاضات مقاس 1 124 قطعة'), isNot(PriceMatch.exact));
      }
    });

    test('a kind picked by hand is not ruled out by it', () {
      const can = 'لونا فاصوليا معلب 400 جم';
      expect(matchOf(want, can), PriceMatch.kind);
      expect(matchOf(want.copyWith(filter: const PriceFilter(['f:canned'], null, [])), can), PriceMatch.exact);
    });
  });

  test('a store with only old prices does not look cheaper', () {
    final now = DateTime.now(), old = now.subtract(const Duration(days: 60));
    final prices = {
      'a': [PriceRecord('بنده', 'x', 600, '', now), PriceRecord('التميمي', 'x', 300, '', old)],
      'b': [PriceRecord('التميمي', 'y', 500, '', old)],
    };
    final r = priceBasket(
      const [BasketLine('a', 'a', 1), BasketLine('b', 'b', 1)],
      (k) => prices[k]!,
      old: (r) => r.at == old,
    );
    expect(r.cheapest.total, 1100); // old only where there is nothing newer
    expect(r.singles.firstWhere((p) => p.stores.single == 'التميمي').whole(r.cheapest), 1100);
  });
}
