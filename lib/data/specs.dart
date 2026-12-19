import 'dart:convert';

/// The specs guide of something to buy (laptop, AC…): what it must have
/// (criteria) and the products looked at for it (candidates), each scored on
/// each criterion. Kept as one JSON value a product (meta `spec:<id>`), which
/// goes up to the cloud with the phone's own data, in the personal space.
class SpecProduct {
  final String id;
  final String category;
  final String name;

  /// The wishlist item it is for, if any.
  final String? wishId;
  final List<SpecCriterion> criteria;
  final List<SpecCandidate> candidates;

  /// Questions to answer before paying.
  final List<SpecQuestion> questions;

  const SpecProduct({
    required this.id,
    this.category = '',
    required this.name,
    this.wishId,
    this.criteria = const [],
    this.candidates = const [],
    this.questions = const [],
  });

  factory SpecProduct.fromJson(Map<String, dynamic> m) => SpecProduct(
    id: m['id'] as String,
    category: (m['category'] as String?) ?? '',
    name: (m['name'] as String?) ?? '',
    wishId: m['wishId'] as String?,
    criteria: [for (final c in (m['criteria'] as List?) ?? const []) SpecCriterion.fromJson(_map(c))],
    candidates: [for (final c in (m['candidates'] as List?) ?? const []) SpecCandidate.fromJson(_map(c))],
    questions: [for (final c in (m['questions'] as List?) ?? const []) SpecQuestion.fromJson(_map(c))],
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    if (category.isNotEmpty) 'category': category,
    'name': name,
    'wishId': ?wishId,
    'criteria': [for (final c in criteria) c.toJson()],
    'candidates': [for (final c in candidates) c.toJson()],
    if (questions.isNotEmpty) 'questions': [for (final q in questions) q.toJson()],
  };

  String encode() => jsonEncode(toJson());

  static SpecProduct? decode(String raw) {
    try {
      return SpecProduct.fromJson(_map(jsonDecode(raw)));
    } catch (_) {
      return null;
    }
  }

  SpecProduct copyWith({
    String? category,
    String? name,
    String? wishId,
    bool clearWish = false,
    List<SpecCriterion>? criteria,
    List<SpecCandidate>? candidates,
    List<SpecQuestion>? questions,
  }) => SpecProduct(
    id: id,
    category: category ?? this.category,
    name: name ?? this.name,
    wishId: clearWish ? null : (wishId ?? this.wishId),
    criteria: criteria ?? this.criteria,
    candidates: candidates ?? this.candidates,
    questions: questions ?? this.questions,
  );

  int get totalWeight => criteria.fold(0, (s, c) => s + c.weight);
  int get essentials => criteria.where((c) => c.essential).length;

  /// The scores of [k], as numbers where a number was given.
  Iterable<(SpecCriterion, int)> _scored(SpecCandidate k) sync* {
    for (final c in criteria) {
      final n = int.tryParse(k.scores[c.id] ?? '');
      if (n != null) yield (c, n);
    }
  }

  /// Weighted average of [k]'s scores (1–10) over the criteria it was scored
  /// on; null when none was.
  double? average(SpecCandidate k) {
    var sum = 0, w = 0;
    for (final (c, n) in _scored(k)) {
      sum += n * c.weight;
      w += c.weight;
    }
    return w == 0 ? null : sum / w;
  }

  /// Share of the criteria's weight [k] was scored on (0–1).
  double coverage(SpecCandidate k) {
    final total = totalWeight;
    if (total == 0) return 0;
    return _scored(k).fold(0, (s, e) => s + e.$1.weight) / total;
  }

  /// Essential criteria [k] scored below 6 on.
  List<SpecCriterion> gaps(SpecCandidate k) => [
    for (final (c, n) in _scored(k))
      if (c.essential && n < 6) c,
  ];

  SpecReading reading(SpecCandidate k) {
    if (gaps(k).isNotEmpty) return SpecReading.gap;
    if (coverage(k) < 0.6) return SpecReading.incomplete;
    return SpecReading.comparable;
  }

  /// Candidates best first: comparable ones, then those not fully scored,
  /// then those with a gap; by average inside each.
  List<SpecCandidate> get ranked {
    final list = [...candidates];
    list.sort((a, b) {
      final ra = reading(a).index, rb = reading(b).index;
      if (ra != rb) return ra.compareTo(rb);
      return (average(b) ?? -1).compareTo(average(a) ?? -1);
    });
    return list;
  }

  int? get cheapest {
    final prices = [for (final k in candidates) ?k.price];
    if (prices.isEmpty) return null;
    return prices.reduce((a, b) => a < b ? a : b);
  }

  /// Criteria no candidate has a number for yet.
  int get unscoredCriteria =>
      criteria.where((c) => !candidates.any((k) => int.tryParse(k.scores[c.id] ?? '') != null)).length;
}

enum SpecReading {
  comparable('قابل للمقارنة'),
  incomplete('تقييم غير مكتمل'),
  gap('مستبعد حتى حل الفجوة');

  final String label;
  const SpecReading(this.label);
}

class SpecCriterion {
  final String id;
  final String title;

  /// The spec wanted.
  final String preferred;

  /// Importance: 3 high, 2 medium, 1 low.
  final int weight;

  /// «شرط أساسي» (else «مواصفة مفضلة»).
  final bool essential;
  final String min;
  final String benefit;

  /// Specs to avoid, with their harm.
  final String against;
  final String risks;
  final String verify;
  final String sites;

  const SpecCriterion({
    required this.id,
    required this.title,
    this.preferred = '',
    this.weight = 2,
    this.essential = false,
    this.min = '',
    this.benefit = '',
    this.against = '',
    this.risks = '',
    this.verify = '',
    this.sites = '',
  });

  factory SpecCriterion.fromJson(Map<String, dynamic> m) => SpecCriterion(
    id: m['id'] as String,
    title: (m['title'] as String?) ?? '',
    preferred: (m['preferred'] as String?) ?? '',
    weight: (m['weight'] as num?)?.toInt() ?? 2,
    essential: m['essential'] == true,
    min: (m['min'] as String?) ?? '',
    benefit: (m['benefit'] as String?) ?? '',
    against: (m['against'] as String?) ?? '',
    risks: (m['risks'] as String?) ?? '',
    verify: (m['verify'] as String?) ?? '',
    sites: (m['sites'] as String?) ?? '',
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    if (preferred.isNotEmpty) 'preferred': preferred,
    'weight': weight,
    'essential': essential,
    if (min.isNotEmpty) 'min': min,
    if (benefit.isNotEmpty) 'benefit': benefit,
    if (against.isNotEmpty) 'against': against,
    if (risks.isNotEmpty) 'risks': risks,
    if (verify.isNotEmpty) 'verify': verify,
    if (sites.isNotEmpty) 'sites': sites,
  };

  String get weightLabel => switch (weight) {
    3 => 'مرتفعة',
    1 => 'منخفضة',
    _ => 'متوسطة',
  };
}

class SpecCandidate {
  final String id;
  final String name;
  final String summary;

  /// Price as written («نحو 4,399–6,299 ر.س»), and the lowest as a number (halalas).
  final String priceText;
  final int? price;
  final String source;

  /// How far the source is trusted: A official, B trusted dealer, C needs checking.
  final String trust;

  /// Criterion id → «1»…«10», «NR» (not checked) or «N/A» (does not apply).
  final Map<String, String> scores;

  /// Criterion id → what was found for it.
  final Map<String, String> notes;
  final String updated;

  const SpecCandidate({
    required this.id,
    required this.name,
    this.summary = '',
    this.priceText = '',
    this.price,
    this.source = '',
    this.trust = '',
    this.scores = const {},
    this.notes = const {},
    this.updated = '',
  });

  factory SpecCandidate.fromJson(Map<String, dynamic> m) => SpecCandidate(
    id: m['id'] as String,
    name: (m['name'] as String?) ?? '',
    summary: (m['summary'] as String?) ?? '',
    priceText: (m['priceText'] as String?) ?? '',
    price: (m['price'] as num?)?.toInt(),
    source: (m['source'] as String?) ?? '',
    trust: (m['trust'] as String?) ?? '',
    scores: {for (final e in _map(m['scores'] ?? const {}).entries) e.key: '${e.value}'},
    notes: {for (final e in _map(m['notes'] ?? const {}).entries) e.key: '${e.value}'},
    updated: (m['updated'] as String?) ?? '',
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (summary.isNotEmpty) 'summary': summary,
    if (priceText.isNotEmpty) 'priceText': priceText,
    'price': ?price,
    if (source.isNotEmpty) 'source': source,
    if (trust.isNotEmpty) 'trust': trust,
    'scores': scores,
    'notes': notes,
    if (updated.isNotEmpty) 'updated': updated,
  };

  SpecCandidate copyWith({
    String? name,
    String? summary,
    String? priceText,
    int? price,
    bool clearPrice = false,
    String? source,
    String? trust,
    Map<String, String>? scores,
    Map<String, String>? notes,
    String? updated,
  }) => SpecCandidate(
    id: id,
    name: name ?? this.name,
    summary: summary ?? this.summary,
    priceText: priceText ?? this.priceText,
    price: clearPrice ? null : (price ?? this.price),
    source: source ?? this.source,
    trust: trust ?? this.trust,
    scores: scores ?? this.scores,
    notes: notes ?? this.notes,
    updated: updated ?? this.updated,
  );

  String get trustLabel => switch (trust) {
    'A' => 'A · الشركة أو جهة رسمية',
    'B' => 'B · موزع أو متجر موثوق',
    'C' => 'C · يحتاج تحققاً إضافياً',
    _ => '',
  };
}

class SpecQuestion {
  final String q;
  final String why;
  const SpecQuestion(this.q, [this.why = '']);

  factory SpecQuestion.fromJson(Map<String, dynamic> m) =>
      SpecQuestion((m['q'] as String?) ?? '', (m['why'] as String?) ?? '');

  Map<String, dynamic> toJson() => {'q': q, if (why.isNotEmpty) 'why': why};
}

Map<String, dynamic> _map(Object? o) => Map<String, dynamic>.from(o as Map);
