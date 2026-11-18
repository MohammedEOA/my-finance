import '../data/models.dart';
import '../data/purchases.dart';
import '../util/format.dart';
import 'app_state.dart';

/// Something one family list has and the other does not: a whole product,
/// or a brand of a product both lists have.
class ListDiff {
  final String from;
  final String to;
  final ShopItem item;
  final List<ShopBrand> brands;

  /// Set when only [brand] is missing: the same product in the other list.
  final ShopItem? target;
  final ShopBrand? brand;
  const ListDiff(this.from, this.to, this.item, this.brands, {this.target, this.brand});

  /// Remembers a choice to leave this difference as it is.
  String get key => brand == null
      ? 'i|$to|${foldAr(item.name)}'
      : 'b|$to|${foldAr(item.name)}|${foldAr(brand!.brand)}|${foldAr(brand!.size)}';
}

/// Comparing the shopping lists of two family spaces, for the owner of both.
extension ListCompare on AppState {
  List<Space> get familySpaces => spaces.where((x) => x.isFamily).toList();

  Set<String> get ignoredDiffs => {...(prefs['list_ignore'] ?? '').split('\n').where((x) => x.isNotEmpty)};

  /// What [from] has that [to] lacks. Ignored differences are left out unless [withIgnored].
  List<ListDiff> listDiffs(String from, String to, {bool withIgnored = false}) {
    final ignored = withIgnored ? <String>{} : ignoredDiffs;
    final mine = allShopItems.where((i) => i.spaceId == from && !isBrandLine(i.id)).toList()
      ..sort(
        (a, b) => a.sectionPos != b.sectionPos
            ? a.sectionPos.compareTo(b.sectionPos)
            : a.subPos != b.subPos
            ? a.subPos.compareTo(b.subPos)
            : a.pos.compareTo(b.pos),
      );
    final theirs = {
      for (final i in allShopItems.where((i) => i.spaceId == to && !isBrandLine(i.id))) foldAr(i.name): i,
    };
    List<ShopBrand> brandsOf(ShopItem i) => allShopBrands.where((b) => b.itemId == i.id).toList();
    String brandKey(ShopBrand b) => '${foldAr(b.brand)}|${foldAr(b.size)}';
    final out = <ListDiff>[];
    for (final i in mine) {
      final other = theirs[foldAr(i.name)];
      if (other == null) {
        final d = ListDiff(from, to, i, brandsOf(i));
        if (!ignored.contains(d.key)) out.add(d);
        continue;
      }
      final have = {for (final b in brandsOf(other)) brandKey(b)};
      for (final b in brandsOf(i)) {
        if (b.brand.trim().isEmpty || have.contains(brandKey(b))) continue;
        final d = ListDiff(from, to, i, [b], target: other, brand: b);
        if (!ignored.contains(d.key)) out.add(d);
      }
    }
    return out;
  }

  /// Copies the difference into the other list.
  Future<void> mergeDiff(ListDiff d) =>
      d.brand != null ? copyBrandTo(d.brand!, d.target!) : copyShopItemTo(d.item, d.brands, d.to);

  /// Hides the difference for good (new products still show).
  Future<void> ignoreDiff(ListDiff d) => setPref('list_ignore', ({...ignoredDiffs, d.key}).join('\n'));

  Future<void> unignoreDiff(ListDiff d) {
    final left = ignoredDiffs..remove(d.key);
    return setPref('list_ignore', left.isEmpty ? null : left.join('\n'));
  }
}
