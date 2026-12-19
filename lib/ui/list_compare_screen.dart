import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../state/list_compare.dart';
import '../util/format.dart';
import 'feedback.dart';
import 'widgets.dart';

/// The two family lists side by side: what one has and the other lacks, to
/// add or to ignore for good.
class ListCompareScreen extends StatefulWidget {
  const ListCompareScreen({super.key});

  @override
  State<ListCompareScreen> createState() => _ListCompareScreenState();
}

class _ListCompareScreenState extends State<ListCompareScreen> {
  String? _a, _b;
  bool _showIgnored = false;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final fam = s.familySpaces;
    if (fam.length < 2) {
      return Scaffold(
        appBar: AppBar(title: const Text('مقارنة القوائم')),
        body: const Center(
          child: EmptyHint(icon: Icons.compare_arrows, text: 'المقارنة تحتاج مساحتين عائليتين على الأقل.'),
        ),
      );
    }
    final a = fam.any((x) => x.id == _a) ? _a! : fam[0].id;
    final b = fam.any((x) => x.id == _b) && _b != a ? _b! : fam.firstWhere((x) => x.id != a).id;
    String name(String id) => fam.firstWhere((x) => x.id == id).name;
    final ignored = s.ignoredDiffs;
    List<ListDiff> diffs(String from, String to) => _showIgnored
        ? s.listDiffs(from, to, withIgnored: true).where((d) => ignored.contains(d.key)).toList()
        : s.listDiffs(from, to);
    final ab = diffs(a, b), ba = diffs(b, a);

    Widget picker(String value, ValueChanged<String> onChanged) => Expanded(
      child: DropdownButtonFormField<String>(
        initialValue: value,
        isExpanded: true,
        items: [
          for (final f in fam)
            DropdownMenuItem(
              value: f.id,
              child: Text(f.name, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) => setState(() => onChanged(v!)),
      ),
    );

    List<Widget> group(String from, String to, List<ListDiff> list) => [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 8, 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'في «${name(from)}» وليس في «${name(to)}» (${list.length})',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            if (list.length > 1 && !_showIgnored)
              TextButton(
                onPressed: () async {
                  for (final d in list) {
                    await s.mergeDiff(d);
                  }
                  showMessage('أُضيف ${list.length} إلى «${name(to)}»');
                },
                child: const Text('إضافة الكل'),
              ),
          ],
        ),
      ),
      if (list.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            _showIgnored ? 'لا شيء متجاهل هنا.' : 'لا فروقات.',
            style: TextStyle(color: Theme.of(context).colorScheme.outline),
          ),
        ),
      for (final d in list)
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
          child: ListTile(
            title: Text(d.brand == null ? d.item.name : '${d.item.name} · ماركة ${d.brand!.brand}'),
            subtitle: Text(
              [
                if (d.brand == null) [d.item.section, d.item.subsection].where((x) => x.isNotEmpty).join(' ← '),
                if (d.brand == null && d.brands.isNotEmpty) '${d.brands.length} ماركة',
                if (d.brand != null) 'المنتج موجود في القائمتين، والماركة في واحدة فقط',
                if (d.brands.firstOrNull?.price case final p?) formatMoney(p),
              ].where((x) => x.isNotEmpty).join(' · '),
            ),
            trailing: _showIgnored
                ? TextButton(onPressed: () => s.unignoreDiff(d), child: const Text('إظهار'))
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: tr('تجاهل دائماً'),
                        icon: const Icon(Icons.visibility_off_outlined),
                        onPressed: () async {
                          await s.ignoreDiff(d);
                          showUndo('لن يظهر هذا الفرق مرة أخرى', () => s.unignoreDiff(d));
                        },
                      ),
                      IconButton.filledTonal(
                        tooltip: tr('أضف إلى «${name(to)}»'),
                        icon: const Icon(Icons.add),
                        onPressed: () async {
                          await s.mergeDiff(d);
                          hapticOk();
                        },
                      ),
                    ],
                  ),
          ),
        ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('مقارنة القوائم'),
        actions: [
          TextButton(
            onPressed: () => setState(() => _showIgnored = !_showIgnored),
            child: Text(_showIgnored ? 'الفروقات' : 'المتجاهلة (${ignored.length})'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(
              children: [
                picker(a, (v) => _a = v),
                const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Icon(Icons.compare_arrows)),
                picker(b, (v) => _b = v),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(
              'المنتجات تُقارن بالاسم. «+» ينسخ المنتج بماركاته إلى القائمة الأخرى دون وضعه في قائمة الشراء، '
              'و«تجاهل» يخفي الفرق نهائياً، وما يُضاف لاحقاً من منتجات جديدة يظهر هنا.',
            ),
          ),
          ...group(a, b, ab),
          ...group(b, a, ba),
        ],
      ),
    );
  }
}
