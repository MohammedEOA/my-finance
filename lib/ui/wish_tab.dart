import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';

import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../data/purchases.dart';
import '../state/app_state.dart';
import '../state/forecast.dart';
import '../util/format.dart';
import 'price_hunt_screen.dart';
import 'purchases_common.dart';
import 'specs_screen.dart';
import 'feedback.dart';
import 'widgets.dart';
import 'wish_installments.dart';
import 'wish_plan_screen.dart';
import 'unsaved_guard.dart';

/// One-off purchases to remember (not recorded as spent until bought).
class WishTab extends StatelessWidget {
  const WishTab({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    if (s.wishlist.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const EmptyHint(icon: Icons.checklist, text: 'لا توجد مقتنيات بعد.\nسجّل ما تنوي شراءه حتى لا تنساه.'),
          TextButton.icon(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SpecsGuideScreen())),
            icon: const Icon(Icons.fact_check_outlined, size: 18),
            label: const Text('دليل المواصفات'),
          ),
        ],
      );
    }
    final open = s.wishlist.where((w) => !w.bought).toList();
    final done = s.wishlist.where((w) => w.bought).toList()
      ..sort((a, b) => (b.boughtDate ?? DateTime(2000)).compareTo(a.boughtDate ?? DateTime(2000)));
    final groups = <String, List<WishItem>>{};
    for (final w in open) {
      groups.putIfAbsent(w.category.isEmpty ? 'أخرى' : w.category, () => []).add(w);
    }
    final theme = Theme.of(context);
    final byPriority = open.length > 1 && s.prefs['wish_view'] == 'priority';
    final ranked = byPriority ? s.wishesByPriority : const <WishItem>[];
    final header = <Widget>[
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('باقي للشراء', style: theme.textTheme.bodySmall),
                    Text(formatMoney(s.wishRemaining), style: theme.textTheme.headlineSmall),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('${open.length} غرض · تم ${done.length}'),
                  TextButton.icon(
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WishPlanScreen())),
                    icon: const Icon(Icons.event_note, size: 18),
                    label: const Text('جدولة الشراء'),
                  ),
                  TextButton.icon(
                    onPressed: () =>
                        Navigator.push(context, MaterialPageRoute(builder: (_) => const SpecsGuideScreen())),
                    icon: const Icon(Icons.fact_check_outlined, size: 18),
                    label: const Text('دليل المواصفات'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      if (open.length > 1)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: false, label: Text('حسب التصنيف'), icon: Icon(Icons.category_outlined)),
              ButtonSegment(value: true, label: Text('حسب الأولوية'), icon: Icon(Icons.low_priority)),
            ],
            selected: {byPriority},
            onSelectionChanged: (v) => s.setPref('wish_view', v.first ? 'priority' : null),
          ),
        ),
      if (byPriority)
        Text(
          'اسحب من المقبض ⠿ لترتيب الأهم أولاً، ولا يتغير تصنيفه. التوزيع التلقائي على الأشهر يتبع هذا الترتيب.',
          style: theme.textTheme.bodySmall,
        ),
    ];
    final doneCard = done.isEmpty
        ? null
        : Card(
            child: ExpansionTile(
              shape: const Border(),
              title: Text('تم شراؤها (${done.length})'),
              children: [for (final w in done) _WishTile(w)],
            ),
          );
    if (byPriority) {
      // The page itself is the list being reordered, so it scrolls while an item is dragged.
      return ReorderableListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
        buildDefaultDragHandles: false,
        header: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: header),
        footer: doneCard,
        onReorderItem: (from, to) {
          final ids = [for (final w in ranked) w.id];
          ids.insert(to, ids.removeAt(from));
          s.setWishPriority(ids);
        },
        children: [
          for (var k = 0; k < ranked.length; k++)
            Card(
              key: ValueKey(ranked[k].id),
              margin: const EdgeInsets.symmetric(vertical: 2),
              child: _WishTile(ranked[k], rank: k + 1),
            ),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
      children: [
        ...header,
        for (final e in groups.entries)
          Card(
            child: ExpansionTile(
              initiallyExpanded: true,
              shape: const Border(),
              title: Text(e.key, style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(
                '${e.value.length} غرض · ${formatMoney(e.value.fold(0, (sum, w) => sum + (w.price ?? 0)))}',
              ),
              children: [for (final w in e.value) _WishTile(w)],
            ),
          ),
        ?doneCard,
      ],
    );
  }
}

class _WishTile extends StatelessWidget {
  final WishItem w;

  /// Its place in «حسب الأولوية» (from 1; null: shown under its category).
  final int? rank;
  const _WishTile(this.w, {this.rank});

  @override
  Widget build(BuildContext context) {
    final st = context.read<AppState>();
    final me = st.me;
    final sub = [
      if (rank != null && w.category.isNotEmpty) w.category,
      if (w.requestedBy.isNotEmpty && w.requestedBy != me && !w.bought) 'طلبه ${st.nameOf(w.requestedBy)}',
      if (!w.bought)
        if (st.wishMonth(w.id) != null) wishScheduleText(st, w),
      if (w.bought && w.boughtDate != null) 'اشتُري ${formatShortDate(w.boughtDate!)}',
      if (w.bought && st.wishInstallments(w) != null) 'بالتقسيط',
    ].join(' · ');
    // One or two lines an item, so more fit on the screen; buying is inside its window.
    return ListTile(
      dense: true,
      visualDensity: VisualDensity.compact,
      title: Text(
        rank == null ? w.name : '$rank. ${w.name}',
        style: w.bought
            ? TextStyle(decoration: TextDecoration.lineThrough, color: Theme.of(context).colorScheme.outline)
            : null,
      ),
      subtitle: sub.isEmpty ? null : Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: rank == null
          ? (w.price == null ? null : Text(formatMoney(w.price!)))
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (w.price != null) Text(formatMoney(w.price!)),
                ReorderableDragStartListener(
                  index: rank! - 1,
                  child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.drag_indicator)),
                ),
              ],
            ),
      onTap: () => editWish(context, w),
      onLongPress: w.detail.isEmpty
          ? null
          : () {
              Clipboard.setData(ClipboardData(text: w.detail));
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('نُسخ التفصيل')));
            },
    );
  }
}

/// «اشتريته»: marks it bought, with its price as an expense if written.
Future<void> buyWish(BuildContext context, WishItem w) async {
  final s = context.read<AppState>();
  final r = await askExpense(
    context,
    title: 'اشتريت «${w.name}»',
    help: 'اكتب المبلغ لتسجيله مصروفاً، أو اتركه فارغاً إن سجّلته من قبل.',
    amount: w.price,
    categoryId: w.category == 'السيارة' ? s.categoryIdNamed(const ['صيانة السيارة', 'السيارة']) : null,
    optional: true,
  );
  if (r == null) return;
  await s.markWishBought(
    w,
    amount: r.amount > 0 ? r.amount : null,
    accountId: r.accountId,
    categoryId: r.categoryId,
    date: r.date,
  );
}

Future<void> editWish(BuildContext context, WishItem? w, {String? category}) => showFormSheet(
  context: context,
  isScrollControlled: true,
  builder: (_) => _WishForm(w, category: category),
);

class _WishForm extends StatefulWidget {
  final WishItem? w;
  final String? category;
  const _WishForm(this.w, {this.category});

  @override
  State<_WishForm> createState() => _WishFormState();
}

class _WishFormState extends State<_WishForm> {
  late final _name = TextEditingController(text: widget.w?.name);
  late final _cat = TextEditingController(text: widget.w?.category ?? widget.category);
  late final _detail = TextEditingController(text: widget.w?.detail);
  late final _price = TextEditingController(
    text: widget.w?.price == null ? '' : formatMoney(widget.w!.price!, withCurrency: false),
  );
  String? _error;

  /// Closes the window, then [next] on the page under it.
  void _then(Future<void> Function(BuildContext, WishItem) next) {
    final nav = Navigator.of(context);
    final w = widget.w!;
    nav.pop();
    next(nav.context, w);
  }

  Future<void> _save() async {
    final pt = _price.text.trim();
    final price = pt.isEmpty ? null : parseMoney(pt);
    if (_name.text.trim().isEmpty || (pt.isNotEmpty && price == null)) {
      setState(() => _error = 'اكتب الاسم، والسعر بالأرقام');
      return;
    }
    final old = widget.w;
    await context.read<AppState>().saveWish(
      WishItem(
        id: old?.id ?? newId(),
        category: _cat.text.trim(),
        name: _name.text.trim(),
        detail: _detail.text.trim(),
        price: price,
        bought: old?.bought ?? false,
        boughtDate: old?.boughtDate,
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
          spacing: 10,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(widget.w == null ? 'غرض جديد' : 'تعديل', style: Theme.of(context).textTheme.titleLarge),
                ),
                if (widget.w != null)
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: tr('حذف'),
                    onPressed: () async {
                      final w = widget.w!;
                      final id = w.id;
                      final inst = s.wishInstallments(w);
                      if (inst != null) {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: Text('حذف «${w.name}»؟'),
                            content: Text(
                              'اشتريته بالتقسيط: يُحذف معه القسط الأول من العمليات، '
                              'وفواتير الأقساط الباقية (${s.wishInstallmentsLeft(w).$1} بمجموع ${formatMoney(s.wishInstallmentsLeft(w).$2)}) من المجدولة والميزانية. '
                              'الأقساط التي سجّلت سدادها تبقى في العمليات.',
                            ),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
                              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('احذف')),
                            ],
                          ),
                        );
                        if (ok != true || !context.mounted) return;
                      }
                      Navigator.pop(context);
                      final undo = await s.deleteWish(id);
                      showUndo('حُذف «${w.name}»', undo);
                    },
                  ),
              ],
            ),
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'ماذا تريد أن تشتري؟'),
            ),
            SuggestField(
              controller: _cat,
              label: 'التصنيف (لمن أو لأي شيء)',
              options: s.wishlist.map((w) => w.category),
            ),
            TextField(
              controller: _price,
              onTap: () => cursorToEnd(_price),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'السعر التقريبي (اختياري)', suffixText: 'ر.س'),
            ),
            TextField(
              controller: _detail,
              maxLines: 3,
              minLines: 1,
              decoration: const InputDecoration(labelText: 'تفاصيل أو رابط (اختياري)'),
            ),
            if (widget.w != null)
              Consumer<AppState>(
                builder: (context, st, _) {
                  final p = st.specForWish(widget.w!);
                  final best = p?.ranked.firstOrNull;
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.fact_check_outlined),
                    title: const Text('المواصفات والمرشحون'),
                    subtitle: Text(
                      p == null
                          ? 'ما يجب أن يتوفر فيه، والمنتجات التي تفكر فيها'
                          : '${p.criteria.length} بند · ${p.candidates.length} مرشح${best == null ? '' : ' · الأقرب: ${best.name}'}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => _then(openSpecOfWish),
                  );
                },
              ),
            if (widget.w != null && !widget.w!.bought)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.price_check),
                title: const Text('قارن الأسعار في المتاجر'),
                subtitle: const Text('أرخص سعر له في قوقل للتسوق والمتاجر'),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => PriceHuntScreen(want: wantOfWish(widget.w!))),
                ),
              ),
            if (widget.w != null && !widget.w!.bought)
              Consumer<AppState>(
                builder: (context, st, _) {
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.event_note),
                    title: Text(wishScheduleText(st, widget.w!)),
                    subtitle: const Text('جدولة الدفع على الأشهر (تدخل الميزانية)'),
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WishPlanScreen())),
                  );
                },
              ),
            if (widget.w != null && !widget.w!.bought)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        icon: const Icon(Icons.shopping_bag_outlined),
                        label: const Text('اشتريته'),
                        onPressed: () => _then((ctx, w) => buyWish(ctx, w)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.credit_score_outlined),
                        label: const Text('بالتقسيط'),
                        onPressed: () => _then(buyInInstallmentsSheet),
                      ),
                    ),
                  ],
                ),
              ),
            if (widget.w != null && widget.w!.bought)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.undo),
                title: const Text('إلغاء تسجيل الشراء'),
                subtitle: Text(
                  s.wishInstallments(widget.w!) != null
                      ? 'يعود لم يُشترَ، ويُحذف القسط الأول وفواتير الأقساط الباقية. الأقساط التي سجّلت سدادها تبقى في العمليات'
                      : 'يعود لم يُشترَ، ويُحذف مصروف شرائه إن سُجّل',
                ),
                onTap: () async {
                  final w = widget.w!;
                  Navigator.pop(context);
                  await s.unmarkWishBought(w);
                },
              ),
            if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 16),
            FilledButton(onPressed: _save, child: const Text('حفظ')),
          ],
        ),
      ),
    );
  }
}
