import '../util/format.dart';

/// What the words of a shop's product title mean: which name it carries, in what
/// form it is sold (dry, canned, frozen, fresh), what is only made with it, and
/// which words are most likely a brand. A small dictionary, no network.

const _digits = '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹';

/// [s] with Arabic digits written 0-9, «٫» as «.».
String latinDigits(String s) {
  final b = StringBuffer();
  for (final c in s.runes) {
    final ch = String.fromCharCode(c);
    final i = _digits.indexOf(ch);
    b.write(i >= 0 ? '${i % 10}' : (ch == '٫' ? '.' : (ch == '٬' ? ',' : ch)));
  }
  return b.toString();
}

final _notWord = RegExp(r'[^a-z0-9\u0621-\u064A]+');
final _arabic = RegExp(r'[\u0621-\u064A]');
final _digit = RegExp(r'\d');

final _tokenCache = <String, List<String>>{};

/// The words of a title, folded, codes and numbers included.
List<String> titleTokens(String title) {
  final had = _tokenCache[title];
  if (had != null) return had;
  if (_tokenCache.length > 3000) _tokenCache.clear();
  return _tokenCache[title] = foldAr(latinDigits(title).replaceAll('ـ', ''))
      .split(_notWord)
      .where((w) => w.length >= 2)
      .toList();
}

/// The words of a title: no numbers or codes.
List<String> titleWords(String title) => titleTokens(title).where((w) => !_digit.hasMatch(w)).toList();

/// A folded word without «ال» and its feminine or plural ending: «القشطه» → «قشط».
String rootOf(String w) {
  if (!_arabic.hasMatch(w)) return w;
  var r = w;
  for (final p in const ['وال', 'بال', 'لل', 'ال']) {
    if (r.startsWith(p) && r.length - p.length >= 2) {
      r = r.substring(p.length);
      break;
    }
  }
  if (r == 'لبنه') return r; // not «لبن»
  for (final e in const ['ات', 'ه', 'ا']) {
    if (r.endsWith(e) && r.length - e.length >= 3) return r.substring(0, r.length - e.length);
  }
  return r;
}

/// Other names shops use for the same thing.
const _same = [
  'فاصوليا|فاصوليه|beans|bean',
  'عدس|lentils|lentil',
  'حمص|chickpeas|chickpea|chick peas',
  'فول|fava beans|foul|broad beans',
  'بازلاء|بازيلا|بازلا|بزاليا|peas',
  'لوبيا|black eyed',
  'ارز|رز|rice',
  'معكرونه|مكرونه|باستا|سباغيتي|pasta|macaroni|spaghetti',
  'اندومي|indomie|نودلز|noodles',
  'دقيق|طحين|flour',
  'شابوره|rusk',
  'خبز|توست|bread|toast',
  'خميره|yeast',
  'كورن فليكس|كورن فلكس|corn flakes|cornflakes',
  'بسكويت|بسكوت|biscuits|biscuit|cookies',
  'سكر|sugar',
  'عسل|honey',
  'مربي|jam',
  'كاكاو|cocoa',
  'فانيليا|فانيلا|vanilla',
  'طحنيه|طحينيه|حلاوه طحينيه|halawa|halva',
  'زبادي|روب|يوغرت|yoghurt|yogurt',
  'لبن|laban',
  'حليب|milk',
  'بودره|بودر|مجفف|باودر|powder',
  'طازج|fresh',
  'مكثف|condensed',
  'قشطه|قشده|قيمر|qashta|ashta|cream|sterilized cream|thick cream|breakfast cream|table cream',
  'زبده|butter',
  'سمن|ghee',
  'جبنه|جبن|اجبان|cheese',
  'موزيرلا|موزاريلا|موتزاريلا|mozzarella',
  'مثلثات|triangles|triangle',
  'مربعات|مكعبات|squares|portions',
  'سايله|كريمي|قابله للدهن|spread|cream cheese',
  'بيض|eggs|egg',
  'دجاج|فراخ|chicken',
  'لحمه|لحم|beef|meat',
  'مفرومه|مفروم|minced|mince',
  'بقر|بقري|عجل|عجالي|beef|veal',
  'غنم|غنمي|ضان|حري|lamb|mutton',
  'سمك|fish',
  'فيليه|fillet|fillets',
  'تونه|تونا|tuna',
  'زيت|oil',
  'ذره|corn',
  'زيتون|olive|olives',
  'سمسم|sesame',
  'كاتشب|كتشب|كاتشاب|ketchup',
  'مايونيز|mayonnaise|mayo',
  'صلصه|معجون طماطم|tomato paste|sauce',
  'خل|vinegar',
  'ملح|salt',
  'فلفل|فلفليه|pepper|capsicum',
  'كزبره|coriander',
  'قرفه|cinnamon',
  'كمون|cumin',
  'زبيب|raisins|raisin',
  'فشار|popcorn',
  'فراوله|strawberry|strawberries',
  'منقه|منجا|مانجو|مانجا|mango',
  'مجمد|frozen',
  'قهوه|coffee',
  'شاي|tea',
  'كركديه|hibiscus',
  'ماء|مياه|مويه|water',
  'طماطم|بندوره|tomatoes|tomato',
  'بطاطس|بطاطا|potatoes|potato',
  'بصل|onions|onion',
  'خيار|cucumber|cucumbers',
  'جزر|carrots|carrot',
  'موز|bananas|banana',
  'تفاح|apples|apple',
  'برتقال|oranges|orange',
  'ليمون|lemons|lemon',
  'ملوخيه|molokhia',
  'باميه|okra',
  'باذنجان|eggplant',
  'كوسه|كوسا|zucchini|marrow',
  'مناديل|محارم|tissues|tissue',
  'مبلله|wipes|wet',
  'شامبو|shampoo',
  'بلسم|conditioner',
  'صابون|soap',
  'معجون|toothpaste',
  'غسيل|detergent|laundry',
  'مسحوق|بودره|powder',
  'كلور|مبيض|bleach|clorox',
  'مزيل|deodorant',
  'قمامه|نفايات|زباله|garbage|trash',
  'قفازات|gloves',
  'فحم|charcoal',
  // The variants below, so «بيضاء» in a name finds «أبيض».
  'احمر|حمراء|red',
  'اخضر|خضراء|green',
  'اصفر|صفراء|yellow',
  'ابيض|بيضاء|white',
  'اسود|سوداء|black',
  'بني|سمراء|اسمر|brown',
];

final _groups = {
  for (final g in _same)
    for (final w in g.split('|'))
      if (!w.contains(' ')) rootOf(foldAr(w)): <String>{},
};
bool _groupsReady = false;

Set<String> _othersOf(String root) {
  if (!_groupsReady) {
    for (final g in _same) {
      final all = [for (final w in g.split('|')) w.contains(' ') ? _line(foldAr(w).split(' ')) : rootOf(foldAr(w))];
      for (final w in all) {
        _groups[w]?.addAll(all);
      }
    }
    _groupsReady = true;
  }
  return _groups[root] ?? {root};
}

/// Words side by side, for finding phrases: « حلاو طحيني ».
String _line(Iterable<String> words) => ' ${words.map(rootOf).join(' ')} ';

bool _hit(String root, String alt) => root == alt || alt.length >= 4 && root.startsWith(alt);

/// Where [word] of a product's name stands in a title's words (-1 = nowhere).
int _whereIs(String word, List<String> tokens) {
  var first = -1;
  for (final alt in _othersOf(rootOf(word))) {
    var at = -1;
    if (alt.startsWith(' ')) {
      final i = _line(tokens).indexOf(alt);
      if (i >= 0) at = ' '.allMatches(_line(tokens).substring(0, i + 1)).length - 1;
    } else {
      at = tokens.indexWhere((t) => _hit(rootOf(t), alt));
    }
    if (at >= 0 && (first < 0 || at < first)) first = at;
  }
  return first;
}

bool hasPhrase(List<String> tokens, String phrases) {
  final line = _line(tokens);
  return phrases.split('|').any((p) => line.contains(_line(foldAr(p).split(' '))));
}

/// Forms a product is sold in, and the words that say so.
enum PriceForm {
  dry('حبوب', 'حب|حبوب|جاف|جافه|يابس|dry|dried'),
  canned(
    'معلب',
    'معلب|معلبه|معلبات|علبه|علب|مدمس|مطبوخ|جاهز|جاهزه|صلصه|محلول|في ماء|ماء وملح|canned|can|tin|in sauce|in brine|in water|baked',
  ),
  frozen('مجمد', 'مجمد|مجمده|مثلج|frozen'),
  fresh('طازج', 'طازج|طازجه|fresh');

  final String label;
  final String words;
  const PriceForm(this.label, this.words);

  String get id => 'f:$name';
}

/// What the person said a word is: folded word → «b» a brand, «k» a kind,
/// «x» neither. It wins over what the app understood. Set by PriceMemory.
Map<String, String> wordRoles = {};

/// The words given [role].
Iterable<String> wordsAs(String role) => [
  for (final e in wordRoles.entries)
    if (e.value == role) e.key,
];

/// Whether [token] is part of a brand he named.
bool _saidBrand(String token) => wordsAs('b').any((b) => b.split(' ').map(rootOf).contains(rootOf(token)));

/// Differences between products of the same name.
const _variants = {
  'red': ('أحمر', 'احمر|حمراء|red'),
  'green': ('أخضر', 'اخضر|خضراء|green'),
  'yellow': ('أصفر', 'اصفر|صفراء|yellow'),
  'brown': ('بني', 'بني|بنيه|سمراء|اسمر|brown'),
  'white': ('أبيض', 'ابيض|بيضاء|white'),
  'black': ('أسود', 'اسود|سوداء|black'),
  'full': ('كامل الدسم', 'كامل الدسم|full fat|full cream'),
  'low': ('قليل الدسم', 'قليل الدسم|low fat'),
  'skim': ('خالي الدسم', 'خالي الدسم|fat free|skimmed'),
  'basmati': ('بسمتي', 'بسمتي|basmati'),
  'split': ('مجروش', 'مجروش|مجروشه|split'),
  'ground': ('مطحون', 'مطحون|مطحونه|ناعم|ground'),
  'organic': ('عضوي', 'عضوي|عضويه|organic'),
  'cooking': ('للطبخ', 'للطبخ|طبخ|طهي|للطهي|cooking'),
};

/// Whether two titles say opposite things: another colour, or another fat.
bool titlesClash(String a, String b) {
  final ta = titleTokens(a), tb = titleTokens(b);
  for (final group in const [
    ['red', 'green', 'yellow', 'brown', 'white', 'black'],
    ['full', 'low', 'skim'],
  ]) {
    Set<String> of(List<String> t) => {
      for (final g in group)
        if (hasPhrase(t, _variants[g]!.$2)) g,
    };
    final x = of(ta), y = of(tb);
    if (x.isNotEmpty && y.isNotEmpty && x.intersection(y).isEmpty) return true;
  }
  return false;
}

/// Things that are made with a product, or go with it: a title that begins with
/// one of them is that thing.
final _things = {
  for (final w
      in ('بسبوسه|كيك|كعك|كنافه|معمول|بسكويت|بسكوت|ويفر|كوكيز|كرواسون|فطيره|فطاير|بيتزا|سمبوسه|سمبوسك|ساندويتش|برجر|'
              'شوربه|حساء|سلطه|مرق|مرقه|شوكولاته|شوكولا|شوكولاطه|ايسكريم|بوظه|حلاوه|حلوي|حلويات|بودنج|كاسترد|جيلي|عصير|مشروب|شراب|'
              'صلصه|صوص|معجون|كاتشب|مايونيز|زيت|خل|ملح|بهارات|توابل|خلطه|رقايق|شيبس|بطاطس|خبز|توست|مربي|عسل|كريم|شامبو|صابون|لوشن|'
              'زبده|سمن|جبن|جبنه|لبنه|لبن|زبادي|حليب|قهوه|شاي|كابتشينو|مكسرات|مكرونه|معكرونه|باستا|نودلز|ارز|رز|دقيق|طحين|تمر|رطب|'
              'لحم|دجاج|سمك|تونه|بيض|فلافل|بذور|بذره|شتله|سماد|طاحونه|مطحنه|جهاز|ماكينه|مكينه|اله|اداه|وعاء|حافظه|ملعقه|كوب|طبق|صحن|قدر|'
              'لعبه|العاب|كتاب|عطر|بخور|شمعه|معطر|غطاء|كيس|حقيبه|قطط|كلاب|مكمل|كبسولات|اقراص|ماسك|سيروم|غسول|بلسم|مزيل|منظف|مناديل|'
              'cake|biscuit|biscuits|cookies|soup|chocolate|juice|shampoo|lotion|soap|seeds|toy|candle|perfume|mask|grinder|mill|basbousa')
          .split('|'))
    rootOf(foldAr(w)),
};

/// Words after a name that make it something else («زبدة الفول», «فول سوداني», «ماء ورد»).
const _butNot = {
  'قشطه': 'milk|powder|ice|whipping|whipped|cooking|sour|cheese|cake|cakes|biscuit|biscuits|cookies|wafer|topping|soup|mushroom|chicken|hair|face|hand|body|shaving|caramel|cracker|crackers',
  'زبده': 'فول|فستق|لوز|كاكاو|شيا|peanut|shea|cocoa',
  'فول': 'سوداني|صويا|peanut|soy',
  'فاصوليا': 'coffee|قهوه|jelly|vanilla',
  'حليب':
      'جوز|لوز|صويا|شوفان|مكثف|مبخر|مجفف|بودره|رضع|اطفال|شوكولاته|فراوله|موز|coconut|almond|soy|oat|powder|condensed',
  'ماء': 'ورد|زهر|غريب|جوز|بديل|لقاح|rose|coconut|gripe',
  'ملح': 'ليمون|حمام|انجليزي|bath',
  'سكر': 'نبات|ستيفيا|بديل|فانيليا|stevia',
  'طماطم': 'معجون|مقشر|مقشره|كاتشب|paste|peeled|ketchup',
  'بطاطس': 'حلوه|sweet',
  'موز': 'بودنج|حليب|pudding|milk|wafer',
  'برتقال': 'عصير|نكتار|شراب|juice|nectar|drink',
  'بطيخ': 'علكه|gum|cigarette|cigarettes|liquid|vape|nicotine',
  'عنب': 'ورق|عصير|leaves|juice',
  'دجاج': 'قوانص|كبده|gizzard|gizzards|liver|مرق|مرقه|نكهه|بنكهه|ناجت|flavour|flavor|stock',
  'بيض': 'شوكولاته|لعبه|مفاجات|chocolate',
  'ليمون': 'ملح|عصير|نكهه|بنكهه|juice',
  'ارز': 'خل|نودلز|vinegar|noodles',
  'ذره': 'نشا|فشار|starch',
  'لبن': 'بودره|عيران',
};

final _legumes = {
  for (final w in const ['فاصوليا', 'فاصوليه', 'عدس', 'حمص', 'فول', 'بازلا', 'بازيلا', 'لوبيا', 'بقوليات'])
    rootOf(foldAr(w)),
};

/// Makers whose beans and peas come in cans.
const _canners =
    'هاينز|لونا|قودي|العلالي|هالي|كاليفورنيا|فرشلي|ديليز|heinz|luna|goody|al alali|california|del monte|freshly';

/// Name words that shops often leave out.
final _optional = {
  for (final w in const ['قمح', 'طعام', 'منزلي', 'منتجات', 'انواع', 'او', 'من', 'مع', 'في']) rootOf(foldAr(w)),
};

/// How a product of the list is recognised in titles.
class ProductSense {
  /// The words of its name that a title must have.
  final List<String> words;

  /// The form it is wanted in when none is picked (null = any).
  final PriceForm? form;
  final bool legume;
  const ProductSense._(this.words, this.form, this.legume);

  static final _cache = <String, ProductSense>{};

  /// From its name and where it is on the list: «فاصوليا» under «الحبوب
  /// والبقوليات» is dry, «تونة (معلبات)» is canned, a vegetable is fresh.
  factory ProductSense(String name, String place, {String form = ''}) {
    final id = '$name|$place|$form';
    final had = _cache[id];
    if (had != null) return had;
    if (_cache.length > 500) _cache.clear();
    final main = name.replaceAll(RegExp(r'\([^)]*\)?'), ' ').trim();
    final tokens = titleWords(main.isEmpty ? name : main);
    bool says(PriceForm f) => hasPhrase(titleTokens(name), f.words);
    final legume = tokens.any((t) => _legumes.contains(rootOf(t)));
    final where = foldAr(place);
    final PriceForm? said;
    if (form.isNotEmpty) {
      said = PriceForm.values.where((f) => f.id == form).firstOrNull;
    } else if (says(PriceForm.frozen)) {
      said = PriceForm.frozen;
    } else if (hasPhrase(titleTokens(name), 'معلب|معلبه|معلبات|canned')) {
      said = PriceForm.canned;
    } else if (legume) {
      said = where.contains('معلبات') && !where.contains('بقوليات') ? PriceForm.canned : PriceForm.dry;
    } else if (RegExp('خضروات|خضراوات|خضار').hasMatch(where)) {
      said = PriceForm.fresh;
    } else {
      said = null;
    }
    final formWords = said == null || said == PriceForm.fresh
        ? const <String>{}
        : said.words.split('|').map((w) => rootOf(foldAr(w)));
    final words = [
      for (final t in tokens)
        if (!formWords.contains(rootOf(t)) && !_optional.contains(rootOf(t))) t,
    ];
    return _cache[id] = ProductSense._(words.isEmpty ? tokens : words, said, legume);
  }

  bool has(String word, String title) => _whereIs(word, titleTokens(title)) >= 0;
  bool hasSome(String title) => words.isEmpty || words.any((w) => has(w, title));
  bool hasAll(String title) => words.every((w) => has(w, title));

  /// Where the name begins in a title's words.
  int _start(List<String> tokens) {
    final at = [for (final w in words) _whereIs(w, tokens)].where((i) => i >= 0);
    return at.isEmpty ? -1 : at.reduce((a, b) => a < b ? a : b);
  }

  bool _own(String token) => words.any((w) => _othersOf(rootOf(w)).any((alt) => _hit(rootOf(token), alt)));

  /// Whether [title] is something else: made with it («بسبوسة قشطة»), or only
  /// sharing its name («فول سوداني»).
  bool isOther(String title) {
    final tokens = titleTokens(title);
    final at = _start(tokens);
    if (at < 0) return false;
    final before = tokens.take(at).toList();
    if (before.any((t) => _things.contains(rootOf(t)) && !_own(t) && !_saidBrand(t))) return true;
    // «كرواسون لوزين بالقشطة»: with it, not it.
    if (before.isNotEmpty && RegExp(r'^(بال|بنكه)').hasMatch(tokens[at])) return true;
    for (final w in words) {
      for (final e in _butNot.entries) {
        if (!_othersOf(rootOf(foldAr(e.key))).contains(rootOf(w))) continue;
        for (final x in e.value.split('|')) {
          final r = rootOf(foldAr(x));
          if (tokens.any((t) => rootOf(t) == r) && !words.any((own) => _othersOf(rootOf(own)).contains(r))) return true;
        }
      }
    }
    return false;
  }

  /// The form [title] says it is in; for pulses also guessed from cans' sizes
  /// and makers. null = not said.
  PriceForm? formOf(String title, {double? grams}) {
    final tokens = titleTokens(title);
    if (hasPhrase(tokens, PriceForm.frozen.words)) return PriceForm.frozen;
    if (!legume) {
      for (final f in [PriceForm.canned, PriceForm.dry]) {
        if (form != null && hasPhrase(tokens, f.words)) return f;
      }
      return hasPhrase(tokens, PriceForm.fresh.words) ? PriceForm.fresh : null;
    }
    if (hasPhrase(tokens, PriceForm.dry.words)) return PriceForm.dry;
    if (hasPhrase(tokens, PriceForm.canned.words)) return PriceForm.canned;
    if (hasPhrase(tokens, 'طازج|طازجه|فرنسيه|fresh|french|green beans|فاصوليا خضراء')) return PriceForm.fresh;
    if (hasPhrase(tokens, _canners)) return PriceForm.canned;
    if (grams != null &&
        (grams >= 195 && grams <= 245 || grams >= 375 && grams <= 455 || grams >= 530 && grams <= 600)) {
      return PriceForm.canned;
    }
    return null;
  }

  /// Whether a title in form [found] is what is wanted when nothing is picked.
  bool usual(PriceForm? found) => form == null || found == form || found == null && form != PriceForm.frozen;

  /// The words before the name that are no known thing: most likely the brand.
  String? brandGuess(String title, bool Function(String token) skip) {
    final tokens = titleTokens(title);
    final at = _start(tokens);
    if (at <= 0) return null;
    final latin = !words.any(_arabic.hasMatch);
    final out = <String>[];
    for (final t in tokens.take(at)) {
      final plain =
          !_digit.hasMatch(t) &&
          t.length > 2 &&
          (latin || _arabic.hasMatch(t)) &&
          !_things.contains(rootOf(t)) &&
          !{'k', 'x'}.contains(wordRoles[t]) &&
          !skip(t);
      if (plain) {
        out.add(t);
        if (out.length == 2) break;
      } else if (out.isNotEmpty) {
        break;
      }
    }
    return out.isEmpty ? null : out.join(' ');
  }
}

/// Whether [title] fits the kinds picked: any of the forms, and any of the variants.
bool fitsPicked(ProductSense sense, List<String> picked, String title, {double? grams}) {
  final forms = picked.where((p) => p.startsWith('f:')).toList();
  final variants = picked.where((p) => p.startsWith('v:') || p.startsWith('w:')).toList();
  final f = sense.formOf(title, grams: grams);
  final formOk = forms.isEmpty
      ? sense.usual(f)
      : forms.contains(f?.id) || f == null && sense.form != null && forms.contains(sense.form!.id) && sense.usual(null);
  return formOk &&
      (variants.isEmpty ||
          variants.any(
            (v) => switch (v.startsWith('w:') ? v.substring(2) : _variants[v.substring(2)]?.$2) {
              final words? => hasPhrase(titleTokens(title), words),
              null => false,
            },
          ));
}

/// The words that say a kind.
String kindWords(String id) => id.startsWith('f:')
    ? PriceForm.values.where((f) => f.id == id).firstOrNull?.words ?? ''
    : id.startsWith('w:')
    ? id.substring(2)
    : _variants[id.substring(2)]?.$2 ?? '';

/// The name of a kind: «معلب», «أحمر».
String kindLabel(String id) => id.startsWith('f:')
    ? PriceForm.values.firstWhere((f) => f.id == id, orElse: () => PriceForm.dry).label
    : id.startsWith('w:')
    ? id.substring(2)
    : _variants[id.substring(2)]?.$1 ?? id;

/// Kinds worth choosing between among [titles] (title → grams): forms when there
/// is more than one, and variants said by two titles or more.
List<String> kindsIn(ProductSense sense, Map<String, double?> titles) {
  final forms = <PriceForm>{?sense.form};
  final seen = <String, int>{};
  for (final e in titles.entries) {
    if (sense.formOf(e.key, grams: e.value) case final f?) forms.add(f);
    final tokens = titleTokens(e.key);
    for (final v in _variants.entries) {
      if (hasPhrase(tokens, v.value.$2)) seen[v.key] = (seen[v.key] ?? 0) + 1;
    }
  }
  final own = {
    for (final v in _variants.entries)
      if (sense.words.any((w) => hasPhrase([w], v.value.$2))) v.key,
  };
  // A kind he said is a brand, or nothing, is not offered.
  bool offered(String label) => !{'b', 'x'}.contains(wordRoles[foldAr(label)]);
  return [
    if (forms.length > 1)
      for (final f in PriceForm.values)
        if (forms.contains(f) && offered(f.label)) f.id,
    for (final v in _variants.keys)
      if ((seen[v] ?? 0) >= 2 && !own.contains(v) && seen[v]! < titles.length && offered(_variants[v]!.$1)) 'v:$v',
    for (final w in wordsAs('k'))
      if (!_variants.values.any((v) => foldAr(v.$1) == w) &&
          !PriceForm.values.any((f) => foldAr(f.label) == w) &&
          titles.keys.any((t) => hasPhrase(titleTokens(t), w)))
        'w:$w',
  ];
}
