import 'dart:convert';

import 'models.dart' show dayString;

/// Purchases: the recurring shopping list, its brands, the wishlist and the car.
/// Prices are in halalas like every other amount.

bool _b(Object? v) => v == 1 || v == true;
DateTime? _d(Object? v) => v == null ? null : DateTime.parse(v as String);

/// An extra line of a product bought in a second brand: `<item id>~<brand id>`.
bool isBrandLine(String id) => id.contains('~');

/// «Could not buy it»: kept in requested_by of a product taken off the list, so
/// it reaches the family member who asked with no change on the server (older
/// app versions just ignore it). Form: `!cancel|requester|by|time|reason`.
class ShopCancel {
  final String requester, by, reason;
  final DateTime at;
  const ShopCancel(this.requester, this.by, this.at, this.reason);

  static const _tag = '!cancel|';
  static bool isMark(String v) => v.startsWith(_tag);

  static ShopCancel? parse(String v) {
    if (!isMark(v)) return null;
    final p = v.substring(_tag.length).split('|');
    if (p.length < 4) return null;
    final at = DateTime.tryParse(p[2]);
    return at == null ? null : ShopCancel(p[0], p[1], at, p.sublist(3).join('|'));
  }

  String get mark => '$_tag$requester|$by|${at.toUtc().toIso8601String()}|${reason.replaceAll('\n', ' ')}';
}

/// The product a shopping line belongs to.
String baseShopId(String id) => id.split('~').first;

/// A product bought again and again (from the inventory sheet).
class ShopItem {
  final String spaceId;
  final String id;
  final String name;
  final String section; // e.g. طعام
  final String subsection; // e.g. الألبان ومشتقاتها
  final bool needed; // on the shopping list
  final bool inCart; // picked up during the current trip
  final String qty;
  final String note;
  final int pos; // order inside its section
  final int sectionPos; // order of its section (same for every item of a section)
  final String requestedBy; // username of who put it on the list
  final int subPos; // order of its subsection inside the section
  final int stdQty; // the usual quantity
  final int needQty; // quantity wanted this time (0 = the usual one)
  final String? brandId; // brand picked for this time (null = the preferred one)

  /// The same product under another id (an extra brand line).
  ShopItem copyWithId(String newId) => ShopItem.fromMap({...toMap(), 'id': newId, 'space_id': spaceId});

  int get wantQty => needQty > 0 ? needQty : (stdQty > 0 ? stdQty : 1);

  const ShopItem({
    this.spaceId = '',
    required this.id,
    required this.name,
    this.section = '',
    this.subsection = '',
    this.needed = false,
    this.inCart = false,
    this.qty = '',
    this.note = '',
    this.pos = 0,
    this.sectionPos = 0,
    this.requestedBy = '',
    this.subPos = 0,
    this.stdQty = 1,
    this.needQty = 0,
    this.brandId,
  });

  factory ShopItem.fromMap(Map<String, Object?> m) => ShopItem(
    spaceId: (m['space_id'] as String?) ?? '',
    id: m['id'] as String,
    name: m['name'] as String,
    section: (m['section'] as String?) ?? '',
    subsection: (m['subsection'] as String?) ?? '',
    needed: _b(m['needed']),
    inCart: _b(m['in_cart']),
    qty: (m['qty'] as String?) ?? '',
    note: (m['note'] as String?) ?? '',
    pos: (m['pos'] as int?) ?? 0,
    sectionPos: (m['section_pos'] as int?) ?? 0,
    requestedBy: (m['requested_by'] as String?) ?? '',
    subPos: (m['sub_pos'] as int?) ?? 0,
    stdQty: (m['std_qty'] as int?) ?? 1,
    needQty: (m['need_qty'] as int?) ?? 0,
    brandId: m['brand_id'] as String?,
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'section': section,
    'sub_pos': subPos,
    'std_qty': stdQty,
    'need_qty': needQty,
    'brand_id': brandId,
    'pos': pos,
    'section_pos': sectionPos,
    'requested_by': requestedBy,
    'subsection': subsection,
    'needed': needed ? 1 : 0,
    'in_cart': inCart ? 1 : 0,
    'qty': qty,
    'note': note,
  };

  ShopItem copyWith({
    String? name,
    String? section,
    String? subsection,
    bool? needed,
    bool? inCart,
    String? qty,
    String? note,
    int? pos,
    int? sectionPos,
    String? requestedBy,
    int? subPos,
    int? stdQty,
    int? needQty,
    String? brandId,
    bool clearBrand = false,
  }) => ShopItem(
    spaceId: spaceId,
    id: id,
    name: name ?? this.name,
    section: section ?? this.section,
    subsection: subsection ?? this.subsection,
    needed: needed ?? this.needed,
    inCart: inCart ?? this.inCart,
    qty: qty ?? this.qty,
    note: note ?? this.note,
    pos: pos ?? this.pos,
    sectionPos: sectionPos ?? this.sectionPos,
    requestedBy: requestedBy ?? this.requestedBy,
    subPos: subPos ?? this.subPos,
    stdQty: stdQty ?? this.stdQty,
    needQty: needQty ?? this.needQty,
    brandId: clearBrand ? null : (brandId ?? this.brandId),
  );
}

/// One brand/variant of a product with its price, store and rating.
class ShopBrand {
  final String spaceId;
  final String id;
  final String itemId;
  final String brand;
  final String size; // pack size, e.g. 1 لتر
  final String store;
  final int? price;
  final int? prevPrice; // the price before the last change
  final DateTime? priceDate;
  final int rating; // 0..5
  final String comment;
  final String barcode;
  final bool preferred;

  const ShopBrand({
    this.spaceId = '',
    required this.id,
    required this.itemId,
    required this.brand,
    this.size = '',
    this.store = '',
    this.price,
    this.prevPrice,
    this.priceDate,
    this.rating = 0,
    this.comment = '',
    this.barcode = '',
    this.preferred = false,
  });

  factory ShopBrand.fromMap(Map<String, Object?> m) => ShopBrand(
    spaceId: (m['space_id'] as String?) ?? '',
    id: m['id'] as String,
    itemId: m['item_id'] as String,
    brand: (m['brand'] as String?) ?? '',
    size: (m['size'] as String?) ?? '',
    store: (m['store'] as String?) ?? '',
    price: m['price'] as int?,
    prevPrice: m['prev_price'] as int?,
    priceDate: _d(m['price_date']),
    rating: (m['rating'] as int?) ?? 0,
    comment: (m['comment'] as String?) ?? '',
    barcode: (m['barcode'] as String?) ?? '',
    preferred: _b(m['preferred']),
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'item_id': itemId,
    'brand': brand,
    'size': size,
    'store': store,
    'price': price,
    'prev_price': prevPrice,
    'price_date': priceDate == null ? null : dayString(priceDate!),
    'rating': rating,
    'comment': comment,
    'barcode': barcode,
    'preferred': preferred ? 1 : 0,
  };

  ShopBrand copyWith({bool? preferred, String? id, String? itemId}) => ShopBrand(
    spaceId: spaceId,
    id: id ?? this.id,
    itemId: itemId ?? this.itemId,
    brand: brand,
    size: size,
    store: store,
    price: price,
    prevPrice: prevPrice,
    priceDate: priceDate,
    rating: rating,
    comment: comment,
    barcode: barcode,
    preferred: preferred ?? this.preferred,
  );
}

/// Something to buy once (furniture, gifts…), kept to remember it.
class WishItem {
  final String spaceId;
  final String id;
  final String category;
  final String name;
  final String detail; // notes or a link
  final int? price; // approximate
  final bool bought;
  final DateTime? boughtDate;
  final String requestedBy;
  final int pos; // order inside its category
  final int catPos; // order of its category

  const WishItem({
    this.spaceId = '',
    required this.id,
    required this.category,
    required this.name,
    this.detail = '',
    this.price,
    this.bought = false,
    this.boughtDate,
    this.requestedBy = '',
    this.pos = 0,
    this.catPos = 0,
  });

  factory WishItem.fromMap(Map<String, Object?> m) => WishItem(
    spaceId: (m['space_id'] as String?) ?? '',
    id: m['id'] as String,
    category: (m['category'] as String?) ?? '',
    name: m['name'] as String,
    detail: (m['detail'] as String?) ?? '',
    price: m['price'] as int?,
    bought: _b(m['bought']),
    boughtDate: _d(m['bought_date']),
    requestedBy: (m['requested_by'] as String?) ?? '',
    pos: (m['pos'] as int?) ?? 0,
    catPos: (m['cat_pos'] as int?) ?? 0,
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'category': category,
    'pos': pos,
    'cat_pos': catPos,
    'name': name,
    'detail': detail,
    'price': price,
    'bought': bought ? 1 : 0,
    'bought_date': boughtDate == null ? null : dayString(boughtDate!),
    'requested_by': requestedBy,
  };

  WishItem copyWith({bool? bought, DateTime? boughtDate, bool clearDate = false}) => WishItem(
    spaceId: spaceId,
    id: id,
    category: category,
    name: name,
    detail: detail,
    price: price,
    bought: bought ?? this.bought,
    boughtDate: clearDate ? null : (boughtDate ?? this.boughtDate),
    requestedBy: requestedBy,
    pos: pos,
    catPos: catPos,
  );
}

/// A part of the car serviced every [intervalKm] kilometres and/or [intervalMonths] months.
class CarPart {
  final String spaceId;
  final String id;
  final String name;
  final int? intervalKm;
  final int? intervalMonths;
  final int? price; // usual cost
  final String note;
  final int pos; // the owner's order

  const CarPart({
    this.spaceId = '',
    required this.id,
    required this.name,
    this.intervalKm,
    this.intervalMonths,
    this.price,
    this.note = '',
    this.pos = 0,
  });

  factory CarPart.fromMap(Map<String, Object?> m) => CarPart(
    spaceId: (m['space_id'] as String?) ?? '',
    id: m['id'] as String,
    name: m['name'] as String,
    intervalKm: m['interval_km'] as int?,
    intervalMonths: m['interval_months'] as int?,
    price: m['price'] as int?,
    note: (m['note'] as String?) ?? '',
    pos: (m['pos'] as int?) ?? 0,
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'pos': pos,
    'interval_km': intervalKm,
    'interval_months': intervalMonths,
    'price': price,
    'note': note,
  };
}

/// km: an odometer reading. service: a part was serviced. repair: an emergency repair.
enum CarLogKind { km, service, repair }

class CarLog {
  final String spaceId;
  final String id;
  final CarLogKind kind;
  final String? partId;
  final String title;
  final int? km;
  final DateTime date;
  final int? cost;
  final String note;
  final String? txnId; // the expense recorded for it

  const CarLog({
    this.spaceId = '',
    required this.id,
    required this.kind,
    this.partId,
    this.title = '',
    this.km,
    required this.date,
    this.cost,
    this.note = '',
    this.txnId,
  });

  factory CarLog.fromMap(Map<String, Object?> m) => CarLog(
    spaceId: (m['space_id'] as String?) ?? '',
    id: m['id'] as String,
    kind: CarLogKind.values.byName(m['kind'] as String),
    partId: m['part_id'] as String?,
    title: (m['title'] as String?) ?? '',
    km: m['km'] as int?,
    date: DateTime.parse(m['date'] as String),
    cost: m['cost'] as int?,
    note: (m['note'] as String?) ?? '',
    txnId: m['txn_id'] as String?,
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'kind': kind.name,
    'part_id': partId,
    'title': title,
    'km': km,
    'date': dayString(date),
    'cost': cost,
    'note': note,
    'txn_id': txnId,
  };
}

enum PartState { unknown, ok, near, due }

class PartStatus {
  final CarPart part;
  final CarLog? last;
  final int? nextKm;
  final int? kmLeft; // negative when overdue
  final DateTime? nextDate;
  final PartState state;
  const PartStatus(this.part, this.last, this.nextKm, this.kmLeft, this.nextDate, this.state);
}

/// One product bought on a finished shopping trip (the purchase history).
class ShopPurchase {
  final String spaceId;
  final String id;
  final String itemId;
  final String name;
  final String brand;
  final int qty;
  final String unit;
  final int? price; // unit price of the brand at the time
  final DateTime date;
  final String boughtBy;

  const ShopPurchase({
    this.spaceId = '',
    required this.id,
    required this.itemId,
    required this.name,
    this.brand = '',
    this.qty = 1,
    this.unit = '',
    this.price,
    required this.date,
    this.boughtBy = '',
  });

  factory ShopPurchase.fromMap(Map<String, Object?> m) => ShopPurchase(
    spaceId: (m['space_id'] as String?) ?? '',
    id: m['id'] as String,
    itemId: (m['item_id'] as String?) ?? '',
    name: (m['name'] as String?) ?? '',
    brand: (m['brand'] as String?) ?? '',
    qty: (m['qty'] as int?) ?? 1,
    unit: (m['unit'] as String?) ?? '',
    price: m['price'] as int?,
    date: DateTime.parse(m['date'] as String),
    boughtBy: (m['bought_by'] as String?) ?? '',
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'item_id': itemId,
    'name': name,
    'brand': brand,
    'qty': qty,
    'unit': unit,
    'price': price,
    'date': dayString(date),
    'bought_by': boughtBy,
  };
}

/// A change to a product or a brand of a shared shopping list (who, when,
/// what it was before), kept with the purchase history so the whole family
/// sees it and can bring the old one back. Stored as a history row whose
/// unit starts with `#`: `#del-item`, `#edit-item`, `#del-brand`, `#edit-brand`
/// (`+r` once restored); the row's `brand` holds the state before, as JSON.
class ShopChange {
  final ShopPurchase row;
  const ShopChange(this.row);

  static bool isChange(ShopPurchase p) => p.unit.startsWith('#');

  String get kind => row.unit.substring(1).replaceAll('+r', '');
  bool get restored => row.unit.endsWith('+r');
  bool get deleted => kind.startsWith('del');
  bool get isBrand => kind.endsWith('brand');
  String get name => row.name;
  String get by => row.boughtBy;
  DateTime get at => row.date;

  Map<String, Object?> get data {
    try {
      return (jsonDecode(row.brand) as Map).cast<String, Object?>();
    } catch (_) {
      return const {};
    }
  }

  /// What changed, in words («السعر: 11 ر.س ← 12 ر.س»).
  String get what => (data['what'] as String?) ?? '';
  String get restoredBy => (data['restored_by'] as String?) ?? '';
}
