import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:provider/provider.dart';

import '../data/purchases.dart';
import '../state/app_state.dart';
import '../state/forecast.dart';
import '../util/format.dart';
import 'widgets.dart';

/// «مجدول: ديسمبر 2026 – مارس 2027».
String wishScheduleText(AppState s, WishItem w) {
  final first = s.wishMonth(w.id), last = s.wishLastMonth(w);
  if (first == null || last == null) return 'غير مجدول';
  return first == last ? 'مجدول: ${formatMonth(first)}' : 'مجدول: ${formatMonth(first)} – ${formatMonth(last)}';
}

/// «جدولة المقتنيات», like the debts' payment plan: pick a month on top, type
/// how much goes to each thing in it (⟳ repeats it on the next months until its
/// price is covered), and see each month's total. It goes into the budget as
/// one line, «مقتنيات».
class WishPlanScreen extends StatefulWidget {
  const WishPlanScreen({super.key});

  @override
  State<WishPlanScreen> createState() => _WishPlanScreenState();
}

class _WishPlanScreenState extends State<WishPlanScreen> {
  int _month = 0;
  final _chipKeys = <int, GlobalKey>{};

  void _go(int k, int count) {
    if (k < 0 || k >= count) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _month = k);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _chipKeys[k]?.currentContext;
      if (c != null) Scrollable.ensureVisible(c, alignment: 0.5, duration: const Duration(milliseconds: 250));
    });
  }

  /// From this month to a year after the last planned month (two years at least).
  List<DateTime> _months(AppState s, List<WishItem> open) {
    final now = DateTime.now();
    var last = DateTime(now.year + 2, now.month - 1);
    for (final w in open) {
      final m = s.wishLastMonth(w);
      if (m != null && DateTime(m.year, m.month + 12).isAfter(last)) last = DateTime(m.year, m.month + 12);
    }
    return [for (var m = DateTime(now.year, now.month); !m.isAfter(last); m = DateTime(m.year, m.month + 1)) m];
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final open = s.wishlist.where((w) => !w.bought && (w.price ?? 0) > 0).toList();
    final noPrice = s.wishlist.where((w) => !w.bought && (w.price ?? 0) <= 0).toList();
    final months = _months(s, open);
    if (_month >= months.length) _month = 0;
    final month = months[_month];
    int total(DateTime m) => s.wishPlannedIn(m).fold(0, (a, x) => a + x.$2);
    return Scaffold(
      appBar: AppBar(
        title: const Text('جدولة المقتنيات'),
        actions: [
          if (open.isNotEmpty)
            TextButton.icon(
              onPressed: () => spreadWishesSheet(context),
              icon: const Icon(Icons.auto_awesome, size: 18),
              label: const Text('توزيع تلقائي'),
            ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 76,
            child: ListView(
              key: const PageStorageKey('wish-months'),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              children: [
                for (var k = 0; k < months.length; k++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      key: _chipKeys.putIfAbsent(k, GlobalKey.new),
                      selected: k == _month,
                      onSelected: (_) => _go(k, months.length),
                      label: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            DateFormat(
                              months[k].year == DateTime.now().year ? 'MMMM' : 'MMMM y',
                              'ar',
                            ).format(months[k]),
                          ),
                          Text(formatMoney(total(months[k]), withCurrency: false), style: theme.textTheme.bodySmall),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            // Swipe sideways to move between months (right = next, as in Arabic).
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragEnd: (e) {
                final v = e.primaryVelocity ?? 0;
                if (v.abs() < 300) return;
                _go(_month + (v > 0 ? 1 : -1), months.length);
              },
              child: ListView(
                padding: const EdgeInsets.only(bottom: 48),
                children: [
                  Card(
                    margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: ListTile(
                      title: Text('مجموع ${formatMonth(month)}'),
                      trailing: Text(
                        formatMoney(total(month)),
                        style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  if (open.isEmpty)
                    const EmptyHint(icon: Icons.checklist, text: 'لا توجد مقتنيات بسعر لم تُشترَ بعد.')
                  else
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                      child: Text(
                        'اكتب كم ستدفع لكل غرض في هذا الشهر (كاملاً أو قسطاً). زر ⟳ يكرر المبلغ على الأشهر التالية حتى يكتمل سعره. '
                        'مجموع كل شهر يدخل الميزانية بند «مقتنيات».',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  for (final w in open)
                    _WishRow(key: ValueKey('${w.id}-${month.year}-${month.month}'), w: w, month: month),
                  if (noPrice.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                      child: Text(
                        'بلا سعر (اكتب سعره في المقتنيات لتجدوله): ${noPrice.map((w) => w.name).join('، ')}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WishRow extends StatefulWidget {
  final WishItem w;
  final DateTime month;
  const _WishRow({super.key, required this.w, required this.month});

  @override
  State<_WishRow> createState() => _WishRowState();
}

class _WishRowState extends State<_WishRow> {
  late final _c = TextEditingController(text: _textFor(context.read<AppState>()));
  final _focus = FocusNode();

  String get _key => '${widget.month.year}-${widget.month.month.toString().padLeft(2, '0')}';

  String _textFor(AppState s) {
    final v = s.wishPlan(widget.w)[_key];
    return v == null ? '' : formatMoney(v, withCurrency: false, mask: false);
  }

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _save();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    _c.dispose();
    super.dispose();
  }

  int? get _value {
    final t = _c.text.trim();
    if (t.isEmpty || RegExp(r'^[0٠.,٫]+$').hasMatch(t)) return 0;
    return parseMoney(t);
  }

  Future<void> _save() async {
    final v = _value;
    final s = context.read<AppState>();
    if (v == null || v == (s.wishPlan(widget.w)[_key] ?? 0)) return;
    await s.setWishPlan(widget.w, widget.month, v);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final w = s.wishlist.where((x) => x.id == widget.w.id).firstOrNull ?? widget.w;
    final theme = Theme.of(context);
    final after = s.wishLeftAfterPlan(w);
    final want = _textFor(s);
    if (!_focus.hasFocus && _c.text != want) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_focus.hasFocus) _c.text = want;
      });
    }
    return ListTile(
      title: Text(w.name),
      subtitle: Text.rich(
        TextSpan(
          style: theme.textTheme.bodySmall,
          children: [
            TextSpan(text: 'السعر ${formatMoney(w.price ?? 0)}${w.category.isEmpty ? '' : ' · ${w.category}'}\n'),
            TextSpan(
              text: after > 0
                  ? 'بعد الجدولة يبقى ${formatMoney(after)}'
                  : (after < 0 ? 'الجدولة أكثر من السعر بـ ${formatMoney(-after)}' : 'مجدول كاملاً ✓'),
              style: TextStyle(color: after == 0 ? incomeColor : expenseColor, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
      isThreeLine: true,
      trailing: SizedBox(
        width: 150,
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _c,
                focusNode: _focus,
                textAlign: TextAlign.center,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onSubmitted: (_) => _save(),
                decoration: const InputDecoration(isDense: true, hintText: '0'),
              ),
            ),
            IconButton(
              tooltip: 'كرر على الأشهر التالية',
              icon: const Icon(Icons.repeat),
              onPressed: () async {
                await _save();
                final v = _value ?? 0;
                if (v <= 0 || !context.mounted) return;
                await context.read<AppState>().fillWishPlan(w, widget.month, v);
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text('كُرر ${formatMoney(v)} لـ«${w.name}» حتى يكتمل سعره')));
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// «توزيع تلقائي»: the wishlist over a period, about the same amount each month.
Future<void> spreadWishesSheet(BuildContext context) async {
  final s = context.read<AppState>();
  final now = DateTime.now();
  var months = 12;
  var fromNext = true;
  var all = false;
  List<WishItem> items() =>
      s.wishlist.where((w) => !w.bought && (w.price ?? 0) > 0 && (all || s.wishPlan(w).isEmpty)).toList();
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final theme = Theme.of(ctx);
        final list = items();
        final total = list.fold(0, (a, w) => a + (w.price ?? 0));
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('توزيع المقتنيات على الأشهر', style: theme.textTheme.titleMedium),
                Text(
                  'يوزّعها بالترتيب بمبلغ متقارب كل شهر، وقد يمتد الغرض على شهرين. تستطيع تعديل أي شهر بعدها.',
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
                  '${list.length} غرض · ${formatMoney(total)} · قرابة ${formatMoney(total ~/ months)} شهرياً',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: list.isEmpty ? null : () => Navigator.pop(ctx, true),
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
  await s.spreadWishes(items(), from: DateTime(now.year, now.month + (fromNext ? 1 : 0)), months: months);
}
