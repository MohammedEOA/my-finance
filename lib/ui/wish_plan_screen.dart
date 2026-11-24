import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/purchases.dart';
import '../state/app_state.dart';
import '../state/forecast.dart';
import '../state/wish_try.dart';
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
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (w.price != null)
            IconButton(
              tooltip: 'جرّب: هذا الشهر أم القادم؟',
              icon: const Icon(Icons.compare_arrows),
              onPressed: () => showWishTry(context, w),
            ),
          OutlinedButton(onPressed: () => pickWishMonth(context, w), child: Text(m == null ? 'جدولة' : formatMonth(m))),
        ],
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

/// «جرّب قبل أن تقرر»: buying [w] this month against next month, side by
/// side, in riyals. Nothing changes until one of them is saved.
Future<void> showWishTry(BuildContext context, WishItem w) async {
  final s = context.read<AppState>();
  final (now, later, base) = s.wishTry(w);
  final price = w.price ?? 0;
  final income = base.until != null ? base.untilName : 'نهاية الشهر';
  final saved = s.wishMonth(w.id);
  String name(DateTime m) => DateFormat('MMMM', 'ar').format(m);
  final picked = await showModalBottomSheet<DateTime>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      Widget cell(String t, {Color? c, bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Text(
          t,
          textAlign: TextAlign.center,
          style: TextStyle(color: c, fontWeight: bold ? FontWeight.w700 : null),
        ),
      );
      Color? neg(int v) => v < 0 ? expenseColor : null;
      TableRow line(String label, int a, int b) => TableRow(
        children: [
          Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(label)),
          cell(formatMoney(a), c: neg(a)),
          cell(formatMoney(b), c: neg(b)),
        ],
      );
      final gain = later.lowest - now.lowest;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('جرّب قبل أن تقرر: ${w.name}', style: theme.textTheme.titleMedium),
              Text(
                'السعر ${formatMoney(price)}. لا يتغير شيء حتى تحفظ أحد الخيارين.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Table(
                columnWidths: const {0: FlexColumnWidth(1.4), 1: FlexColumnWidth(), 2: FlexColumnWidth()},
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                border: TableBorder(horizontalInside: BorderSide(color: theme.dividerColor)),
                children: [
                  TableRow(
                    children: [
                      const SizedBox(),
                      cell('أشتريه في ${name(now.month)}', bold: true),
                      cell('أؤجله إلى ${name(later.month)}', bold: true),
                    ],
                  ),
                  line('أقل رصيد قبل $income', now.lowest, later.lowest),
                  line('الفواتير والأقساط وحدها قبل $income', now.lowestKnown, later.lowestKnown),
                  line('رصيد نهاية ${name(now.month)}', now.endThis, later.endThis),
                  line('رصيد نهاية ${name(later.month)}', now.endNext, later.endNext),
                  line('أقل رصيد نهاية شهر (6 أشهر)', now.lowestMonthEnd, later.lowestMonthEnd),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                [
                  if (gain > 0)
                    'التأجيل يُبقي معك ${formatMoney(gain)} أكثر حتى $income.'
                  else
                    'الشراء هذا الشهر لا يغيّر رصيدك قبل $income.',
                  if (now.lowestKnown < 0 && later.lowestKnown >= 0)
                    'لو اشتريته الآن لن يكفي الرصيد للفواتير والأقساط قبل $income، والتأجيل يكفيها.'
                  else if (now.lowest < 0 && later.lowest >= 0)
                    'لو اشتريته الآن ينزل رصيدك تحت الصفر مع مصروفك المعتاد، والتأجيل يتجنبه.'
                  else if (now.lowest >= 0)
                    'رصيدك يكفي للشراء هذا الشهر.',
                ].join(' '),
                style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonal(
                      onPressed: () => Navigator.pop(ctx, now.month),
                      child: Text(saved == now.month ? 'مجدول في ${name(now.month)}' : 'احفظ: ${name(now.month)}'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pop(ctx, later.month),
                      child: Text(
                        saved == later.month ? 'مجدول في ${name(later.month)}' : 'احفظ: ${name(later.month)}',
                      ),
                    ),
                  ),
                ],
              ),
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق بلا تغيير')),
            ],
          ),
        ),
      );
    },
  );
  if (picked != null && picked != saved) await s.setWishMonth(w.id, picked);
}
