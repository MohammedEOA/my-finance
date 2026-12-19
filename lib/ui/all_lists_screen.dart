import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:provider/provider.dart';

import '../data/purchases.dart';
import '../state/app_state.dart';
import 'purchases_common.dart';

/// Every family list on one page: a product needed in two lists shows twice,
/// each with its list's name, and each is ticked on its own. In the order of
/// the list on screen.
class AllListsScreen extends StatelessWidget {
  const AllListsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final items = s.allListsNeeded;
    final names = {for (final sp in s.listSpaces) sp.id: sp.name};
    final ticked = items.where((i) => i.inCart).toList();
    final rows = <Widget>[];
    String? section;
    for (final i in items) {
      final sec = i.section.isEmpty ? 'أخرى' : i.section;
      if (sec != section) {
        section = sec;
        rows.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(sec, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
          ),
        );
      }
      final unit = i.qty.isEmpty ? '' : ' ${i.qty}';
      rows.add(
        CheckboxListTile(
          key: ValueKey('all-${i.id}'),
          controlAffinity: ListTileControlAffinity.leading,
          dense: true,
          value: i.inCart,
          onChanged: (v) => s.setInCartIn(i, v ?? false),
          title: Text(
            i.name,
            style: i.inCart
                ? TextStyle(decoration: TextDecoration.lineThrough, color: theme.colorScheme.outline)
                : null,
          ),
          subtitle: Text(
            [
              'الكمية ${i.wantQty}$unit',
              if (i.requestedBy.isNotEmpty && i.requestedBy != s.me) 'طلبه ${s.nameOf(i.requestedBy)}',
            ].join(' · '),
          ),
          secondary: Chip(
            label: Text(names[i.spaceId] ?? ''),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('كل القوائم معاً')),
      body: items.isEmpty
          ? const Center(child: Text('لا شيء مطلوب في قوائم العائلة.'))
          : ListView(padding: const EdgeInsets.only(bottom: 96), children: rows),
      bottomNavigationBar: items.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Row(
                  children: [
                    Expanded(child: Text('في السلة ${ticked.length} من ${items.length}')),
                    FilledButton.icon(
                      onPressed: ticked.isEmpty ? null : () => _finish(context, ticked),
                      icon: const Icon(Icons.done_all),
                      label: const Text('تم الشراء'),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Future<void> _finish(BuildContext context, List<ShopItem> ticked) async {
    final s = context.read<AppState>();
    if (s.simpleMode) {
      final n = await s.finishAllLists(amount: 0, accountId: '', categoryId: null, date: DateTime.now());
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('حُفظ $n صنف في سجل المشتريات')));
      }
      return;
    }
    final r = await askExpense(
      context,
      title: 'تم الشراء (${ticked.length} صنف)',
      help: 'اكتب إجمالي الفاتورة، ويُسجّل مصروفاً واحداً. كل صنف في السلة يخرج من قائمته.',
      categoryId: s.groceryCategoryId,
      optional: true,
    );
    if (r == null || !context.mounted) return;
    final n = await s.finishAllLists(
      amount: r.amount,
      accountId: r.accountId ?? '',
      categoryId: r.categoryId,
      date: r.date,
      note: r.note,
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(r.amount > 0 ? 'سُجّل المصروف وخرج $n صنف من القوائم' : 'خرج $n صنف من القوائم')),
      );
    }
  }
}
