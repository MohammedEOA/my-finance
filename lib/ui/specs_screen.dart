import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../data/models.dart' show dayString;
import '../data/purchases.dart';
import '../data/specs.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'feedback.dart';
import 'purchases_common.dart';
import 'unsaved_guard.dart';
import 'widgets.dart';

/// The owner's own guides, bundled with the full edition only.
const specsSeedAsset = 'assets/specs_seed.json';

Future<Map<String, dynamic>?> loadSpecsSeed() async {
  try {
    return Map<String, dynamic>.from(jsonDecode(await rootBundle.loadString(specsSeedAsset)) as Map);
  } catch (_) {
    return null;
  }
}

/// «دليل المواصفات»: every product with a guide, by category.
class SpecsGuideScreen extends StatelessWidget {
  const SpecsGuideScreen({super.key});

  Future<void> _import(BuildContext context) async {
    final s = context.read<AppState>();
    final seed = await loadSpecsSeed();
    if (seed == null) return;
    final n = await s.importSpecs(seed);
    showMessage(n == 0 ? 'كل المنتجات موجودة من قبل' : 'أُضيف $n منتج إلى الدليل');
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final groups = <String, List<SpecProduct>>{};
    for (final p in s.specs) {
      groups.putIfAbsent(p.category.isEmpty ? 'أخرى' : p.category, () => []).add(p);
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('دليل المواصفات'),
        actions: [
          IconButton(
            icon: const Icon(Icons.menu_book_outlined),
            tooltip: 'طريقة التقييم والمصطلحات',
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SpecsRefScreen())),
          ),
          FutureBuilder(
            future: loadSpecsSeed(),
            builder: (context, snap) => snap.data == null
                ? const SizedBox.shrink()
                : PopupMenuButton<int>(
                    onSelected: (_) => _import(context),
                    itemBuilder: (_) => const [PopupMenuItem(value: 0, child: Text('استيراد مواصفاتي من الملف'))],
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => editSpecProduct(context, null),
        icon: const Icon(Icons.add),
        label: const Text('منتج جديد'),
      ),
      body: s.specs.isEmpty
          ? ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const EmptyHint(
                  icon: Icons.fact_check_outlined,
                  text: 'سجّل لكل ما تنوي شراءه مواصفاته المطلوبة،\nثم قيّم المنتجات المرشحة عليها لتعرف الأنسب.',
                ),
                FutureBuilder(
                  future: loadSpecsSeed(),
                  builder: (context, snap) => snap.data == null
                      ? const SizedBox.shrink()
                      : FilledButton.tonalIcon(
                          onPressed: () => _import(context),
                          icon: const Icon(Icons.download_outlined),
                          label: Text('استيراد مواصفاتي (${(snap.data!['products'] as List).length} منتج)'),
                        ),
                ),
              ],
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
              children: [
                for (final e in groups.entries)
                  Card(
                    child: ExpansionTile(
                      initiallyExpanded: true,
                      shape: const Border(),
                      title: Text(e.key, style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text('${e.value.length} منتج'),
                      children: [for (final p in e.value) _ProductTile(p)],
                    ),
                  ),
              ],
            ),
    );
  }
}

class _ProductTile extends StatelessWidget {
  final SpecProduct p;
  const _ProductTile(this.p);

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final best = p.ranked.firstOrNull;
    final avg = best == null ? null : p.average(best);
    final wish = s.wishOfSpec(p);
    final sub = [
      '${p.criteria.length} بند · ${p.candidates.length} مرشح',
      if (best != null && avg != null) 'الأقرب: ${best.name}',
      if (wish != null) wish.bought ? 'اشتُري' : 'في الرغبات',
    ].join(' · ');
    return ListTile(
      dense: true,
      title: Text(p.name),
      subtitle: Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: avg == null ? null : ScoreBadge(avg),
      onTap: () => openSpec(context, p.id),
    );
  }
}

void openSpec(BuildContext context, String id) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => SpecProductScreen(id)));

/// From a wishlist item: its guide, or the choice to link or start one.
Future<void> openSpecOfWish(BuildContext context, WishItem w) async {
  final s = context.read<AppState>();
  final p = s.specForWish(w);
  if (p != null) {
    if (p.wishId != w.id) await s.saveSpec(p.copyWith(wishId: w.id));
    if (context.mounted) openSpec(context, p.id);
    return;
  }
  final free = s.specs.where((x) => s.wishOfSpec(x) == null).toList();
  final pick = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.7),
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: Text('مواصفات «${w.name}»', style: Theme.of(ctx).textTheme.titleMedium)),
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('ابدأ مواصفات جديدة له'),
              onTap: () => Navigator.pop(ctx, ''),
            ),
            if (free.isNotEmpty) const ListTile(dense: true, title: Text('أو اربطه بمنتج من الدليل:')),
            for (final x in free)
              ListTile(
                dense: true,
                leading: const Icon(Icons.link),
                title: Text(x.name),
                subtitle: Text(x.category),
                onTap: () => Navigator.pop(ctx, x.id),
              ),
          ],
        ),
      ),
    ),
  );
  if (pick == null) return;
  final id = pick.isEmpty ? newId() : pick;
  final p0 = pick.isEmpty ? SpecProduct(id: id, category: w.category, name: w.name) : s.spec(pick)!;
  await s.saveSpec(p0.copyWith(wishId: w.id));
  if (context.mounted) openSpec(context, id);
}

/// A score from 1 to 10 in its colour.
class ScoreBadge extends StatelessWidget {
  final double score;
  const ScoreBadge(this.score, {super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (bg, fg) = score >= 8
        ? (Colors.green.withValues(alpha: 0.15), Colors.green.shade800)
        : score >= 6
        ? (Colors.orange.withValues(alpha: 0.18), Colors.orange.shade900)
        : (scheme.errorContainer, scheme.onErrorContainer);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text(
        score.toStringAsFixed(score == score.roundToDouble() ? 0 : 1),
        style: TextStyle(color: fg, fontWeight: FontWeight.bold),
      ),
    );
  }
}

Widget _chip(BuildContext context, String text, {Color? color}) {
  final scheme = Theme.of(context).colorScheme;
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
    decoration: BoxDecoration(
      color: (color ?? scheme.secondary).withValues(alpha: 0.13),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(text, style: TextStyle(fontSize: 12, color: color ?? scheme.secondary)),
  );
}

Color _readingColor(BuildContext context, SpecReading r) => switch (r) {
  SpecReading.comparable => Colors.green.shade700,
  SpecReading.incomplete => Colors.orange.shade800,
  SpecReading.gap => Theme.of(context).colorScheme.error,
};

/// One product's guide: candidates ranked, criteria, questions before paying.
class SpecProductScreen extends StatelessWidget {
  final String id;
  const SpecProductScreen(this.id, {super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final p = s.spec(id);
    if (p == null) return Scaffold(appBar: AppBar());
    final wish = s.wishOfSpec(p);
    final theme = Theme.of(context);
    return DefaultTabController(
      length: 3,
      child: Builder(
        builder: (context) {
          final tabs = DefaultTabController.of(context);
          return Scaffold(
            appBar: AppBar(
              title: Text(p.name),
              actions: [
                IconButton(
                  icon: const Icon(Icons.edit_outlined),
                  tooltip: 'تعديل',
                  onPressed: () => editSpecProduct(context, p),
                ),
              ],
              bottom: TabBar(
                tabs: [
                  Tab(text: 'المرشحون (${p.candidates.length})'),
                  Tab(text: 'البنود (${p.criteria.length})'),
                  Tab(text: 'قبل الشراء (${p.questions.length})'),
                ],
              ),
            ),
            floatingActionButton: AnimatedBuilder(
              animation: tabs,
              builder: (context, _) => FloatingActionButton.extended(
                onPressed: () => switch (tabs.index) {
                  0 => editCandidate(context, p, null),
                  1 => editCriterion(context, p, null),
                  _ => editQuestion(context, p, null),
                },
                icon: const Icon(Icons.add),
                label: Text(switch (tabs.index) {
                  0 => 'مرشح',
                  1 => 'بند',
                  _ => 'سؤال',
                }),
              ),
            ),
            body: TabBarView(
              children: [
                ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (p.category.isNotEmpty) Text(p.category, style: theme.textTheme.bodySmall),
                            Text(
                              '${p.criteria.length} بند، منها ${p.essentials} شرط أساسي'
                              '${p.unscoredCriteria > 0 ? ' · ${p.unscoredCriteria} بلا تقييم' : ''}',
                            ),
                            if (p.cheapest != null) Text('أقل سعر مسجل: ${formatMoney(p.cheapest!)}'),
                            const SizedBox(height: 6),
                            if (wish != null)
                              Row(
                                children: [
                                  const Icon(Icons.checklist, size: 18),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      wish.bought
                                          ? 'في الرغبات: اشتُري'
                                          : 'في الرغبات${wish.price == null ? '' : ' بسعر ${formatMoney(wish.price!)}'}',
                                    ),
                                  ),
                                ],
                              )
                            else
                              OutlinedButton.icon(
                                onPressed: () async {
                                  await s.addSpecToWishlist(p);
                                  showMessage('أُضيف «${p.name}» إلى الرغبات');
                                },
                                icon: const Icon(Icons.playlist_add),
                                label: const Text('أضفه إلى الرغبات'),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (p.candidates.isEmpty)
                      const EmptyHint(
                        icon: Icons.inventory_2_outlined,
                        text: 'لا مرشحين بعد.\nأضف منتجاً تفكر فيه وقيّمه على البنود.',
                      ),
                    for (final k in p.ranked) _CandidateCard(p, k),
                  ],
                ),
                ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
                  children: [
                    if (p.criteria.isEmpty)
                      const EmptyHint(icon: Icons.rule, text: 'لا بنود بعد.\nأضف ما يجب أن يتوفر فيه.'),
                    for (final c in p.criteria) _CriterionTile(p, c),
                  ],
                ),
                ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
                  children: [
                    if (p.questions.isEmpty)
                      const EmptyHint(
                        icon: Icons.help_outline,
                        text: 'لا أسئلة بعد.\nاكتب ما تسأل عنه البائع قبل الدفع.',
                      ),
                    for (final (i, q) in p.questions.indexed)
                      Card(
                        child: ListTile(
                          leading: CircleAvatar(
                            radius: 13,
                            child: Text('${i + 1}', style: const TextStyle(fontSize: 12)),
                          ),
                          title: Text(q.q),
                          subtitle: q.why.isEmpty ? null : Text(q.why),
                          onTap: () => editQuestion(context, p, i),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _CandidateCard extends StatelessWidget {
  final SpecProduct p;
  final SpecCandidate k;
  const _CandidateCard(this.p, this.k);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final avg = p.average(k);
    final r = p.reading(k);
    final gaps = p.gaps(k);
    final cov = p.coverage(k);
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CandidateScreen(p.id, k.id))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(k.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                  if (avg != null) ScoreBadge(avg),
                ],
              ),
              if (k.summary.isNotEmpty)
                Text(k.summary, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _chip(context, r.label, color: _readingColor(context, r)),
                  if (gaps.isNotEmpty) _chip(context, '${gaps.length} فجوة', color: theme.colorScheme.error),
                  _chip(context, 'مُقيّم على ${(cov * 100).round()}٪'),
                  if (k.price != null) Text(formatMoney(k.price!), style: const TextStyle(fontWeight: FontWeight.w600)),
                  if (k.source.isNotEmpty) Text(k.source, style: theme.textTheme.bodySmall),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(value: cov, minHeight: 4),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CriterionTile extends StatelessWidget {
  final SpecProduct p;
  final SpecCriterion c;
  const _CriterionTile(this.p, this.c);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scored = [
      for (final k in p.candidates)
        if (k.scores[c.id] != null) (k, k.scores[c.id]!),
    ];
    return Card(
      child: ExpansionTile(
        shape: const Border(),
        title: Text(c.title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              _chip(
                context,
                c.essential ? 'شرط أساسي' : 'مواصفة مفضلة',
                color: c.essential ? theme.colorScheme.primary : null,
              ),
              _chip(context, 'الأهمية: ${c.weightLabel}'),
              if (scored.isNotEmpty) _chip(context, '${scored.length} تقييم'),
            ],
          ),
        ),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [
          ..._field(context, 'المواصفات المفضلة', c.preferred),
          ..._field(context, 'الحد الأدنى المقبول', c.min),
          ..._field(context, 'الفائدة المرجوة', c.benefit),
          ..._field(context, 'المواصفات المضادة ومساوئها', c.against),
          ..._field(context, 'المخاطر الرئيسية', c.risks),
          ..._field(context, 'طريقة التحقق', c.verify),
          ..._field(context, 'مواقع مفيدة', c.sites),
          if (scored.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('التقييمات', style: theme.textTheme.labelLarge),
            for (final (k, v) in scored)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Expanded(child: Text(k.name, style: theme.textTheme.bodySmall)),
                    _scoreText(context, v),
                  ],
                ),
              ),
          ],
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              onPressed: () => editCriterion(context, p, c),
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('تعديل البند'),
            ),
          ),
        ],
      ),
    );
  }
}

List<Widget> _field(BuildContext context, String label, String text) => text.isEmpty
    ? const []
    : [
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(label, style: Theme.of(context).textTheme.labelMedium),
        ),
        SelectableText(text),
      ];

Widget _scoreText(BuildContext context, String v) {
  final n = int.tryParse(v);
  if (n == null) return Text(v == 'N/A' ? 'لا ينطبق' : 'لم يُتحقق', style: Theme.of(context).textTheme.bodySmall);
  return ScoreBadge(n.toDouble());
}

/// A candidate: its details and its score on each criterion.
class CandidateScreen extends StatelessWidget {
  final String productId;
  final String candidateId;
  const CandidateScreen(this.productId, this.candidateId, {super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final p = s.spec(productId);
    final k = p?.candidates.where((x) => x.id == candidateId).firstOrNull;
    if (p == null || k == null) return Scaffold(appBar: AppBar());
    final theme = Theme.of(context);
    final avg = p.average(k);
    final r = p.reading(k);
    final wish = s.wishOfSpec(p);
    return Scaffold(
      appBar: AppBar(
        title: Text(k.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'تعديل',
            onPressed: () => editCandidate(context, p, k),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          avg == null ? 'لم يُقيّم بعد' : 'المتوسط المرجح',
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      if (avg != null) ScoreBadge(avg),
                    ],
                  ),
                  const SizedBox(height: 6),
                  _chip(context, r.label, color: _readingColor(context, r)),
                  if (k.summary.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(k.summary)),
                  const SizedBox(height: 8),
                  if (k.price != null || k.priceText.isNotEmpty)
                    Text('السعر: ${k.priceText.isNotEmpty ? k.priceText : formatMoney(k.price!)}'),
                  if (k.source.isNotEmpty) Text('المصدر: ${k.source}'),
                  if (k.trustLabel.isNotEmpty) Text('الثقة بالمصدر: ${k.trustLabel}'),
                  if (k.updated.isNotEmpty) Text('آخر تحديث: ${k.updated}', style: theme.textTheme.bodySmall),
                  if (wish != null && !wish.bought && k.price != null && wish.price != k.price)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.price_check),
                        label: Text('اعتمد سعره ${formatMoney(k.price!)} في الرغبات'),
                        onPressed: () async {
                          await s.saveWish(
                            WishItem(
                              id: wish.id,
                              category: wish.category,
                              name: wish.name,
                              detail: wish.detail.isEmpty ? k.name : wish.detail,
                              price: k.price,
                              requestedBy: wish.requestedBy,
                            ),
                          );
                          showMessage('صار سعر «${wish.name}» ${formatMoney(k.price!)}');
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
            child: Text('التقييم على كل بند (اضغط لتغييره)', style: theme.textTheme.titleSmall),
          ),
          for (final c in p.criteria)
            Card(
              child: ListTile(
                title: Text(c.title),
                subtitle: Text(
                  [
                    if (c.essential) 'شرط أساسي',
                    'الأهمية: ${c.weightLabel}',
                    if (k.notes[c.id]?.isNotEmpty == true) k.notes[c.id]!,
                  ].join(' · '),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: k.scores[c.id] == null ? const Text('—') : _scoreText(context, k.scores[c.id]!),
                onTap: () => editScore(context, p, k, c),
              ),
            ),
        ],
      ),
    );
  }
}

/// The score of [k] on [c] (1–10, not checked, does not apply) and its note.
Future<void> editScore(BuildContext context, SpecProduct p, SpecCandidate k, SpecCriterion c) async {
  final s = context.read<AppState>();
  final note = TextEditingController(text: k.notes[c.id]);
  String? score = k.scores[c.id];
  final ok = await showFormSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
        child: SingleChildScrollView(
          child: Column(
            spacing: 10,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(c.title, style: Theme.of(ctx).textTheme.titleLarge),
              Text(k.name, style: Theme.of(ctx).textTheme.bodySmall),
              if (c.preferred.isNotEmpty)
                Padding(padding: const EdgeInsets.only(top: 8), child: Text('المطلوب: ${c.preferred}')),
              if (c.min.isNotEmpty) Text('الحد الأدنى: ${c.min}', style: Theme.of(ctx).textTheme.bodySmall),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final v in [for (var i = 1; i <= 10; i++) '$i', 'NR', 'N/A'])
                    ChoiceChip(
                      label: Text(switch (v) {
                        'NR' => 'لم يُتحقق',
                        'N/A' => 'لا ينطبق',
                        _ => v,
                      }),
                      selected: score == v,
                      onSelected: (on) => set(() => score = on ? v : null),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '8–10 يحقق المطلوب · 6–7 تنازل واضح · أقل من 6 على شرط أساسي = فجوة',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              TextField(
                controller: note,
                minLines: 1,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'ملاحظة التحقق (اختياري)'),
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
            ],
          ),
        ),
      ),
    ),
  );
  if (ok != true) return;
  final scores = {...k.scores}..remove(c.id);
  if (score != null) scores[c.id] = score!;
  final notes = {...k.notes}..remove(c.id);
  if (note.text.trim().isNotEmpty) notes[c.id] = note.text.trim();
  final nk = k.copyWith(scores: scores, notes: notes, updated: dayString(DateTime.now()));
  await s.saveSpec(p.copyWith(candidates: [for (final x in p.candidates) x.id == k.id ? nk : x]));
}

/// Name and category of a product (new when [p] is null), or its deletion.
Future<void> editSpecProduct(BuildContext context, SpecProduct? p) async {
  final s = context.read<AppState>();
  final name = TextEditingController(text: p?.name);
  final cat = TextEditingController(text: p?.category);
  final result = await showFormSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 10,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(p == null ? 'منتج جديد' : 'تعديل', style: Theme.of(ctx).textTheme.titleLarge)),
              if (p != null)
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: 'حذف',
                  onPressed: () => Navigator.pop(ctx, 'delete'),
                ),
            ],
          ),
          TextField(
            controller: name,
            decoration: const InputDecoration(labelText: 'المنتج (مثل: لابتوب، مكيف)'),
          ),
          SuggestField(controller: cat, label: 'الفئة', options: s.specs.map((x) => x.category)),
          const SizedBox(height: 16),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: const Text('حفظ')),
        ],
      ),
    ),
  );
  if (result == 'delete' && p != null) {
    if (context.mounted && Navigator.of(context).canPop()) Navigator.of(context).pop();
    final undo = await s.deleteSpec(p.id);
    showUndo('حُذفت مواصفات «${p.name}»', undo);
    return;
  }
  if (result != 'save' || name.text.trim().isEmpty) return;
  if (p == null) {
    final id = newId();
    await s.saveSpec(SpecProduct(id: id, name: name.text.trim(), category: cat.text.trim()));
    if (context.mounted) openSpec(context, id);
  } else {
    await s.saveSpec(p.copyWith(name: name.text.trim(), category: cat.text.trim()));
  }
}

/// A criterion: what is wanted and how to check it.
Future<void> editCriterion(BuildContext context, SpecProduct p, SpecCriterion? c) async {
  final s = context.read<AppState>();
  final ctl = {
    'title': TextEditingController(text: c?.title),
    'preferred': TextEditingController(text: c?.preferred),
    'min': TextEditingController(text: c?.min),
    'benefit': TextEditingController(text: c?.benefit),
    'against': TextEditingController(text: c?.against),
    'risks': TextEditingController(text: c?.risks),
    'verify': TextEditingController(text: c?.verify),
    'sites': TextEditingController(text: c?.sites),
  };
  const labels = {
    'title': 'البند (مثل: المعالج، الضمان)',
    'preferred': 'المواصفات المفضلة',
    'min': 'الحد الأدنى المقبول',
    'benefit': 'الفائدة المرجوة',
    'against': 'المواصفات المضادة ومساوئها',
    'risks': 'المخاطر الرئيسية',
    'verify': 'طريقة التحقق',
    'sites': 'مواقع مفيدة',
  };
  var weight = c?.weight ?? 2;
  var essential = c?.essential ?? false;
  final result = await showFormSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
        child: SingleChildScrollView(
          child: Column(
            spacing: 10,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(c == null ? 'بند جديد' : 'تعديل البند', style: Theme.of(ctx).textTheme.titleLarge),
                  ),
                  if (c != null)
                    IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: 'حذف',
                      onPressed: () => Navigator.pop(ctx, 'delete'),
                    ),
                ],
              ),
              TextField(
                controller: ctl['title'],
                decoration: InputDecoration(labelText: labels['title']),
              ),
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: true, label: Text('شرط أساسي')),
                  ButtonSegment(value: false, label: Text('مواصفة مفضلة')),
                ],
                selected: {essential},
                onSelectionChanged: (v) => set(() => essential = v.first),
              ),
              const SizedBox(height: 8),
              SegmentedButton<int>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 3, label: Text('أهمية مرتفعة')),
                  ButtonSegment(value: 2, label: Text('متوسطة')),
                  ButtonSegment(value: 1, label: Text('منخفضة')),
                ],
                selected: {weight},
                onSelectionChanged: (v) => set(() => weight = v.first),
              ),
              for (final k in labels.keys.skip(1))
                TextField(
                  controller: ctl[k],
                  minLines: 1,
                  maxLines: 5,
                  decoration: InputDecoration(labelText: labels[k]),
                ),
              const SizedBox(height: 16),
              FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: const Text('حفظ')),
            ],
          ),
        ),
      ),
    ),
  );
  if (result == 'delete' && c != null) {
    final old = p;
    await s.saveSpec(
      p.copyWith(
        criteria: [
          for (final x in p.criteria)
            if (x.id != c.id) x,
        ],
        candidates: [
          for (final k in p.candidates)
            k.copyWith(scores: {...k.scores}..remove(c.id), notes: {...k.notes}..remove(c.id)),
        ],
      ),
    );
    showUndo('حُذف البند «${c.title}»', () => s.saveSpec(old));
    return;
  }
  if (result != 'save' || ctl['title']!.text.trim().isEmpty) return;
  String v(String k) => ctl[k]!.text.trim();
  final nc = SpecCriterion(
    id: c?.id ?? newId(),
    title: v('title'),
    preferred: v('preferred'),
    weight: weight,
    essential: essential,
    min: v('min'),
    benefit: v('benefit'),
    against: v('against'),
    risks: v('risks'),
    verify: v('verify'),
    sites: v('sites'),
  );
  await s.saveSpec(
    p.copyWith(criteria: c == null ? [...p.criteria, nc] : [for (final x in p.criteria) x.id == c.id ? nc : x]),
  );
}

/// A candidate's details (its scores are set one by one on its page).
Future<void> editCandidate(BuildContext context, SpecProduct p, SpecCandidate? k) async {
  final s = context.read<AppState>();
  final name = TextEditingController(text: k?.name);
  final summary = TextEditingController(text: k?.summary);
  final price = TextEditingController(text: k?.price == null ? '' : formatMoney(k!.price!, withCurrency: false));
  final source = TextEditingController(text: k?.source);
  var trust = k?.trust ?? '';
  final result = await showFormSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
        child: SingleChildScrollView(
          child: Column(
            spacing: 10,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(k == null ? 'مرشح جديد' : 'تعديل المرشح', style: Theme.of(ctx).textTheme.titleLarge),
                  ),
                  if (k != null)
                    IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: 'حذف',
                      onPressed: () => Navigator.pop(ctx, 'delete'),
                    ),
                ],
              ),
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'اسم المنتج والموديل'),
              ),
              TextField(
                controller: summary,
                minLines: 1,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'مواصفات وميزات مختصرة'),
              ),
              TextField(
                controller: price,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'السعر (اختياري)', suffixText: 'ر.س'),
              ),
              SuggestField(
                controller: source,
                label: 'المصدر (المتجر أو الجهة)',
                options: s.specs.expand((x) => x.candidates.map((c) => c.source)),
              ),
              const SizedBox(height: 8),
              Text('الثقة بالمصدر', style: Theme.of(ctx).textTheme.labelLarge),
              Wrap(
                spacing: 6,
                children: [
                  for (final (v, l) in const [('A', 'A رسمي'), ('B', 'B موثوق'), ('C', 'C يحتاج تحقق')])
                    ChoiceChip(
                      label: Text(l),
                      selected: trust == v,
                      onSelected: (on) => set(() => trust = on ? v : ''),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: const Text('حفظ')),
            ],
          ),
        ),
      ),
    ),
  );
  if (result == 'delete' && k != null) {
    if (context.mounted && Navigator.of(context).canPop()) Navigator.of(context).pop();
    final old = p;
    await s.saveSpec(
      p.copyWith(
        candidates: [
          for (final x in p.candidates)
            if (x.id != k.id) x,
        ],
      ),
    );
    showUndo('حُذف «${k.name}»', () => s.saveSpec(old));
    return;
  }
  if (result != 'save' || name.text.trim().isEmpty) return;
  final pr = parseMoney(price.text);
  final priceChanged = pr != k?.price;
  final base = k ?? SpecCandidate(id: newId(), name: '');
  final nk = base.copyWith(
    name: name.text.trim(),
    summary: summary.text.trim(),
    price: pr,
    clearPrice: pr == null,
    // A price written by hand replaces the old wording.
    priceText: priceChanged ? '' : null,
    source: source.text.trim(),
    trust: trust,
    updated: dayString(DateTime.now()),
  );
  await s.saveSpec(
    p.copyWith(candidates: k == null ? [...p.candidates, nk] : [for (final x in p.candidates) x.id == k.id ? nk : x]),
  );
}

/// A question to ask before paying ([i]: its place, null for a new one).
Future<void> editQuestion(BuildContext context, SpecProduct p, int? i) async {
  final s = context.read<AppState>();
  final old = i == null ? null : p.questions[i];
  final q = TextEditingController(text: old?.q);
  final why = TextEditingController(text: old?.why);
  final result = await showFormSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 10,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(i == null ? 'سؤال جديد' : 'تعديل السؤال', style: Theme.of(ctx).textTheme.titleLarge),
              ),
              if (i != null)
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: 'حذف',
                  onPressed: () => Navigator.pop(ctx, 'delete'),
                ),
            ],
          ),
          TextField(
            controller: q,
            minLines: 1,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'السؤال'),
          ),
          TextField(
            controller: why,
            minLines: 1,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'سبب السؤال (اختياري)'),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: const Text('حفظ')),
        ],
      ),
    ),
  );
  final list = [...p.questions];
  if (result == 'delete' && i != null) {
    list.removeAt(i);
  } else if (result == 'save' && q.text.trim().isNotEmpty) {
    final nq = SpecQuestion(q.text.trim(), why.text.trim());
    if (i == null) {
      list.add(nq);
    } else {
      list[i] = nq;
    }
  } else {
    return;
  }
  await s.saveSpec(p.copyWith(questions: list));
}

/// How scores are given, ownership costs to record, and the terms used.
class SpecsRefScreen extends StatelessWidget {
  const SpecsRefScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('طريقة التقييم والمصطلحات')),
      body: FutureBuilder(
        future: rootBundle.loadString('assets/specs_ref.json'),
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final ref = jsonDecode(snap.data!) as Map<String, dynamic>;
          List<Map<String, dynamic>> list(String k) => [
            for (final x in (ref[k] as List?) ?? const []) Map<String, dynamic>.from(x as Map),
          ];
          final theme = Theme.of(context);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              Card(
                child: ExpansionTile(
                  initiallyExpanded: true,
                  shape: const Border(),
                  title: const Text('منهج التقييم', style: TextStyle(fontWeight: FontWeight.bold)),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final m in list('method'))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '${m['k']}: ',
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                              TextSpan(text: '${m['v']}'),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Card(
                child: ExpansionTile(
                  shape: const Border(),
                  title: const Text('ما تسجله قبل الامتلاك', style: TextStyle(fontWeight: FontWeight.bold)),
                  children: [
                    for (final m in list('factors'))
                      ListTile(
                        title: Text('${m['item']}'),
                        subtitle: Text('${m['why']}\nسجّل: ${m['record']}\n${m['note']}'),
                        isThreeLine: true,
                      ),
                  ],
                ),
              ),
              Card(
                child: ExpansionTile(
                  shape: const Border(),
                  title: const Text('قاموس المصطلحات', style: TextStyle(fontWeight: FontWeight.bold)),
                  children: [
                    for (final m in list('glossary'))
                      ListTile(
                        title: Text('${m['term']}', textDirection: TextDirection.ltr, textAlign: TextAlign.right),
                        subtitle: Text(
                          '${m['meaning']}\n${m['why']}\nالتحقق: ${m['check']}',
                          style: theme.textTheme.bodySmall,
                        ),
                        isThreeLine: true,
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
