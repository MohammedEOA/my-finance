import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/purchases.dart';
import '../state/app_state.dart';
import '../state/requests.dart';
import '../util/format.dart';
import '../util/unit_size.dart';
import 'list_background.dart';
import 'purchases_common.dart';
import 'shop_scan.dart';
import 'search_box.dart';
import 'widgets.dart';

/// Shopping: the list to buy and the inventory (جرد) of every product.
/// Swipe sideways between the two.
class ShopTab extends StatefulWidget {
  const ShopTab({super.key});

  @override
  State<ShopTab> createState() => _ShopTabState();
}

class _ShopTabState extends State<ShopTab> {
  final _pages = PageController();
  int _page = 0; // 0 = shopping list, 1 = inventory

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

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
    final list = s.shoppingList;
    final inCart = list.where((i) => i.inCart).toList();

    return ListBackground(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: SegmentedButton<int>(
              segments: [
                ButtonSegment(
                  value: 0,
                  icon: const Icon(Icons.shopping_cart_outlined),
                  label: Text('قائمة التسوق (${list.length})'),
                ),
                const ButtonSegment(value: 1, icon: Icon(Icons.inventory_2_outlined), label: Text('الجرد')),
              ],
              selected: {_page},
              onSelectionChanged: (v) =>
                  _pages.animateToPage(v.first, duration: const Duration(milliseconds: 250), curve: Curves.easeOut),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    readOnly: true,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const _SearchScreen())),
                    decoration: const InputDecoration(
                      hintText: 'بحث عن صنف',
                      prefixIcon: Icon(Icons.search),
                      isDense: true,
                    ),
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
                PopupMenuButton<int>(
                  tooltip: 'المزيد',
                  onSelected: (v) {
                    if (v == 0) SharePlus.instance.share(ShareParams(text: s.shoppingListText()));
                    if (v == 1) {
                      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ShopHistoryScreen()));
                    }
                    if (v == 2) pickListBackground(context);
                    if (v == 3) {
                      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ShopChangesScreen()));
                    }
                  },
                  itemBuilder: (_) => [
                    if (list.isNotEmpty) const PopupMenuItem(value: 0, child: Text('مشاركة القائمة')),
                    const PopupMenuItem(value: 1, child: Text('سجل المشتريات')),
                    const PopupMenuItem(value: 3, child: Text('سجل التغييرات (الحذف والتعديل)')),
                    const PopupMenuItem(value: 2, child: Text('خلفية القائمة')),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: PageView(
              controller: _pages,
              onPageChanged: (p) => setState(() => _page = p),
              children: [
                list.isEmpty
                    ? const EmptyHint(
                        icon: Icons.check_circle_outline,
                        text: 'قائمة التسوق فارغة.\nاسحب إلى «الجرد» وعلّم ما تحتاجه.',
                      )
                    : _Sections(items: list, inventory: false),
                _Sections(items: s.inventoryRows, inventory: true),
              ],
            ),
          ),
          if (_page == 0 && list.isNotEmpty)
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
      ),
    );
  }

  Future<void> _finish(BuildContext context, List<ShopItem> inCart) async {
    final s = context.read<AppState>();
    if (s.simpleMode) {
      // Shopping mode keeps no money records: just save what was bought.
      final n = await s.finishShopping(amount: 0, accountId: '', categoryId: null, date: DateTime.now());
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('حُفظ $n صنف في سجل المشتريات')));
      }
      return;
    }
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
    final code = await Navigator.of(context)
        .push<String>(MaterialPageRoute(builder: (_) => ShopScanScreen(inventory: _page == 1)));
    if (code == null || !context.mounted) return;
    final s = context.read<AppState>();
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

/// Products grouped by section (subsections are only used for ordering).
class _Sections extends StatelessWidget {
  final List<ShopItem> items;
  final bool inventory;
  const _Sections({required this.items, required this.inventory});

  @override
  Widget build(BuildContext context) {
    final sections = <String, List<ShopItem>>{};
    for (final i in items) {
      sections.putIfAbsent(i.section.isEmpty ? 'أخرى' : i.section, () => []).add(i);
    }
    return ListView(
      key: PageStorageKey('shop-$inventory'),
      padding: const EdgeInsets.only(bottom: 140),
      children: [
        if (inventory)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              'علّم ما نقص من البيت، وحدّد الكمية والماركة، وسيظهر في قائمة التسوق.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        for (final e in sections.entries)
          ExpansionTile(
            key: PageStorageKey('${e.key}-$inventory'),
            initiallyExpanded: !inventory || sections.length == 1,
            title: Text(e.key, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(
              inventory
                  ? '${e.value.where((i) => !isBrandLine(i.id)).length} صنف · المطلوب ${e.value.where((i) => i.needed && !isBrandLine(i.id)).length}'
                  : '${e.value.length} صنف',
            ),
            children: [for (final i in e.value) ShopItemTile(i, inventory: inventory)],
          ),
      ],
    );
  }
}

/// One product row: tick box, name, quantity and brand, and a wide «تفاصيل» button.
/// In the inventory a needed product also shows − quantity + and its brand.
class ShopItemTile extends StatelessWidget {
  final ShopItem item;
  final bool inventory;
  const ShopItemTile(this.item, {super.key, required this.inventory});

  /// In the inventory a tick puts the product on the list; taking it off a row
  /// takes off that brand only (another brand of it stays). In the shopping
  /// list a tick means «in the cart».
  void _toggle(AppState s, bool v) {
    if (!inventory) {
      s.setInCart(item, v);
    } else if (v) {
      s.setNeeded(item, true);
    } else {
      s.removeListRow(item);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final theme = Theme.of(context);
    final b = s.brandFor(item);
    final unit = item.qty.isEmpty ? '' : ' ${item.qty}';
    final parts = [
      if (item.requestedBy.isNotEmpty && item.requestedBy != s.me && item.needed) 'طلبه ${s.nameOf(item.requestedBy)}',
      if (item.needed && !inventory) 'الكمية ${item.wantQty}$unit',
      if (item.needed && inventory && item.qty.isNotEmpty) item.qty,
    ];
    // The brand sits beside the name, clear enough to notice in the shop: «حليب - المراعي».
    final brand = [if (b != null && b.brand.isNotEmpty) b.brand, if (b?.size.isNotEmpty ?? false) b!.size].join(' ');
    final checked = inventory ? item.needed : item.inCart;
    final price = b?.price;
    return Padding(
      // An extra brand line sits under its product.
      padding: EdgeInsetsDirectional.fromSTEB(isBrandLine(item.id) ? 28 : 4, 0, 12, 4),
      child: Column(
        children: [
          Row(
            children: [
              Checkbox(value: checked, onChanged: (v) => _toggle(s, v ?? false)),
              Expanded(
                child: InkWell(
                  onTap: () => _toggle(s, !checked),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text.rich(
                          TextSpan(
                            text: item.name,
                            children: [
                              if (brand.isNotEmpty)
                                TextSpan(
                                  text: ' - $brand',
                                  style: TextStyle(color: !inventory && item.inCart ? null : theme.colorScheme.primary),
                                ),
                            ],
                          ),
                          style: !inventory && item.inCart
                              ? TextStyle(decoration: TextDecoration.lineThrough, color: theme.colorScheme.outline)
                              : theme.textTheme.bodyLarge,
                        ),
                        if (parts.isNotEmpty) Text(parts.join(' · '), style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                ),
              ),
              if (price != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(formatMoney(price), style: theme.textTheme.bodySmall),
                      if (b!.prevPrice != null && price > b.prevPrice!)
                        const Icon(Icons.arrow_upward, size: 14, color: expenseColor),
                    ],
                  ),
                ),
              if (inventory && item.needed)
                QtyStepper(value: item.wantQty, compact: true, onChanged: (v) => s.setWantQty(item, v)),
              const SizedBox(width: 4),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(72, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                onPressed: () => openShopItem(context, item),
                child: const Text('تفاصيل'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// − n + buttons.
class QtyStepper extends StatelessWidget {
  final int value;
  final ValueChanged<int> onChanged;
  final bool compact; // small, to fit on a product row
  const QtyStepper({super.key, required this.value, required this.onChanged, this.compact = false});

  Widget _btn(IconData icon, String tip, VoidCallback? onTap) => compact
      ? InkResponse(
          onTap: onTap,
          radius: 18,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(icon, size: 18, color: onTap == null ? Colors.grey : null),
          ),
        )
      : IconButton(visualDensity: VisualDensity.compact, icon: Icon(icon), tooltip: tip, onPressed: onTap);

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      borderRadius: BorderRadius.circular(24),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _btn(Icons.add, 'زيادة', () => onChanged(value + 1)),
        Text(
          '$value',
          style: compact ? Theme.of(context).textTheme.titleSmall : Theme.of(context).textTheme.titleMedium,
        ),
        _btn(Icons.remove, 'إنقاص', value > 1 ? () => onChanged(value - 1) : null),
      ],
    ),
  );
}

/// Lets the owner pick which brand to buy this time.
Future<void> pickBrandSheet(BuildContext context, ShopItem item) => showModalBottomSheet(
  context: context,
  builder: (c) {
    final s = c.watch<AppState>();
    final current = s.brandFor(s.shopItem(item.id) ?? item);
    final base = baseShopId(item.id);
    // Brands already on the list for this product (the product's own line and its extra lines).
    final used = {for (final i in s.shoppingList.where((i) => baseShopId(i.id) == base)) s.brandFor(i)?.id};
    final brands = s.brandsOf(item.id);
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          const ListTile(title: Text('أي ماركة تشتري هذه المرة؟')),
          for (final b in brands)
            ListTile(
              trailing: brands.length < 2
                  ? null
                  : IconButton(
                      tooltip: used.contains(b.id) ? 'إزالتها من القائمة' : 'أضفها سطراً مستقلاً',
                      icon: Icon(used.contains(b.id) ? Icons.remove_shopping_cart_outlined : Icons.add_shopping_cart),
                      onPressed: () {
                        Navigator.pop(c);
                        s.toggleBrandOnList(item, b.id);
                      },
                    ),
              leading: Icon(b.id == current?.id ? Icons.radio_button_checked : Icons.radio_button_unchecked),
              title: Text([b.brand, b.size].where((x) => x.isNotEmpty).join(' · ')),
              subtitle: Text(
                [
                  if (b.preferred) 'المفضلة',
                  if (b.price != null) formatMoney(b.price!),
                  b.store,
                ].where((x) => x.isNotEmpty).join(' · '),
              ),
              onTap: () {
                Navigator.pop(c);
                s.pickBrand(s.shopItem(item.id) ?? item, b.id);
              },
            ),
          if (brands.length > 1)
            const ListTile(
              dense: true,
              leading: Icon(Icons.info_outline),
              title: Text('لشراء ماركتين معاً اضغط زر السلة بجانب الماركة الثانية، فتظهر في التسوق سطراً مستقلاً.'),
            ),
        ],
      ),
    );
  },
);

/// Full-screen search over every product, with a clear (×) button.
class _SearchScreen extends StatefulWidget {
  const _SearchScreen();

  @override
  State<_SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<_SearchScreen> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final q = _q.text.trim();
    final results = q.isEmpty ? <ShopItem>[] : s.shopItems.where((i) => matchesAr(i.name, q)).toList();
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          controller: _q,
          autofocus: true,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: 'بحث عن صنف',
            border: InputBorder.none,
            suffixIcon: q.isEmpty
                ? null
                : IconButton(tooltip: 'مسح', icon: const Icon(Icons.close), onPressed: () => setState(_q.clear)),
          ),
        ),
      ),
      body: q.isEmpty
          ? const EmptyHint(icon: Icons.search, text: 'اكتب اسم الصنف')
          : results.isEmpty
          ? EmptyHint(icon: Icons.search_off, text: 'لا يوجد «$q»')
          : ListView(
              padding: const EdgeInsets.only(bottom: 40),
              children: [for (final i in results) ShopItemTile(i, inventory: true)],
            ),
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
            SearchBox(autofocus: true, hint: 'ابحث عن الصنف', onChanged: (v) => setState(() => _q = v.trim())),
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
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => ShopItemScreen(itemId: baseShopId(item.id))));

class ShopItemScreen extends StatefulWidget {
  final String itemId;
  const ShopItemScreen({super.key, required this.itemId});

  @override
  State<ShopItemScreen> createState() => _ShopItemScreenState();
}

class _ShopItemScreenState extends State<ShopItemScreen> {
  bool _manage = false; // editing brands: tapping a brand opens its form instead of picking it

  /// Off the list because it could not be bought; whoever asked gets the reason.
  Future<void> _cancel(AppState s, ShopItem item) async {
    const reasons = ['غير متوفر في السوق', 'سعره مرتفع حالياً', 'نفد من المتجر', 'جودته غير جيدة'];
    final asked = [
      item,
      ...s.listRowsOf(item.id),
    ].map((r) => r.requestedBy).firstWhere((u) => u.isNotEmpty && u != s.me && !ShopCancel.isMark(u), orElse: () => '');
    final text = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text('تعذّر شراء «${item.name}»'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  asked.isEmpty
                      ? 'يُزال من القائمة. لم يطلبه أحد من العائلة، فلن يُرسل اعتذار.'
                      : 'يُزال من القائمة ويصل ${s.nameOf(asked)} إشعار بالاعتذار والسبب.',
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final r in reasons)
                      ChoiceChip(label: Text(r), selected: text.text == r, onSelected: (_) => set(() => text.text = r)),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: text,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'السبب أو رسالة الاعتذار'),
                  onChanged: (_) => set(() {}),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('إزالة وإرسال')),
          ],
        ),
      ),
    );
    final reason = text.text;
    text.dispose();
    if (ok != true || !mounted) return;
    await s.cancelWithApology(item, reason);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(asked.isEmpty ? 'أُزيل من القائمة' : 'أُزيل، وسيصل الاعتذار إلى ${s.nameOf(asked)}')),
      );
    }
  }

  Future<void> _delete(AppState s, ShopItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('حذف «${item.name}»؟'),
        content: const Text('تُحذف معه ماركاته وأسعاره، ويمكن استرجاعه من «سجل التغييرات».'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok == true && mounted) {
      Navigator.pop(context);
      await s.deleteShopItem(item.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final item = s.shopItem(widget.itemId);
    if (item == null) return const Scaffold(body: SizedBox());
    final brands = s.brandsOf(item.id);
    final current = s.brandFor(item);
    final theme = Theme.of(context);
    final unit = item.qty.isEmpty ? '' : ' ${item.qty}';
    // Brands already on the shopping list (the product's own line and its extra lines).
    final rows = s.listRowsOf(item.id);
    final inList = {for (final i in rows) s.brandFor(i)?.id};
    return Scaffold(
      appBar: AppBar(
        title: Text(item.name),
        actions: [
          if (_manage)
            TextButton(onPressed: () => setState(() => _manage = false), child: const Text('تم'))
          else
            PopupMenuButton<String>(
              icon: const Icon(Icons.edit_outlined),
              tooltip: 'تعديل',
              onSelected: (v) {
                if (v == 'item') editShopItem(context, item);
                if (v == 'brands') setState(() => _manage = true);
                if (v == 'delete') _delete(s, item);
                if (v == 'cancel') _cancel(s, item);
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'item', child: Text('تعديل الصنف')),
                const PopupMenuItem(value: 'brands', child: Text('تعديل الماركات')),
                if (item.needed) const PopupMenuItem(value: 'cancel', child: Text('تعذّر الشراء (مع اعتذار)')),
                const PopupMenuItem(value: 'delete', child: Text('حذف الصنف')),
              ],
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-brand',
        onPressed: () => editBrand(context, item.id, null),
        icon: const Icon(Icons.add),
        label: Text(brands.isEmpty ? 'ماركة' : 'ماركة أخرى'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
        children: [
          if (s.cancelOf(item) case final c?)
            Card(
              color: theme.colorScheme.errorContainer,
              child: ListTile(
                leading: const Icon(Icons.remove_shopping_cart_outlined),
                title: Text('تعذّر شراؤه · ${s.nameOf(c.by)} · ${formatShortDate(c.at.toLocal())}'),
                subtitle: c.reason.isEmpty ? null : Text(c.reason),
              ),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('مطلوب (في قائمة التسوق)'),
            value: item.needed,
            onChanged: (v) => s.setNeeded(item, v),
          ),
          // With two brands or more on the list, each brand card has its own quantity.
          if (rows.length < 2)
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('الكمية هذه المرة', style: theme.textTheme.titleMedium),
                      Text('المعتادة: ${item.stdQty > 0 ? item.stdQty : 1}$unit', style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                QtyStepper(
                  value: item.wantQty,
                  onChanged: (v) => s.setWantQty(item.needed ? item : item.copyWith(needed: true), v),
                ),
              ],
            ),
          if (item.section.isNotEmpty || item.note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                [item.section, item.note].where((x) => x.isNotEmpty).join(' · '),
                style: theme.textTheme.bodySmall,
              ),
            ),
          const SizedBox(height: 16),
          Text(_manage ? 'اضغط على الماركة لتعديلها' : 'الماركات (اضغط لاختيارها)', style: theme.textTheme.titleMedium),
          if (!_manage && brands.length > 1)
            Text(
              'الضغط على الماركة يبدّل ماركة الشراء. ولشراء ماركتين معاً اضغط «أضفها لقائمة التسوق» على كل واحدة، فتظهر كل ماركة سطراً مستقلاً.',
              style: theme.textTheme.bodySmall,
            ),
          if (!_manage)
            if (compareUnits(brands) case final c?) _UnitCompareCard(c),
          if (brands.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text('لم تُضف ماركة بعد. أضف الماركة والسعر والمتجر وتقييمك لها.'),
            ),
          for (final b in brands)
            _BrandCard(
              b,
              selected: !_manage && b.id == current?.id,
              manage: _manage,
              onTap: () => _manage ? editBrand(context, b.itemId, b) : s.pickBrand(item, b.id),
              inList: inList.contains(b.id),
              qty: rows.length < 2 ? null : s.listRowFor(item.id, b.id),
              onQty: (row, v) => s.setWantQty(row, v),
              // With two brands or more, each can go on the shopping list as its own line.
              onAddToList: _manage || brands.length < 2 ? null : () => s.toggleBrandOnList(item, b.id),
            ),
        ],
      ),
    );
  }
}

/// The product's brands by the price of one kilogram, liter or piece.
class _UnitCompareCard extends StatelessWidget {
  final UnitCompare c;
  const _UnitCompareCard(this.c);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    String name(ShopBrand b) => [b.brand, b.size].where((x) => x.isNotEmpty).join(' ');
    final best = c.ranked.length >= 2 ? c.ranked.first : null;
    return Card(
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.balance, size: 20),
                const SizedBox(width: 6),
                Expanded(child: Text('المقارنة بسعر الوحدة', style: theme.textTheme.titleSmall)),
              ],
            ),
            if (best != null) ...[
              const SizedBox(height: 4),
              Text(
                'الأرخص ${unitLabel(c.unit)}: ${name(best.$1)}'
                '${c.saving > 0 ? '، أوفر ${c.saving}% من ${name(c.ranked.last.$1)}' : ''}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              for (final (b, u) in c.ranked)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          [
                            name(b),
                            if (b.store.isNotEmpty) b.store,
                            if (b.priceDate != null) DateFormat('d/M', 'ar').format(b.priceDate!),
                          ].join(' · '),
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                      Text(
                        formatMoney(u),
                        style: TextStyle(color: b == best.$1 ? incomeColor : null, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
            ],
            if (c.noSize.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'اكتب حجم العبوة لـ${c.noSize.map((b) => '«${b.brand.isEmpty ? 'بلا اسم' : b.brand}»').join('، ')} '
                  '(مثل 500 غ أو 1 لتر أو 12 حبة) لتدخل المقارنة.',
                  style: theme.textTheme.bodySmall?.copyWith(color: expenseColor),
                ),
              ),
            if (c.otherUnit.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'حجم ${c.otherUnit.map((b) => '«${name(b)}»').join('، ')} بوحدة مختلفة عن ${c.unit}، '
                  'صحّحه لتقارنه بالباقي.',
                  style: theme.textTheme.bodySmall?.copyWith(color: expenseColor),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _BrandCard extends StatelessWidget {
  final ShopBrand b;
  final bool selected;
  final bool manage;
  final VoidCallback onTap;
  final bool inList;
  final VoidCallback? onAddToList;

  /// This brand's row on the list, when its quantity is set here.
  final ShopItem? qty;
  final void Function(ShopItem row, int qty)? onQty;
  const _BrandCard(
    this.b, {
    required this.selected,
    required this.manage,
    required this.onTap,
    this.inList = false,
    this.onAddToList,
    this.qty,
    this.onQty,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final up = b.price != null && b.prevPrice != null && b.price! > b.prevPrice!;
    final down = b.price != null && b.prevPrice != null && b.price! < b.prevPrice!;
    return Card(
      shape: selected
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: theme.colorScheme.primary, width: 2),
            )
          : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    manage
                        ? Icons.edit_outlined
                        : (selected ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                    size: 20,
                    color: selected ? theme.colorScheme.primary : null,
                  ),
                  const SizedBox(width: 6),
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
              if (unitPriceOf(b.price, b.size) case final u?)
                Text(
                  '${formatMoney(u)} ${unitLabel(parsePackSize(b.size)!.unit)}'
                  '${b.priceDate != null && !(up || down) ? ' · سعر ${formatShortDate(b.priceDate!)}' : ''}',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary),
                ),
              if (up || down)
                Text(
                  '${up ? 'ارتفع' : 'انخفض'} من ${formatMoney(b.prevPrice!)}'
                  '${b.priceDate != null ? ' (آخر تحديث ${formatShortDate(b.priceDate!)})' : ''}',
                  style: TextStyle(color: up ? expenseColor : incomeColor, fontSize: 12),
                ),
              if (b.comment.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(b.comment)),
              if (b.barcode.isNotEmpty) Text('باركود: ${b.barcode}', style: theme.textTheme.bodySmall),
              if (onAddToList != null)
                Row(
                  children: [
                    if (qty != null) ...[
                      const Text('الكمية'),
                      const SizedBox(width: 4),
                      QtyStepper(value: qty!.wantQty, compact: true, onChanged: (v) => onQty?.call(qty!, v)),
                    ],
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: TextButton.icon(
                          onPressed: onAddToList,
                          icon: Icon(inList ? Icons.check : Icons.add_shopping_cart),
                          label: Text(
                            inList ? (qty != null ? 'إزالة' : 'في قائمة التسوق · إزالة') : 'أضفها لقائمة التسوق',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------- forms ----------------

/// Adds or edits a product; returns it once saved.
Future<ShopItem?> editShopItem(BuildContext context, ShopItem? item, {String? section, String? subsection}) =>
    showModalBottomSheet<ShopItem>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ItemForm(item, section: section, subsection: subsection),
    );

class _ItemForm extends StatefulWidget {
  final ShopItem? item;
  final String? section;
  final String? subsection;
  const _ItemForm(this.item, {this.section, this.subsection});

  @override
  State<_ItemForm> createState() => _ItemFormState();
}

class _ItemFormState extends State<_ItemForm> {
  late final _name = TextEditingController(text: widget.item?.name);
  late final _section = TextEditingController(text: widget.item?.section ?? widget.section);
  late final _sub = TextEditingController(text: widget.item?.subsection ?? widget.subsection);
  late final _qty = TextEditingController(text: widget.item?.qty);
  late final _std = TextEditingController(text: '${widget.item?.stdQty ?? 1}');

  @override
  void initState() {
    super.initState();
    // Subsection suggestions follow the section typed.
    _section.addListener(() => setState(() {}));
  }

  late final _note = TextEditingController(text: widget.item?.note);
  late bool _needed = widget.item?.needed ?? true;
  String? _error;

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'اكتب اسم الصنف');
      return;
    }
    final m = parseMoney(_std.text.trim());
    final std = m == null || m % 100 != 0 ? null : m ~/ 100;
    if (std == null || std < 1) {
      setState(() => _error = 'الكمية المعتادة رقم من 1 فأكثر');
      return;
    }
    final base = widget.item ?? ShopItem(id: newId(), name: '');
    final i = base.copyWith(
      name: _name.text.trim(),
      section: _section.text.trim(),
      subsection: _sub.text.trim(),
      qty: _qty.text.trim(),
      stdQty: std,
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
              options: s.subsectionsOf(_section.text.trim()).where((x) => x.isNotEmpty),
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _std,
                    onTap: () => cursorToEnd(_std),
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'الكمية المعتادة'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _qty,
                    decoration: const InputDecoration(labelText: 'الوحدة (مثلاً: كرتون، كيلو)'),
                  ),
                ),
              ],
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
