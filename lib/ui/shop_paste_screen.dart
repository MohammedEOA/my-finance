import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../data/purchases.dart';
import '../state/app_state.dart';
import '../state/shop_paste.dart';
import '../util/format.dart';

/// A pasted shopping list put on the list in one go: same names are taken,
/// a close name (a spelling slip, a missing word) waits for «نعم» or «لا».
class ShopPasteScreen extends StatefulWidget {
  const ShopPasteScreen({super.key});

  @override
  State<ShopPasteScreen> createState() => _ShopPasteScreenState();
}

/// What to do with one line.
sealed class _Pick {
  const _Pick();
}

class _Use extends _Pick {
  final ShopItem item;
  const _Use(this.item);
}

class _New extends _Pick {
  const _New();
}

class _Skip extends _Pick {
  const _Skip();
}

class _Ask extends _Pick {
  const _Ask();
}

class _ShopPasteScreenState extends State<ShopPasteScreen> {
  void _say(String msg) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  final _text = TextEditingController();
  List<PastedLine>? _lines;
  List<_Pick> _picks = [];
  bool _saving = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final c = await Clipboard.getData(Clipboard.kTextPlain);
    final t = c?.text?.trim() ?? '';
    if (t.isEmpty) {
      if (mounted) _say('لا يوجد نص منسوخ');
      return;
    }
    _text.text = t;
    _match();
  }

  void _match() {
    final s = context.read<AppState>();
    final lines = matchPasted(_text.text, s.shopItems);
    setState(() {
      _lines = lines;
      _picks = [
        for (final l in lines)
          if (l.exact) _Use(l.match!) else if (l.match != null) const _Ask() else const _Skip(),
      ];
    });
  }

  int get _asking => _picks.whereType<_Ask>().length;

  Future<void> _save() async {
    final s = context.read<AppState>();
    final lines = _lines!;
    setState(() => _saving = true);
    var n = 0;
    final done = <String>{};
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      switch (_picks[i]) {
        case _Use(:final item):
          if (!done.add(item.id)) continue;
          final now = s.shopItem(item.id) ?? item;
          await s.saveShopItem(
            now.copyWith(needed: true, inCart: now.needed && now.inCart, needQty: l.qty > 0 ? l.qty : now.needQty),
          );
          n++;
        case _New():
          await s.saveShopItem(ShopItem(id: newId(), name: l.name, needed: true, needQty: l.qty > 1 ? l.qty : 0));
          n++;
        case _Skip() || _Ask():
          break;
      }
    }
    if (!mounted) return;
    _say(n == 0 ? 'لم يُضف شيء' : 'أُضيف $n إلى قائمة التسوق');
    Navigator.pop(context);
  }

  Widget _line(PastedLine l, int i, ThemeData theme) {
    final pick = _picks[i];
    void set(_Pick p) => setState(() => _picks[i] = p);
    final qty = l.qty > 0 ? ' × ${l.qty}' : '';
    final choices = [?l.match, ...l.others];
    Widget others() => PopupMenuButton<ShopItem?>(
      tooltip: tr('اختر صنفاً آخر'),
      onSelected: (v) => set(v == null ? const _New() : _Use(v)),
      itemBuilder: (_) => [
        for (final c in choices) PopupMenuItem(value: c, child: Text(c.name)),
        PopupMenuItem(value: null, child: Text('صنف جديد «${l.name}»')),
      ],
      child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.more_vert, size: 20)),
    );
    return switch (pick) {
      _Use(:final item) => ListTile(
        leading: Icon(Icons.check_circle, color: theme.colorScheme.primary),
        title: Text('${item.name}$qty'),
        subtitle: shopKey(item.name) == shopKey(l.name) ? null : Text('كتبت: ${l.raw}'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(tooltip: tr('إلغاء'), icon: const Icon(Icons.close, size: 20), onPressed: () => set(const _Skip())),
            others(),
          ],
        ),
      ),
      _New() => ListTile(
        leading: Icon(Icons.add_circle_outline, color: theme.colorScheme.primary),
        title: Text('${l.name}$qty'),
        subtitle: const Text('صنف جديد'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(tooltip: tr('إلغاء'), icon: const Icon(Icons.close, size: 20), onPressed: () => set(const _Skip())),
            others(),
          ],
        ),
      ),
      _Ask() => Card(
        color: theme.colorScheme.tertiaryContainer,
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('كتبت «${l.raw}»', style: theme.textTheme.bodySmall),
              Text('هل تقصد «${l.match!.name}»؟', style: const TextStyle(fontWeight: FontWeight.w700)),
              Row(
                children: [
                  FilledButton.tonal(onPressed: () => set(_Use(l.match!)), child: const Text('نعم')),
                  const SizedBox(width: 8),
                  OutlinedButton(onPressed: () => set(const _Skip()), child: const Text('لا، ألغِه')),
                  const Spacer(),
                  others(),
                ],
              ),
            ],
          ),
        ),
      ),
      _Skip() => ListTile(
        leading: Icon(Icons.remove_circle_outline, color: theme.colorScheme.outline),
        title: Text(l.raw, style: TextStyle(color: theme.colorScheme.outline)),
        subtitle: Text(l.match == null ? 'غير موجود في أصنافك' : 'لن يُضاف'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (l.match != null)
              TextButton(onPressed: () => set(_Use(l.match!)), child: Text(l.match!.name))
            else
              TextButton(onPressed: () => set(const _New()), child: const Text('أضفه صنفاً')),
            if (choices.isNotEmpty) others(),
          ],
        ),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lines = _lines;
    final adding = _picks.where((p) => p is _Use || p is _New).length;
    return Scaffold(
      appBar: AppBar(title: const Text('لصق قائمة مشتريات')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: TextField(
              controller: _text,
              minLines: 3,
              maxLines: 8,
              decoration: const InputDecoration(
                labelText: 'القائمة',
                hintText: 'كل صنف في سطر، ويمكن كتابة الكمية: 2 حليب',
                alignLabelWithHint: true,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(
              children: [
                OutlinedButton.icon(
                  onPressed: _paste,
                  icon: const Icon(Icons.content_paste, size: 18),
                  label: const Text('لصق'),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => _text.text.trim().isEmpty ? null : _match(),
                    icon: const Icon(Icons.manage_search, size: 18),
                    label: const Text('طابق مع أصنافي'),
                  ),
                ),
              ],
            ),
          ),
          if (lines != null) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(
                lines.isEmpty
                    ? 'لم أجد أصنافاً في النص.'
                    : '${lines.length} سطر · ${_picks.whereType<_Use>().length} مطابق'
                          '${_asking > 0 ? ' · $_asking تحتاج تأكيدك' : ''}',
                style: theme.textTheme.titleSmall,
              ),
            ),
            for (var i = 0; i < lines.length; i++) _line(lines[i], i, theme),
          ],
        ],
      ),
      bottomNavigationBar: lines == null || lines.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  onPressed: _saving || _asking > 0 || adding == 0 ? null : _save,
                  icon: const Icon(Icons.playlist_add_check),
                  label: Text(
                    _asking > 0 ? 'أكّد المقترحات أو ألغِها أولاً ($_asking)' : 'أضف إلى قائمة التسوق ($adding)',
                  ),
                ),
              ),
            ),
    );
  }
}
