import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/purchases.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'purchases_common.dart';
import 'widgets.dart';

/// Shopping: the inventory (جرد) of every product, and the list to buy.
class ShopTab extends StatefulWidget {
  const ShopTab({super.key});

  @override
  State<ShopTab> createState() => _ShopTabState();
}

class _ShopTabState extends State<ShopTab> {
  bool _inventory = false;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    if (s.shopItems.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const EmptyHint(icon: Icons.shopping_basket_outlined, text: 'لا توجد أصناف بعد.'),
          FilledButton.icon(
            onPressed: () => editShopItem(context, null),
            icon: const Icon(Icons.add),
            label: const Text('أضف صنفاً'),
          ),
        ],
      );
    }
    final q = _query.trim();
    final base = _inventory ? s.shopItems : s.shoppingList;
    final items = q.isEmpty ? base : base.where((i) => matchesAr(i.name, q) || matchesAr(i.subsection, q)).toList();
    final sections = <String, List<ShopItem>>{};
    for (final i in items) {
      sections.putIfAbsent(i.section.isEmpty ? 'أخرى' : i.section, () => []).add(i);
    }
    final list = s.shoppingList;
    final inCart = list.where((i) => i.inCart).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: SegmentedButton<bool>(
            segments: [
              ButtonSegment(
                value: false,
                icon: const Icon(Icons.shopping_cart_outlined),
                label: Text('قائمة التسوق (${list.length})'),
              ),
              const ButtonSegment(value: true, icon: Icon(Icons.inventory_2_outlined), label: Text('الجرد')),
            ],
            selected: {_inventory},
            onSelectionChanged: (v) => setState(() => _inventory = v.first),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: 'بحث عن صنف',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              IconButton(
                tooltip: 'صنف جديد',
                icon: const Icon(Icons.add_circle_outline),
                onPressed: () => editShopItem(context, null),
              ),
              IconButton(
                tooltip: 'مسح باركود',
                icon: const Icon(Icons.qr_code_scanner),
                onPressed: () => _scan(context),
              ),
              if (!_inventory && list.isNotEmpty)
                IconButton(
                  tooltip: 'مشاركة القائمة',
                  icon: const Icon(Icons.share_outlined),
                  onPressed: () => SharePlus.instance.share(ShareParams(text: s.shoppingListText())),
                ),
            ],
          ),
        ),
        if (_inventory)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'علّم ما نقص من البيت، وسيظهر في قائمة التسوق.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                TextButton.icon(
                  onPressed: () => openShopOrganizer(context),
                  icon: const Icon(Icons.swap_vert),
                  label: const Text('ترتيب وتعديل'),
                ),
              ],
            ),
          ),
        Expanded(
          child: items.isEmpty
              ? EmptyHint(
                  icon: Icons.check_circle_outline,
                  text: _inventory ? 'لا نتائج' : 'قائمة التسوق فارغة.\nافتح «الجرد» وعلّم ما تحتاجه.',
                )
              : ListView(
                  padding: const EdgeInsets.only(bottom: 140),
                  children: [
                    for (final e in sections.entries)
                      _Section(
                        title: e.key,
                        items: e.value,
                        inventory: _inventory,
                        expanded: !_inventory || q.isNotEmpty || sections.length == 1,
                      ),
                  ],
                ),
        ),
        if (!_inventory && list.isNotEmpty)
          Material(
            elevation: 4,
            color: Theme.of(context).colorScheme.surfaceContainer,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('في السلة ${inCart.length} من ${list.length}'),
                        if (s.estimateOf(inCart.isEmpty ? list : inCart) > 0)
                          Text(
                            'تقريباً ${formatMoney(s.estimateOf(inCart.isEmpty ? list : inCart))}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: inCart.isEmpty ? null : () => _finish(context, inCart),
                    icon: const Icon(Icons.done_all),
                    label: const Text('تم الشراء'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _finish(BuildContext context, List<ShopItem> inCart) async {
    final s = context.read<AppState>();
    final r = await askExpense(
      context,
      title: 'تم الشراء (${inCart.length} صنف)',
      help: 'اكتب إجمالي الفاتورة، ويُسجّل مصروفاً واحداً. الأصناف التي في السلة تخرج من القائمة.',
      amount: s.estimateOf(inCart),
      categoryId: s.groceryCategoryId,
      optional: true,
    );
    if (r == null || !context.mounted) return;
    final n = await s.finishShopping(
      amount: r.amount,
      accountId: r.accountId ?? '',
      categoryId: r.categoryId,
      date: r.date,
      note: r.note,
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(r.amount > 0 ? 'سُجّل المصروف وخرج $n صنف من القائمة' : 'خرج $n صنف من القائمة')),
      );
    }
  }

  Future<void> _scan(BuildContext context) async {
    final code = await scanBarcode(context);
    if (code == null || !context.mounted) return;
    final s = context.read<AppState>();
    final b = s.brandByBarcode(code);
    final item = b == null ? null : s.shopItem(b.itemId);
    if (item != null) {
      openShopItem(context, item);
      return;
    }
    // Unknown barcode: attach it to a product.
    final picked = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _PickItemSheet(code: code),
    );
    if (picked == null || !context.mounted) return;
    var target = picked is ShopItem ? picked : null;
    if (picked == 'new') {
      target = await editShopItem(context, null);
    }
    if (target == null || !context.mounted) return;
    await editBrand(context, target.id, null, barcode: code);
    if (context.mounted) openShopItem(context, s.shopItem(target.id) ?? target);
  }
}

class _Section extends StatelessWidget {
  final String title;
  final List<ShopItem> items;
  final bool inventory;
  final bool expanded;
  const _Section({required this.title, required this.items, required this.inventory, required this.expanded});

  @override
  Widget build(BuildContext context) {
    final needed = items.where((i) => i.needed).length;
    return ExpansionTile(
      key: PageStorageKey('$title-$inventory-$expanded'),
      initiallyExpanded: expanded,
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
      subtitle: Text(inventory ? '${items.length} صنف · المطلوب $needed' : '${items.length} صنف'),
      children: [for (final i in items) _ItemTile(i, inventory: inventory)],
    );
  }
}

class _ItemTile extends StatelessWidget {
  final ShopItem item;
  final bool inventory;
  const _ItemTile(this.item, {required this.inventory});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final b = s.mainBrand(item.id);
    final parts = [
      if (item.requestedBy.isNotEmpty && item.requestedBy != s.me && item.needed) 'طلبه ${item.requestedBy}',
      if (item.qty.isNotEmpty) item.qty,
      if (b != null && b.brand.isNotEmpty) b.brand,
      if (b?.size.isNotEmpty ?? false) b!.size,
      if (b?.store.isNotEmpty ?? false) b!.store,
    ];
    final checked = inventory ? item.needed : item.inCart;
    return CheckboxListTile(
      value: checked,
      controlAffinity: ListTileControlAffinity.leading,
      dense: true,
      title: Text(
        item.name,
        style: !inventory && item.inCart
            ? TextStyle(decoration: TextDecoration.lineThrough, color: Theme.of(context).colorScheme.outline)
            : null,
      ),
      subtitle: parts.isEmpty ? null : Text(parts.join(' · ')),
      secondary: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (b?.price != null) Text(formatMoney(b!.price!), style: Theme.of(context).textTheme.bodySmall),
          if (b?.price != null && b?.prevPrice != null && b!.price! > b.prevPrice!)
            const Icon(Icons.arrow_upward, size: 14, color: expenseColor),
          IconButton(
            icon: const Icon(Icons.chevron_left),
            tooltip: 'التفاصيل والماركات',
            onPressed: () => openShopItem(context, item),
          ),
        ],
      ),
      onChanged: (v) => inventory ? s.setNeeded(item, v ?? false) : s.setInCart(item, v ?? false),
    );
  }
}

class _PickItemSheet extends StatefulWidget {
  final String code;
  const _PickItemSheet({required this.code});

  @override
  State<_PickItemSheet> createState() => _PickItemSheetState();
}

class _PickItemSheetState extends State<_PickItemSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final list = s.shopItems.where((i) => _q.isEmpty || matchesAr(i.name, _q)).take(50).toList();
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.7,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('باركود غير مسجّل', style: Theme.of(context).textTheme.titleLarge),
            Text('${widget.code}\nلأي صنف يعود؟', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            TextField(
              autofocus: true,
              decoration: const InputDecoration(hintText: 'ابحث عن الصنف', prefixIcon: Icon(Icons.search)),
              onChanged: (v) => setState(() => _q = v.trim()),
            ),
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('صنف جديد'),
              onTap: () => Navigator.pop(context, 'new'),
            ),
            Expanded(
              child: ListView(
                children: [
                  for (final i in list)
                    ListTile(title: Text(i.name), subtitle: Text(i.section), onTap: () => Navigator.pop(context, i)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- product details ----------------

void openShopItem(BuildContext context, ShopItem item) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => ShopItemScreen(itemId: item.id)));

class ShopItemScreen extends StatelessWidget {
  final String itemId;
  const ShopItemScreen({super.key, required this.itemId});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final item = s.shopItem(itemId);
    if (item == null) return const Scaffold(body: SizedBox());
    final brands = s.brandsOf(item.id);
    return Scaffold(
      appBar: AppBar(
        title: Text(item.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'تعديل',
            onPressed: () => editShopItem(context, item),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'حذف',
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (d) => AlertDialog(
                  title: Text('حذف «${item.name}»؟'),
                  content: const Text('تُحذف معه ماركاته وأسعاره.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
                    FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('حذف')),
                  ],
                ),
              );
              if (ok == true && context.mounted) {
                Navigator.pop(context);
                await s.deleteShopItem(item.id);
              }
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-brand',
        onPressed: () => editBrand(context, item.id, null),
        icon: const Icon(Icons.add),
        label: const Text('ماركة'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('مطلوب (في قائمة التسوق)'),
            value: item.needed,
            onChanged: (v) => s.setNeeded(item, v),
          ),
          Text(
            [
              item.section,
              item.subsection,
              if (item.qty.isNotEmpty) 'الكمية: ${item.qty}',
            ].where((x) => x.isNotEmpty).join(' · '),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (item.note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(item.note)),
          const SizedBox(height: 16),
          Text('الماركات والأسعار', style: Theme.of(context).textTheme.titleMedium),
          if (brands.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text('لم تُضف ماركة بعد. أضف الماركة والسعر والمتجر وتقييمك لها.'),
            ),
          for (final b in brands) _BrandCard(b),
        ],
      ),
    );
  }
}

class _BrandCard extends StatelessWidget {
  final ShopBrand b;
  const _BrandCard(this.b);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final up = b.price != null && b.prevPrice != null && b.price! > b.prevPrice!;
    final down = b.price != null && b.prevPrice != null && b.price! < b.prevPrice!;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => editBrand(context, b.itemId, b),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (b.preferred) const Icon(Icons.favorite, size: 18, color: expenseColor),
                  if (b.preferred) const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      [b.brand, b.size].where((x) => x.isNotEmpty).join(' · '),
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  if (b.price != null) Text(formatMoney(b.price!), style: theme.textTheme.titleSmall),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  StarRating(value: b.rating),
                  const SizedBox(width: 8),
                  if (b.store.isNotEmpty) Expanded(child: Text(b.store, style: theme.textTheme.bodySmall)),
                ],
              ),
              if (up || down)
                Text(
                  '${up ? 'ارتفع' : 'انخفض'} من ${formatMoney(b.prevPrice!)}'
                  '${b.priceDate != null ? ' (آخر تحديث ${formatShortDate(b.priceDate!)})' : ''}',
                  style: TextStyle(color: up ? expenseColor : incomeColor, fontSize: 12),
                ),
              if (b.comment.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(b.comment)),
              if (b.barcode.isNotEmpty) Text('باركود: ${b.barcode}', style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------- forms ----------------

/// Adds or edits a product; returns it once saved.
Future<ShopItem?> editShopItem(BuildContext context, ShopItem? item, {String? section}) =>
    showModalBottomSheet<ShopItem>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ItemForm(item, section: section),
    );

class _ItemForm extends StatefulWidget {
  final ShopItem? item;
  final String? section;
  const _ItemForm(this.item, {this.section});

  @override
  State<_ItemForm> createState() => _ItemFormState();
}

class _ItemFormState extends State<_ItemForm> {
  late final _name = TextEditingController(text: widget.item?.name);
  late final _section = TextEditingController(text: widget.item?.section ?? widget.section);
  late final _sub = TextEditingController(text: widget.item?.subsection);
  late final _qty = TextEditingController(text: widget.item?.qty);
  late final _note = TextEditingController(text: widget.item?.note);
  late bool _needed = widget.item?.needed ?? true;
  String? _error;

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'اكتب اسم الصنف');
      return;
    }
    final base = widget.item ?? ShopItem(id: newId(), name: '');
    final i = base.copyWith(
      name: _name.text.trim(),
      section: _section.text.trim(),
      subsection: _sub.text.trim(),
      qty: _qty.text.trim(),
      note: _note.text.trim(),
      needed: _needed,
      inCart: _needed && base.inCart,
    );
    await context.read<AppState>().saveShopItem(i);
    if (mounted) Navigator.pop(context, i);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.item == null ? 'صنف جديد' : 'تعديل الصنف', style: Theme.of(context).textTheme.titleLarge),
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'اسم الصنف'),
            ),
            SuggestField(
              controller: _section,
              label: 'القسم (مثلاً: طعام)',
              options: s.shopItems.map((i) => i.section),
            ),
            SuggestField(
              controller: _sub,
              label: 'القسم الفرعي (اختياري)',
              options: s.shopItems.map((i) => i.subsection),
            ),
            TextField(
              controller: _qty,
              decoration: const InputDecoration(labelText: 'الكمية المعتادة (اختياري، مثلاً: 2 كرتون)'),
            ),
            TextField(
              controller: _note,
              decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)'),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('مطلوب الآن'),
              value: _needed,
              onChanged: (v) => setState(() => _needed = v),
            ),
            if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 8),
            FilledButton(onPressed: _save, child: const Text('حفظ')),
          ],
        ),
      ),
    );
  }
}

Future<void> editBrand(BuildContext context, String itemId, ShopBrand? b, {String? barcode}) => showModalBottomSheet(
  context: context,
  isScrollControlled: true,
  builder: (_) => _BrandForm(itemId: itemId, brand: b, barcode: barcode),
);

class _BrandForm extends StatefulWidget {
  final String itemId;
  final ShopBrand? brand;
  final String? barcode;
  const _BrandForm({required this.itemId, this.brand, this.barcode});

  @override
  State<_BrandForm> createState() => _BrandFormState();
}

class _BrandFormState extends State<_BrandForm> {
  late final _brand = TextEditingController(text: widget.brand?.brand);
  late final _size = TextEditingController(text: widget.brand?.size);
  late final _store = TextEditingController(text: widget.brand?.store);
  late final _price = TextEditingController(
    text: widget.brand?.price == null ? '' : formatMoney(widget.brand!.price!, withCurrency: false),
  );
  late final _comment = TextEditingController(text: widget.brand?.comment);
  late final _barcode = TextEditingController(text: widget.barcode ?? widget.brand?.barcode);
  late int _rating = widget.brand?.rating ?? 0;
  late bool _preferred = widget.brand?.preferred ?? context.read<AppState>().brandsOf(widget.itemId).isEmpty;
  String? _error;

  Future<void> _save() async {
    final priceText = _price.text.trim();
    final price = priceText.isEmpty ? null : parseMoney(priceText);
    if (_brand.text.trim().isEmpty && _size.text.trim().isEmpty) {
      setState(() => _error = 'اكتب اسم الماركة');
      return;
    }
    if (priceText.isNotEmpty && price == null) {
      setState(() => _error = 'السعر غير صحيح');
      return;
    }
    final old = widget.brand;
    await context.read<AppState>().saveBrand(
      ShopBrand(
        id: old?.id ?? newId(),
        itemId: widget.itemId,
        brand: _brand.text.trim(),
        size: _size.text.trim(),
        store: _store.text.trim(),
        price: price,
        prevPrice: old?.prevPrice,
        priceDate: old?.priceDate,
        rating: _rating,
        comment: _comment.text.trim(),
        barcode: _barcode.text.trim(),
        preferred: _preferred,
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.brand == null ? 'ماركة جديدة' : 'تعديل الماركة',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                if (widget.brand != null)
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'حذف',
                    onPressed: () async {
                      Navigator.pop(context);
                      await s.deleteBrand(widget.brand!.id);
                    },
                  ),
              ],
            ),
            SuggestField(controller: _brand, label: 'الماركة', options: s.shopBrands.map((b) => b.brand)),
            TextField(
              controller: _size,
              decoration: const InputDecoration(labelText: 'حجم العبوة (مثلاً: 1 لتر)'),
            ),
            SuggestField(controller: _store, label: 'المتجر', options: s.shopBrands.map((b) => b.store)),
            TextField(
              controller: _price,
              onTap: () => cursorToEnd(_price),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'السعر', suffixText: 'ر.س'),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Text('تقييمي: '),
                StarRating(value: _rating, size: 28, onChanged: (v) => setState(() => _rating = v)),
              ],
            ),
            TextField(
              controller: _comment,
              decoration: const InputDecoration(labelText: 'تعليق (اختياري)'),
            ),
            TextField(
              controller: _barcode,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'الباركود (اختياري)',
                suffixIcon: IconButton(
                  icon: const Icon(Icons.qr_code_scanner),
                  onPressed: () async {
                    final code = await scanBarcode(context);
                    if (code != null) _barcode.text = code;
                  },
                ),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('الماركة المفضلة'),
              subtitle: const Text('تظهر في القائمة ويُحسب سعرها في التقدير'),
              value: _preferred,
              onChanged: (v) => setState(() => _preferred = v),
            ),
            if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 8),
            FilledButton(onPressed: _save, child: const Text('حفظ')),
          ],
        ),
      ),
    );
  }
}

// ---------------- organizing sections and products ----------------

void openShopOrganizer(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const _SectionsScreen()));

String sectionLabel(String s) => s.isEmpty ? 'أخرى' : s;

Future<String?> _askName(BuildContext context, String title, String initial) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: TextField(controller: c, autofocus: true),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('حفظ')),
      ],
    ),
  );
}

Future<bool> _confirm(BuildContext context, String title, String body) async =>
    await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('حذف')),
        ],
      ),
    ) ==
    true;

/// Drag sections up or down; rename or delete them; open one to order its products.
class _SectionsScreen extends StatelessWidget {
  const _SectionsScreen();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final sections = s.shopSections;
    return Scaffold(
      appBar: AppBar(title: const Text('ترتيب الأقسام')),
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text('اسحب القسم من المقبض ⠿ لأعلى أو لأسفل. اضغط على القسم لترتيب أصنافه.'),
          ),
          Expanded(
            child: ReorderableListView(
              buildDefaultDragHandles: false,
              padding: const EdgeInsets.only(bottom: 80),
              onReorderItem: (from, to) {
                final list = [...sections];
                list.insert(to, list.removeAt(from));
                s.reorderSections(list);
              },
              children: [
                for (var k = 0; k < sections.length; k++)
                  ListTile(
                    key: ValueKey('sec-${sections[k]}'),
                    leading: ReorderableDragStartListener(index: k, child: const Icon(Icons.drag_indicator)),
                    title: Text(sectionLabel(sections[k])),
                    subtitle: Text('${s.shopItems.where((i) => i.section == sections[k]).length} صنف'),
                    onTap: () =>
                        Navigator.of(context).push(MaterialPageRoute(builder: (_) => _SectionItemsScreen(sections[k]))),
                    trailing: PopupMenuButton<int>(
                      onSelected: (v) async {
                        final name = sections[k];
                        if (v == 0) {
                          final to = await _askName(context, 'اسم القسم', name);
                          if (to != null && to.isNotEmpty && to != name) await s.renameSection(name, to);
                        } else if (await _confirm(
                          context,
                          'حذف قسم «${sectionLabel(name)}»؟',
                          'تُحذف معه كل أصنافه (${s.shopItems.where((i) => i.section == name).length}) وماركاتها.',
                        )) {
                          await s.deleteSection(name);
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 0, child: Text('تعديل الاسم')),
                        PopupMenuItem(value: 1, child: Text('حذف القسم')),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionItemsScreen extends StatelessWidget {
  final String section;
  const _SectionItemsScreen(this.section);

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final items = s.shopItems.where((i) => i.section == section).toList();
    return Scaffold(
      appBar: AppBar(title: Text(sectionLabel(section))),
      floatingActionButton: FloatingActionButton(
        heroTag: 'add-in-section',
        tooltip: 'صنف جديد',
        onPressed: () => editShopItem(context, null, section: section),
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text('اسحب الصنف من المقبض ⠿ لترتيبه. اضغط عليه لتعديل اسمه أو نقله لقسم آخر.'),
          ),
          Expanded(
            child: ReorderableListView(
              buildDefaultDragHandles: false,
              padding: const EdgeInsets.only(bottom: 80),
              onReorderItem: (from, to) {
                final ids = [for (final i in items) i.id];
                ids.insert(to, ids.removeAt(from));
                s.reorderItems(ids);
              },
              children: [
                for (var k = 0; k < items.length; k++)
                  ListTile(
                    key: ValueKey(items[k].id),
                    leading: ReorderableDragStartListener(index: k, child: const Icon(Icons.drag_indicator)),
                    title: Text(items[k].name),
                    subtitle: items[k].subsection.isEmpty ? null : Text(items[k].subsection),
                    onTap: () => editShopItem(context, items[k]),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: 'حذف',
                      onPressed: () async {
                        if (await _confirm(context, 'حذف «${items[k].name}»؟', 'تُحذف معه ماركاته وأسعاره.')) {
                          await s.deleteShopItem(items[k].id);
                        }
                      },
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
