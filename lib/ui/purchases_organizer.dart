import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import 'car_tab.dart';
import 'shop_tab.dart';
import 'wish_tab.dart';
import 'unsaved_guard.dart';

/// Ordering, renaming and deleting of everything in Purchases (shown in More → التصنيفات):
/// shopping in three levels (section → subsection → product), wishlist (category → item) and car parts.

String sectionLabel(String s) => s.isEmpty ? 'أخرى' : s;
String subLabel(String s) => s.isEmpty ? 'بدون قسم فرعي' : s;

Future<String?> _askName(BuildContext context, String title, String initial) {
  final c = TextEditingController(text: initial);
  return showFormDialog<String>(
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

/// One row of an ordered list.
class OrderRow {
  final String key;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Future<void> Function()? onRename;
  final Future<void> Function()? onDelete;
  final String renameLabel;
  final String deleteLabel;
  const OrderRow({
    required this.key,
    required this.title,
    this.subtitle,
    this.onTap,
    this.onRename,
    this.onDelete,
    this.renameLabel = 'تعديل الاسم',
    this.deleteLabel = 'حذف',
  });
}

/// A list ordered by dragging the ⠿ handle, with a menu on each row.
class OrderList extends StatelessWidget {
  final String hint;
  final List<OrderRow> rows;
  final void Function(List<String> keys) onReorder;
  final String empty;
  const OrderList({
    super.key,
    required this.hint,
    required this.rows,
    required this.onReorder,
    this.empty = 'لا يوجد شيء بعد.',
  });

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return Center(child: Text(empty));
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(hint, style: Theme.of(context).textTheme.bodySmall),
        ),
        Expanded(
          child: ReorderableListView(
            buildDefaultDragHandles: false,
            padding: const EdgeInsets.only(bottom: 96),
            onReorderItem: (from, to) {
              final keys = [for (final r in rows) r.key];
              keys.insert(to, keys.removeAt(from));
              onReorder(keys);
            },
            children: [
              for (var k = 0; k < rows.length; k++)
                ListTile(
                  key: ValueKey(rows[k].key),
                  leading: ReorderableDragStartListener(index: k, child: const Icon(Icons.drag_indicator)),
                  title: Text(rows[k].title),
                  subtitle: rows[k].subtitle == null ? null : Text(rows[k].subtitle!),
                  onTap: rows[k].onTap,
                  trailing: rows[k].onRename == null && rows[k].onDelete == null
                      ? (rows[k].onTap == null ? null : const Icon(Icons.chevron_left))
                      : PopupMenuButton<int>(
                          onSelected: (v) => v == 0 ? rows[k].onRename!() : rows[k].onDelete!(),
                          itemBuilder: (_) => [
                            if (rows[k].onRename != null) PopupMenuItem(value: 0, child: Text(rows[k].renameLabel)),
                            if (rows[k].onDelete != null) PopupMenuItem(value: 1, child: Text(rows[k].deleteLabel)),
                          ],
                        ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------- shopping ----------------

/// Level 1: sections.
class ShopOrganizerBody extends StatelessWidget {
  const ShopOrganizerBody({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return OrderList(
      hint: 'اسحب القسم من المقبض ⠿ لترتيبه. اضغط عليه لترتيب أقسامه الفرعية وأصنافه.',
      empty: 'لا توجد أصناف تسوق بعد.',
      onReorder: s.reorderSections,
      rows: [
        for (final sec in s.shopSections)
          OrderRow(
            key: sec,
            title: sectionLabel(sec),
            subtitle: '${s.shopItems.where((i) => i.section == sec).length} صنف',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _SectionScreen(sec))),
            onRename: () async {
              final to = await _askName(context, 'اسم القسم', sec);
              if (to != null && to.isNotEmpty && to != sec) await s.renameSection(sec, to);
            },
            deleteLabel: 'حذف القسم',
            onDelete: () async {
              if (await _confirm(
                context,
                'حذف قسم «${sectionLabel(sec)}»؟',
                'تُحذف معه كل أصنافه (${s.shopItems.where((i) => i.section == sec).length}) وماركاتها.',
              )) {
                await s.deleteSection(sec);
              }
            },
          ),
      ],
    );
  }
}

/// Level 2: subsections of a section (skipped when it has none).
class _SectionScreen extends StatelessWidget {
  final String section;
  const _SectionScreen(this.section);

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final subs = s.subsectionsOf(section);
    if (subs.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(sectionLabel(section))),
        body: const SizedBox(),
      );
    }
    if (subs.length == 1 && subs.first.isEmpty) return _ItemsScreen(section, '', title: sectionLabel(section));
    return Scaffold(
      appBar: AppBar(title: Text(sectionLabel(section))),
      floatingActionButton: FloatingActionButton(
        heroTag: 'add-in-section',
        tooltip: tr('صنف جديد'),
        onPressed: () => editShopItem(context, null, section: section),
        child: const Icon(Icons.add),
      ),
      body: OrderList(
        hint: 'اسحب القسم الفرعي ⠿ لترتيبه. اضغط عليه لترتيب أصنافه.',
        onReorder: (keys) => s.reorderSubsections(section, keys),
        rows: [
          for (final sub in subs)
            OrderRow(
              key: sub,
              title: subLabel(sub),
              subtitle: '${s.shopItems.where((i) => i.section == section && i.subsection == sub).length} صنف',
              onTap: () =>
                  Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => _ItemsScreen(section, sub, title: subLabel(sub)))),
              onRename: sub.isEmpty
                  ? null
                  : () async {
                      final to = await _askName(context, 'اسم القسم الفرعي', sub);
                      if (to != null && to != sub) await s.renameSubsection(section, sub, to);
                    },
            ),
        ],
      ),
    );
  }
}

/// Level 3: products of a subsection.
class _ItemsScreen extends StatelessWidget {
  final String section;
  final String sub;
  final String title;
  const _ItemsScreen(this.section, this.sub, {required this.title});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final items = s.shopItems.where((i) => i.section == section && i.subsection == sub).toList();
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      floatingActionButton: FloatingActionButton(
        heroTag: 'add-in-sub',
        tooltip: tr('صنف جديد'),
        onPressed: () => editShopItem(context, null, section: section, subsection: sub),
        child: const Icon(Icons.add),
      ),
      body: OrderList(
        hint: 'اسحب الصنف ⠿ لترتيبه. اضغط عليه لتعديله أو نقله لقسم آخر.',
        onReorder: s.reorderItems,
        rows: [
          for (final i in items)
            OrderRow(
              key: i.id,
              title: i.name,
              onTap: () => editShopItem(context, i),
              deleteLabel: 'حذف الصنف',
              onDelete: () async {
                if (await _confirm(context, 'حذف «${i.name}»؟', 'تُحذف معه ماركاته وأسعاره.')) {
                  await s.deleteShopItem(i.id);
                }
              },
            ),
        ],
      ),
    );
  }
}

// ---------------- wishlist ----------------

class WishOrganizerBody extends StatelessWidget {
  const WishOrganizerBody({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return OrderList(
      hint: 'اسحب التصنيف ⠿ لترتيبه. اضغط عليه لترتيب أغراضه.',
      empty: 'لا توجد مقتنيات بعد.',
      onReorder: s.reorderWishCategories,
      rows: [
        for (final c in s.wishCategories)
          OrderRow(
            key: c,
            title: c.isEmpty ? 'أخرى' : c,
            subtitle: '${s.wishlist.where((w) => w.category == c).length} غرض',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _WishItemsScreen(c))),
            onRename: () async {
              final to = await _askName(context, 'اسم التصنيف', c);
              if (to != null && to != c) await s.renameWishCategory(c, to);
            },
            deleteLabel: 'حذف التصنيف',
            onDelete: () async {
              if (await _confirm(
                context,
                'حذف تصنيف «${c.isEmpty ? 'أخرى' : c}»؟',
                'تُحذف معه كل أغراضه (${s.wishlist.where((w) => w.category == c).length}) من القائمة. '
                    'ما اشتريته منها يبقى مسجلاً: مصروفاته وأقساطه الباقية لا تتغير.',
              )) {
                await s.deleteWishCategory(c);
              }
            },
          ),
      ],
    );
  }
}

class _WishItemsScreen extends StatelessWidget {
  final String category;
  const _WishItemsScreen(this.category);

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final items = s.wishlist.where((w) => w.category == category).toList();
    return Scaffold(
      appBar: AppBar(title: Text(category.isEmpty ? 'أخرى' : category)),
      floatingActionButton: FloatingActionButton(
        heroTag: 'add-wish-in-cat',
        tooltip: tr('غرض جديد'),
        onPressed: () => editWish(context, null, category: category),
        child: const Icon(Icons.add),
      ),
      body: OrderList(
        hint: 'اسحب الغرض ⠿ لترتيبه. اضغط عليه لتعديله.',
        onReorder: s.reorderWishes,
        rows: [
          for (final w in items)
            OrderRow(
              key: w.id,
              title: w.name,
              subtitle: w.bought ? 'تم شراؤه' : null,
              onTap: () => editWish(context, w),
              onDelete: () async {
                if (await _confirm(context, 'حذف «${w.name}»؟', 'يُحذف من المقتنيات.')) await s.deleteWish(w.id);
              },
            ),
        ],
      ),
    );
  }
}

// ---------------- car ----------------

class CarOrganizerBody extends StatelessWidget {
  const CarOrganizerBody({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return OrderList(
      hint: 'اسحب القطعة ⠿ لترتيبها (القطع المستحقة تظهر أولاً دائماً في صفحة السيارة). اضغط عليها لتعديلها.',
      empty: 'لا توجد قطع بعد.',
      onReorder: s.reorderCarParts,
      rows: [
        for (final p in s.carParts)
          OrderRow(
            key: p.id,
            title: p.name,
            onTap: () => editPart(context, p),
            onDelete: () async {
              if (await _confirm(context, 'حذف «${p.name}»؟', 'تُحذف القطعة من قائمة الصيانة.')) {
                await s.deleteCarPart(p.id);
              }
            },
          ),
      ],
    );
  }
}
