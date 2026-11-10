import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../data/purchases.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'purchases_common.dart';
import 'widgets.dart';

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
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
      children: [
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
                Text('${open.length} غرض · تم ${done.length}'),
              ],
            ),
          ),
        ),
        for (final e in groups.entries)
          Card(
            child: ExpansionTile(
              initiallyExpanded: true,
              shape: const Border(),
              title: Text(e.key, style: const TextStyle(fontWeight: FontWeight.bold)),
              leading: IconButton(
                tooltip: 'تعديل اسم التصنيف',
                icon: const Icon(Icons.edit_outlined, size: 20),
                onPressed: () => _renameCategory(context, e.value.first.category),
              ),
              subtitle: Text(
                '${e.value.length} غرض · ${formatMoney(e.value.fold(0, (sum, w) => sum + (w.price ?? 0)))}',
              ),
              children: [for (final w in e.value) _WishTile(w)],
            ),
          ),
        if (done.isNotEmpty)
          Card(
            child: ExpansionTile(
              shape: const Border(),
              title: Text('تم شراؤها (${done.length})'),
              children: [for (final w in done) _WishTile(w)],
            ),
          ),
      ],
    );
  }
}

Future<void> _renameCategory(BuildContext context, String from) async {
  final c = TextEditingController(text: from);
  final to = await showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('اسم التصنيف'),
      content: TextField(controller: c, autofocus: true),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('حفظ')),
      ],
    ),
  );
  if (to != null && to != from && context.mounted) await context.read<AppState>().renameWishCategory(from, to);
}

class _WishTile extends StatelessWidget {
  final WishItem w;
  const _WishTile(this.w);

  @override
  Widget build(BuildContext context) {
    final me = context.read<AppState>().me;
    final sub = [
      if (w.requestedBy.isNotEmpty && w.requestedBy != me && !w.bought) 'طلبه ${w.requestedBy}',
      if (w.detail.isNotEmpty) w.detail,
      if (w.bought && w.boughtDate != null) 'اشتُري ${formatShortDate(w.boughtDate!)}',
    ].join('\n');
    return ListTile(
      leading: Checkbox(value: w.bought, onChanged: (v) => _toggle(context, v ?? false)),
      title: Text(
        w.name,
        style: w.bought
            ? TextStyle(decoration: TextDecoration.lineThrough, color: Theme.of(context).colorScheme.outline)
            : null,
      ),
      subtitle: sub.isEmpty ? null : Text(sub, maxLines: 3, overflow: TextOverflow.ellipsis),
      trailing: w.price == null ? null : Text(formatMoney(w.price!)),
      onTap: () => editWish(context, w),
      onLongPress: w.detail.isEmpty
          ? null
          : () {
              Clipboard.setData(ClipboardData(text: w.detail));
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('نُسخ التفصيل')));
            },
    );
  }

  Future<void> _toggle(BuildContext context, bool bought) async {
    final s = context.read<AppState>();
    if (!bought) {
      await s.unmarkWishBought(w);
      return;
    }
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
}

Future<void> editWish(BuildContext context, WishItem? w) =>
    showModalBottomSheet(context: context, isScrollControlled: true, builder: (_) => _WishForm(w));

class _WishForm extends StatefulWidget {
  final WishItem? w;
  const _WishForm(this.w);

  @override
  State<_WishForm> createState() => _WishFormState();
}

class _WishFormState extends State<_WishForm> {
  late final _name = TextEditingController(text: widget.w?.name);
  late final _cat = TextEditingController(text: widget.w?.category);
  late final _detail = TextEditingController(text: widget.w?.detail);
  late final _price = TextEditingController(
    text: widget.w?.price == null ? '' : formatMoney(widget.w!.price!, withCurrency: false),
  );
  String? _error;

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
                    tooltip: 'حذف',
                    onPressed: () async {
                      Navigator.pop(context);
                      await s.deleteWish(widget.w!.id);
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
            if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 16),
            FilledButton(onPressed: _save, child: const Text('حفظ')),
          ],
        ),
      ),
    );
  }
}
