import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/purchases.dart';
import '../state/app_state.dart';
import '../state/forecast.dart';
import '../util/format.dart';
import 'widgets.dart';

/// «مجدول: ديسمبر 2026 · 4 أقساط».
String wishScheduleText(AppState s, WishItem w) {
  final m = s.wishMonth(w.id);
  if (m == null) return 'غير مجدول';
  final n = s.wishInstallments(w.id);
  return 'مجدول: ${formatMonth(m)}${n > 1 ? ' · $n أقساط' : ''}';
}

/// «جدولة المقتنيات»: like the debts' payment plan, each thing on the wishlist
/// gets the month it is bought in, at once or in monthly installments, and the
/// months show what the wishlist asks in each. Scheduled ones go into the
/// budget as one line, «مقتنيات».
class WishPlanScreen extends StatelessWidget {
  const WishPlanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final now = DateTime.now();
    final thisMonth = DateTime(now.year, now.month);
    final open = s.wishlist.where((w) => !w.bought).toList();
    final later = open.where((w) => s.wishMonth(w.id) == null).toList();
    // The months from this one to the last payment planned.
    var last = thisMonth;
    for (final w in open) {
      final st = s.wishStart(w);
      if (st == null) continue;
      final end = DateTime(st.year, st.month + s.wishInstallments(w.id) - 1);
      if (end.isAfter(last)) last = end;
    }
    final months = [
      for (var m = thisMonth; !m.isAfter(last); m = DateTime(m.year, m.month + 1)) (m, s.wishPlannedIn(m)),
    ].where((e) => e.$2.isNotEmpty).toList();
    final scheduled = months.fold(0, (a, e) => a + e.$2.fold(0, (b, x) => b + x.$4));
    final peak = months.fold(0, (a, e) {
      final t = e.$2.fold(0, (b, x) => b + x.$4);
      return t > a ? t : a;
    });
    int sum(List<WishItem> l) => l.fold(0, (a, w) => a + (w.price ?? 0));
    return Scaffold(
      appBar: AppBar(
        title: const Text('جدولة المقتنيات'),
        actions: [
          if (open.isNotEmpty)
            IconButton(
              tooltip: 'توزيع تلقائي',
              icon: const Icon(Icons.auto_awesome),
              onPressed: () => spreadWishesSheet(context),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 48),
        children: [
          Text(
            'اختر لكل غرض شهر شرائه، دفعة واحدة أو بأقساط شهرية، أو وزّعها كلها تلقائياً على سنة أو سنتين. '
            'ما يُدفع في كل شهر يدخل الميزانية بند «مقتنيات».',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          if (open.isEmpty) const EmptyHint(icon: Icons.checklist, text: 'لا توجد مقتنيات لم تُشترَ بعد.'),
          if (open.isNotEmpty)
            Card(
              color: theme.colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _line('المجدول', formatMoney(scheduled)),
                    if (months.isNotEmpty) _line('على', '${_count(months.length)}، أعلاها ${formatMoney(peak)}'),
                    _line('غير مجدول', '${later.length} غرض · ${formatMoney(sum(later))}'),
                    if (later.isNotEmpty)
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: TextButton.icon(
                          onPressed: () => spreadWishesSheet(context),
                          icon: const Icon(Icons.auto_awesome, size: 18),
                          label: const Text('وزّعها على الأشهر'),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          if (months.isNotEmpty)
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final (m, items) in months)
                    ExpansionTile(
                      shape: const Border(),
                      title: Text(formatMonth(m), style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text(
                        items.map((x) => x.$1.name).join('، '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                      trailing: Text(
                        formatMoney(items.fold(0, (a, x) => a + x.$4)),
                        style: const TextStyle(color: expenseColor, fontWeight: FontWeight.w600),
                      ),
                      children: [
                        for (final (w, k, n, a) in items)
                          ListTile(
                            dense: true,
                            visualDensity: VisualDensity.compact,
                            title: Text(w.name),
                            subtitle: Text(n > 1 ? 'قسط $k من $n' : 'دفعة واحدة'),
                            trailing: Text(formatMoney(a)),
                            onTap: () => pickWishMonth(context, w),
                          ),
                      ],
                    ),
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
                  for (final w in later)
                    ListTile(
                      dense: true,
                      title: Text(w.name),
                      subtitle: Text(
                        [
                          if (w.category.isNotEmpty) w.category,
                          w.price == null ? 'بلا سعر: اكتب سعره ليدخل الميزانية' : formatMoney(w.price!),
                        ].join(' · '),
                      ),
                      trailing: OutlinedButton(onPressed: () => pickWishMonth(context, w), child: const Text('جدولة')),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static String _count(int n) => n == 1 ? 'شهر واحد' : (n == 2 ? 'شهرين' : (n <= 10 ? '$n أشهر' : '$n شهراً'));

  static Widget _line(String a, String b) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Expanded(child: Text(a)),
        Text(b, style: const TextStyle(fontWeight: FontWeight.w600)),
      ],
    ),
  );
}

/// The month [w] is bought in and in how many monthly installments (or no schedule).
Future<void> pickWishMonth(BuildContext context, WishItem w) async {
  final s = context.read<AppState>();
  final now = DateTime.now();
  var month = s.wishMonth(w.id);
  var n = s.wishInstallments(w.id);
  final count = TextEditingController(text: n > 1 ? '$n' : '');
  final months = [DateTime(now.year, now.month), DateTime(now.year, now.month + 1)];
  final picked = await showModalBottomSheet<(DateTime?, int)>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final theme = Theme.of(ctx);
        final price = w.price ?? 0;
        return SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('متى تشتري «${w.name}»؟', style: theme.textTheme.titleMedium),
                if (price > 0) Text('السعر ${formatMoney(price)}', style: theme.textTheme.bodySmall),
                const SizedBox(height: 12),
                TextField(
                  controller: count,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'عدد الأقساط', helperText: '1 أو فارغ = دفعة واحدة'),
                  onChanged: (v) => set(() => n = _count(v)),
                ),
                if (n > 1 && price > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('${formatMoney(price ~/ n)} شهرياً لمدة $n أشهر', style: theme.textTheme.bodySmall),
                  ),
                const SizedBox(height: 12),
                Text(n > 1 ? 'شهر القسط الأول' : 'شهر الشراء', style: theme.textTheme.titleSmall),
                const SizedBox(height: 6),
                Row(
                  children: [
                    IconButton(
                      tooltip: 'الشهر السابق',
                      icon: const Icon(Icons.chevron_right),
                      onPressed: month == null || !month!.isAfter(months.first)
                          ? null
                          : () => set(() => month = DateTime(month!.year, month!.month - 1)),
                    ),
                    Expanded(
                      child: Text(
                        month == null ? 'اضغط السهم لاختيار الشهر' : formatMonth(month!),
                        textAlign: TextAlign.center,
                        style: month == null ? theme.textTheme.bodySmall : theme.textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      tooltip: 'الشهر التالي',
                      icon: const Icon(Icons.chevron_left),
                      onPressed: () =>
                          set(() => month = month == null ? months[1] : DateTime(month!.year, month!.month + 1)),
                    ),
                  ],
                ),
                if (month != null && n > 1)
                  Text(
                    'آخر قسط ${formatMonth(DateTime(month!.year, month!.month + n - 1))}',
                    style: theme.textTheme.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    if (s.wishMonth(w.id) != null)
                      TextButton(onPressed: () => Navigator.pop(ctx, (null, 1)), child: const Text('بلا جدولة')),
                    const Spacer(),
                    FilledButton(
                      onPressed: month == null ? null : () => Navigator.pop(ctx, (month, n)),
                      child: const Text('حفظ'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
  if (picked != null) await s.setWishMonth(w.id, picked.$1, installments: picked.$2);
}

/// The installments typed (Arabic digits too): 1 to 60, 1 when empty.
int _count(String v) {
  const ar = '٠١٢٣٤٥٦٧٨٩';
  final t = v.trim().split('').map((c) => ar.contains(c) ? '${ar.indexOf(c)}' : c).join();
  return (int.tryParse(t) ?? 1).clamp(1, 60);
}

/// «توزيع تلقائي»: spreads the wishlist over a period, the month totals kept even.
Future<void> spreadWishesSheet(BuildContext context) async {
  final s = context.read<AppState>();
  final now = DateTime.now();
  var months = 12;
  var fromNext = true;
  var all = false;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final theme = Theme.of(ctx);
        final items = s.wishlist.where((w) => !w.bought && (all || s.wishMonth(w.id) == null)).toList();
        final total = items.fold(0, (a, w) => a + (w.price ?? 0));
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('توزيع المقتنيات على الأشهر', style: theme.textTheme.titleMedium),
                Text(
                  'يوزّعها بحيث تتقارب مبالغ الأشهر، ويبقي عدد أقساط كل غرض كما اخترته. تستطيع تعديل أي غرض بعدها.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Text('خلال', style: theme.textTheme.titleSmall),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final c in [6, 12, 18, 24])
                      ChoiceChip(
                        label: Text(c == 12 ? 'سنة' : (c == 24 ? 'سنتين' : '$c أشهر')),
                        selected: months == c,
                        onSelected: (_) => set(() => months = c),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text('تبدأ من', style: theme.textTheme.titleSmall),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('هذا الشهر'),
                      selected: !fromNext,
                      onSelected: (_) => set(() => fromNext = false),
                    ),
                    ChoiceChip(
                      label: const Text('الشهر القادم'),
                      selected: fromNext,
                      onSelected: (_) => set(() => fromNext = true),
                    ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('أعد توزيع المجدول أيضاً'),
                  subtitle: Text(all ? 'كل ما لم يُشترَ' : 'غير المجدول فقط'),
                  value: all,
                  onChanged: (v) => set(() => all = v),
                ),
                Text(
                  '${items.length} غرض · ${formatMoney(total)} · قرابة ${formatMoney(total ~/ months)} شهرياً',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: items.isEmpty ? null : () => Navigator.pop(ctx, true),
                  child: const Text('وزّع'),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
  if (ok != true) return;
  await s.spreadWishes(
    s.wishlist.where((w) => !w.bought && (all || s.wishMonth(w.id) == null)).toList(),
    from: DateTime(now.year, now.month + (fromNext ? 1 : 0)),
    months: months,
  );
}
