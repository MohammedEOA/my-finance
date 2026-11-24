import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/purchases.dart';
import '../state/app_state.dart';
import '../state/forecast.dart';
import '../util/format.dart';
import 'widgets.dart';

/// «جدولة المقتنيات»: the month each thing on the wishlist is planned to be
/// bought in. Scheduled ones go into the budget as one line, «مقتنيات».
class WishPlanScreen extends StatelessWidget {
  const WishPlanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final now = DateTime.now();
    final thisMonth = DateTime(now.year, now.month);
    final open = s.wishlist.where((w) => !w.bought).toList();
    DateTime? at(WishItem w) {
      final m = s.wishMonth(w.id);
      // Planned for a month gone by and not bought: due now.
      return m != null && m.isBefore(thisMonth) ? thisMonth : m;
    }

    final byMonth = <DateTime, List<WishItem>>{};
    final later = <WishItem>[];
    for (final w in open) {
      final m = at(w);
      m == null ? later.add(w) : byMonth.putIfAbsent(m, () => []).add(w);
    }
    final months = byMonth.keys.toList()..sort();
    int sum(List<WishItem> l) => l.fold(0, (a, w) => a + (w.price ?? 0));
    return Scaffold(
      appBar: AppBar(title: const Text('جدولة المقتنيات')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 48),
        children: [
          Text(
            'اختر لكل غرض الشهر الذي تنوي شراءه فيه، فيدخل سعره في الميزانية بند «مقتنيات» في ذلك الشهر. '
            'ما لم تشتره في شهره يبقى في الشهر الحالي حتى تشتريه.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          if (open.isEmpty) const EmptyHint(icon: Icons.checklist, text: 'لا توجد مقتنيات لم تُشترَ بعد.'),
          for (final m in months)
            Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListTile(
                    title: Text(formatMonth(m), style: const TextStyle(fontWeight: FontWeight.bold)),
                    trailing: Text(
                      formatMoney(sum(byMonth[m]!)),
                      style: const TextStyle(color: expenseColor, fontWeight: FontWeight.w600),
                    ),
                  ),
                  for (final w in byMonth[m]!) _Row(w),
                ],
              ),
            ),
          if (later.isNotEmpty)
            Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListTile(
                    title: const Text('غير مجدولة', style: TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: const Text('لا تدخل في الميزانية'),
                    trailing: Text(formatMoney(sum(later))),
                  ),
                  for (final w in later) _Row(w),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final WishItem w;
  const _Row(this.w);

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final m = s.wishMonth(w.id);
    return ListTile(
      dense: true,
      title: Text(w.name),
      subtitle: Text(
        [
          if (w.category.isNotEmpty) w.category,
          w.price == null ? 'بلا سعر: اكتب سعره ليدخل الميزانية' : formatMoney(w.price!),
        ].join(' · '),
      ),
      trailing: OutlinedButton(
        onPressed: () => pickWishMonth(context, w),
        child: Text(m == null ? 'جدولة' : formatMonth(m)),
      ),
    );
  }
}

/// Picks (or clears) the month [w] is planned to be bought in.
Future<void> pickWishMonth(BuildContext context, WishItem w) async {
  final s = context.read<AppState>();
  final now = DateTime.now();
  final current = s.wishMonth(w.id);
  final months = [for (var i = 0; i < 36; i++) DateTime(now.year, now.month + i)];
  final picked = await showModalBottomSheet<(DateTime?,)>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text('متى تشتري «${w.name}»؟', style: Theme.of(ctx).textTheme.titleMedium),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in months)
                    ChoiceChip(
                      label: Text(DateFormat(m.year == now.year ? 'MMMM' : 'MMMM y', 'ar').format(m)),
                      selected: current == m,
                      onSelected: (_) => Navigator.pop(ctx, (m,)),
                    ),
                  if (current != null)
                    ActionChip(
                      avatar: const Icon(Icons.close, size: 18),
                      label: const Text('بلا جدولة'),
                      onPressed: () => Navigator.pop(ctx, (null,)),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
  if (picked == null) return;
  await s.setWishMonth(w.id, picked.$1);
}
