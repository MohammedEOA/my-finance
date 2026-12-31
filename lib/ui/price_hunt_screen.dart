import 'dart:math';

import 'dart:async';

import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/purchases.dart';
import '../i18n/widgets.dart';
import '../state/app_state.dart';
import '../state/price_hunt.dart';
import '../util/format.dart';
import 'price_runner.dart';

export 'price_runner.dart' show PriceHunter, PriceRunner, PriceRunnerHost;

/// «قارن الأسعار»: store search pages opened one after another inside the app,
/// their prices read off the page and shown together, cheapest first.

/// «اليوم», «أمس», «قبل 3 أيام».
String priceAgo(DateTime at, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final days = DateTime(n.year, n.month, n.day).difference(DateTime(at.year, at.month, at.day)).inDays;
  if (days <= 0) return 'اليوم';
  if (days == 1) return 'أمس';
  if (days == 2) return 'قبل يومين';
  if (days <= 10) return 'قبل $days أيام';
  return 'قبل $days يوماً';
}

/// What the shopping list wants of a product: its name and the brand to buy.
PriceWant wantOfShop(AppState s, ShopItem row) {
  final b = s.brandFor(row);
  final key = PriceMemory.shopKey(baseShopId(row.id), b?.id);
  final size = b?.size ?? '';
  knownBrands = {for (final x in s.allShopBrands) x.brand};
  return _filtered(
    PriceWant(
      key,
      row.name,
      brand: b?.brand ?? '',
      // The sizes picked on the price page, else the brand's own.
      size: PriceMemory.instance.sizeFor(key).isNotEmpty ? PriceMemory.instance.sizeFor(key) : size,
      ownSize: size,
      ownBrand: b?.brand ?? '',
      place: '${row.section} ${row.subsection}',
    ),
  );
}

PriceWant wantOfWish(WishItem w) => _filtered(PriceWant(PriceMemory.wishKey(w.id), w.name, kind: 'devices'));

/// With the kinds, brands and words picked on the price page.
PriceWant _filtered(PriceWant w) => w.copyWith(filter: PriceMemory.instance.filterFor(w.key));

class PriceHuntScreen extends StatefulWidget {
  final PriceWant want;

  /// Start searching at once.
  final bool auto;
  const PriceHuntScreen({super.key, required this.want, this.auto = true});

  @override
  State<PriceHuntScreen> createState() => _PriceHuntScreenState();
}

class _PriceHuntScreenState extends State<PriceHuntScreen> {
  late final _query = TextEditingController(text: widget.want.query);
  late PriceWant _base = widget.want;

  /// When this search began: prices kept before it show what went up or down.
  DateTime _began = DateTime.now();
  bool _onlyExact = true;
  bool _others = false;

  PriceMemory get _mem => PriceMemory.instance;
  PriceRunner get _run => PriceRunner.instance;
  String get _key => widget.want.key;

  List<PriceSource> get _sources =>
      _mem.sources.where((x) => x.on && !_mem.isBlocked(x.name) && x.forKind(_base.kind)).toList();

  @override
  void initState() {
    super.initState();
    _onlyExact = _rules(_base);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _mem.load(context.read<AppState>().db);
      if (!mounted) return;
      // Picks are known only once the memory is loaded.
      final before = _base.query;
      _base = _base.copyWith(filter: _mem.filterFor(_key));
      if (_query.text == before) _query.text = _base.query;
      setState(() => _onlyExact = _rules(_base));
      await _mem.prune(_base);
      if (!mounted) return;
      if (widget.auto && _run.offers[_key] == null) _search();
    });
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _search() {
    if (_query.text.trim().isEmpty || _run.busyFor(_key)) return;
    _began = DateTime.now();
    _run.hunt(_base.typed(_query.text), _sources);
  }

  /// Compares these sizes only (none = the brand's own, else all), and keeps their prices.
  Future<void> _pickSizes(List<PackSize> sizes) async {
    await _mem.setSizes(_key, sizes);
    if (!mounted) return;
    final text = sizes.isEmpty ? _base.ownSize : sizesText(sizes);
    setState(() => _base = _base.withSize(text));
    final want = _want.withSize(text);
    _run.wants[_key] = want;
    await _mem.keep(want, _run.offers[_key] ?? const []);
  }

  static bool _rules(PriceWant w) =>
      w.kind == 'grocery' || w.brand.isNotEmpty || w.size.isNotEmpty || w.types.isNotEmpty;

  /// Compares only these kinds and brands, without these words, from now on.
  Future<void> _narrow({List<String>? types, List<String>? brands, List<String>? not}) async {
    final now = _mem.filterFor(_key);
    final f = PriceFilter(types ?? now.types, brands ?? now.brands, not ?? now.not);
    final typed = _query.text.trim() != _base.query;
    setState(() {
      _base = _base.copyWith(filter: f);
      if (!typed) _query.text = _base.query;
      _onlyExact = _rules(_base);
    });
    final want = _want.copyWith(filter: f);
    _run.wants[_key] = want;
    await _mem.setFilter(_key, f);
    await _mem.prune(want);
    await _mem.keep(want, _run.offers[_key] ?? const []);
  }

  /// «ليس ما أريده»: which of its words rule a result out.
  Future<void> _exclude(PriceOffer o) async {
    final words = wordsToExclude(_want, o.title);
    // A page of many shops that did not name the seller: blocking it would hide them all.
    final named = !_mem.sources.any((x) => x.many && x.name == o.store);
    if (words.isEmpty && !named) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('لا توجد كلمة تميّز هذه النتيجة لاستبعادها.')));
      return;
    }
    final picked = <String>{};
    final ok = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('ما الذي لا تريده؟', style: Theme.of(c).textTheme.titleMedium),
                if (named) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.pop(c, 'store'),
                    icon: const Icon(Icons.storefront_outlined),
                    label: Text('لا أريد متجر ${o.store} في أي صنف'),
                  ),
                  const SizedBox(height: 12),
                ],
                if (words.isNotEmpty) const Text('أو اختر كلمة، وتختفي من هذا الصنف كل نتيجة فيها هذه الكلمة.'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final w in words)
                      FilterChip(
                        label: Text(w),
                        selected: picked.contains(w),
                        onSelected: (on) => set(() => on ? picked.add(w) : picked.remove(w)),
                      ),
                  ],
                ),
                if (words.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: picked.isEmpty ? null : () => Navigator.pop(c, 'words'),
                    child: const Text('استبعد'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (ok == 'words') await _narrow(not: {..._base.not, ...picked}.toList());
    if (ok == 'store') await _block(o.store);
  }

  /// Hides a store for every product, until taken back.
  Future<void> _block(String store) async {
    await _mem.setBlocked(store, true);
    await _mem.keep(_want, _run.offers[_key] ?? const []);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('لن يظهر $store بعد الآن. تجده في صفحة «المتاجر».'),
        action: SnackBarAction(label: tr('تراجع'), onPressed: () => _mem.setBlocked(store, false)),
      ),
    );
  }

  /// Corrects by hand what the app took for a brand or a kind.
  Future<void> _correct(List<String> brands, List<String> kinds, List<String> others) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _WordRoles(brands: brands, kinds: kinds, others: others),
    );
    if (!mounted) return;
    final f = _mem.filterFor(_key);
    await _narrow(types: f.types, brands: f.brands);
  }

  /// What the results shown were looked for as.
  PriceWant get _want => _run.wants[_key] ?? _base;

  Future<void> _pick(PriceOffer o) async {
    await _mem.add(_key, PriceRecord(o.store, o.title, o.price, o.url, DateTime.now(), sure: true));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('حُفظ: ${formatMoney(o.price)} في ${o.store}')));
  }

  Future<void> _openStore(PriceSource src) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PriceStorePage(want: _want, source: src),
      ),
    );
    _run.again(_want, src);
  }

  /// Opens the product's own page; when the result has no link to it (Google
  /// and Pricena show none), it is looked for at the store first.
  Future<void> _open(String link, String store, String title, int price, {PriceOffer? offer}) async {
    var url = productPage(link, store, title, linked: _mem.linked);
    if (!leadsToProduct(link)) {
      final finder = _run.finder;
      var waiting = true;
      unawaited(
        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            content: Row(
              children: [
                const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3)),
                const SizedBox(width: 16),
                Expanded(child: Text('أبحث عن صفحة المنتج في $store…')),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('افتح نتائج البحث بدلاً منها')),
            ],
          ),
        ).then((_) {
          waiting = false;
          finder.stopped = true;
        }),
      );
      // The finder's page is laid out with the others.
      if (PriceHunter.fakePage == null) finder.controller;
      _run.refresh();
      final closed = Completer<String?>();
      final poll = Timer.periodic(const Duration(milliseconds: 200), (_) {
        if (!waiting && !closed.isCompleted) closed.complete(null);
      });
      final page = await Future.any([
        finder.findPage(store, title, price).catchError((Object _) => null),
        closed.future,
      ]).timeout(const Duration(seconds: 25), onTimeout: () => null);
      poll.cancel();
      finder.stopped = true;
      if (!mounted) return;
      if (waiting) Navigator.of(context, rootNavigator: true).pop();
      if (page != null) {
        url = page;
        if (offer != null) _run.setPage(_key, offer, page);
        await _mem.setPage(_key, store, title, page);
      }
    }
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(
        title: Text('أرخص سعر: ${_base.name}'),
        actions: [
          IconButton(
            tooltip: tr('المتاجر'),
            icon: const Icon(Icons.storefront_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PriceSourcesScreen())),
          ),
        ],
      ),
      body: ListenableBuilder(listenable: Listenable.merge([_mem, _run]), builder: (context, _) => _results(context)),
    );
  }

  Widget _results(BuildContext context) {
    final theme = Theme.of(context);
    final want = _want;
    final offers = [
      for (final o in _run.offers[_key] ?? const <PriceOffer>[])
        if (!want.excludes(o.title) && !_mem.isBlocked(o.store)) o,
    ];
    final status = _run.status[_key] ?? const <String, HuntState>{};
    final running = _run.busyFor(_key);
    final grouped = <PriceMatch, List<PriceOffer>>{};
    for (final o in offers) {
      grouped.putIfAbsent(matchOf(want, o.title) ?? PriceMatch.other, () => []).add(o);
    }
    for (final l in grouped.values) {
      l.sort((a, b) => a.price.compareTo(b.price));
    }
    final exact = grouped[PriceMatch.exact] ?? <PriceOffer>[];
    final near = [...?grouped[PriceMatch.brand], ...?grouped[PriceMatch.other], ...?grouped[PriceMatch.kind]]
      ..sort((a, b) => a.price.compareTo(b.price));
    final saved = _mem.latestByStore(_key);
    final hasRules = _rules(want);
    // Kinds first, then the brands of those kinds, then their sizes.
    final titles = [for (final o in offers) o.title];
    final kinds = {...want.types, ...kindsOf(want, titles)}.toList();
    final usual = want.sense.form?.id;
    final anyBrand = want.copyWith(brand: '', size: '');
    final brands = {
      if (want.ownBrand.isNotEmpty) want.ownBrand,
      ...want.brands,
      ...brandsIn(
        titles.where((t) => matchOf(anyBrand, t) == PriceMatch.exact),
        also: [want.ownBrand],
        want: want,
      ).take(10),
    }.toList();
    final kindNames = [for (final k in kinds) kindLabel(k)];
    final picked = want.sizes;
    final hasSize = picked.isNotEmpty;
    final found = sizesIn([
      for (final o in offers)
        if (matchOf(want.withSize(''), o.title) == PriceMatch.exact) o.title,
    ]);
    // The common sizes, small to large; those picked are always there.
    final sizes = [...picked, ...found.where((z) => !picked.any(z.same)).take(max(0, 12 - picked.length))]
      ..sort((a, b) => a.unit != b.unit ? a.unit.compareTo(b.unit) : a.total.compareTo(b.total));
    final value = _mem.valueMode(_key);
    int byRank(PriceOffer a, PriceOffer b) =>
        _mem.rank(_key, a.price, a.title).compareTo(_mem.rank(_key, b.price, b.title));
    exact.sort(byRank);
    if (!hasSize) {
      // What the best is chosen from comes first; giant packs and odd prices last.
      final fit = sensibleOffers(exact).toSet();
      final rest = exact.where((o) => !fit.contains(o)).toList();
      exact.retainWhere(fit.contains);
      exact.addAll(rest);
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _query,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: const InputDecoration(
                  labelText: 'كلمات البحث',
                  isDense: true,
                  prefixIcon: Icon(Icons.search),
                ),
              ),
            ),
            const SizedBox(width: 8),
            running
                ? OutlinedButton.icon(onPressed: _run.stop, icon: const Icon(Icons.stop), label: const Text('إيقاف'))
                : FilledButton(onPressed: _search, child: const Text('ابحث')),
          ],
        ),
        if (want.brand.isNotEmpty || want.size.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'المطلوب: ${[want.brands.join(' أو '), want.size.replaceAll('|', ' أو ')].where((x) => x.isNotEmpty).join(' · ')}',
              style: theme.textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 8),
        if (status.isNotEmpty) ...[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final src in _mem.sources)
                if (status[src.id] case final st?)
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    avatar: switch (st) {
                      HuntState.run => const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      HuntState.done => const Icon(Icons.check, size: 16),
                      HuntState.fail => const Icon(Icons.remove, size: 16),
                      HuntState.wait => const Icon(Icons.schedule, size: 16),
                    },
                    label: Text(st == HuntState.done ? _countOf(src) : src.name, style: theme.textTheme.labelSmall),
                    onPressed: running ? null : () => _openStore(src),
                  ),
            ],
          ),
          if (!running)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'متجر بلا نتائج؟ اضغط عليه لترى صفحته: قد يطلب اختيار المدينة مرة واحدة.',
                style: theme.textTheme.bodySmall,
              ),
            ),
        ],
        if (saved.isNotEmpty) _SavedCard(want: want, saved: saved, onOpen: _open, onBlock: _block),
        if (offers.isNotEmpty || (!running && status.isNotEmpty)) ...[
          const SizedBox(height: 12),
          if (want.kind == 'grocery' && !running && titles.isNotEmpty)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => _correct(
                  [
                    for (final b in brands)
                      if (b != want.ownBrand) b,
                  ],
                  kindNames,
                  unknownWords(want, titles, [want.name, ...brands, ...kindNames]),
                ),
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('صحّح النوع والماركة'),
              ),
            ),
          if (kinds.isNotEmpty) ...[
            Text('أي نوع تريد؟', style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: [
                for (final k in kinds)
                  FilterChip(
                    label: Text(kindLabel(k)),
                    selected: want.types.contains(k) || k == usual && !want.types.any((t) => t.startsWith('f:')),
                    onSelected: (on) {
                      final now = {...want.types};
                      // The usual form is on until another is picked.
                      if (usual != null && k.startsWith('f:') && !now.any((t) => t.startsWith('f:'))) now.add(usual);
                      on ? now.add(k) : now.remove(k);
                      _narrow(types: now.toList());
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (brands.isNotEmpty) ...[
            Text('أي ماركة؟', style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: [
                FilterChip(
                  label: const Text('كل الماركات'),
                  selected: want.brand.isEmpty,
                  onSelected: (_) => _narrow(brands: const []),
                ),
                for (final b in brands)
                  FilterChip(
                    label: Text(b),
                    selected: want.brands.contains(b),
                    onSelected: (on) => _narrow(
                      brands: [
                        for (final x in brands)
                          if (x == b ? on : want.brands.contains(x)) x,
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (want.not.isNotEmpty) ...[
            Wrap(
              spacing: 6,
              children: [
                for (final w in want.not)
                  InputChip(
                    label: Text('بدون: $w'),
                    onDeleted: () => _narrow(not: [...want.not]..remove(w)),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (sizes.isNotEmpty) ...[
            Text(hasSize ? 'الأحجام المناسبة لك' : 'أي حجم تشتري؟', style: theme.textTheme.titleMedium),
            Text(
              hasSize
                  ? 'اختر حجماً أو أكثر، والمقارنة تكون بينها فقط.'
                  : 'إذا لم تختر، يأخذ التطبيق أفضل قيمة ويتجنب العبوات الكبيرة جداً.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: [
                for (final z in sizes)
                  FilterChip(
                    label: Text(z.label),
                    selected: picked.any(z.same),
                    onSelected: (on) => _pickSizes([
                      for (final x in sizes)
                        if (x.same(z) ? on : picked.any(x.same)) x,
                    ]),
                  ),
              ],
            ),
            if (picked.length != 1) ...[
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('الأفضل قيمة')),
                  ButtonSegment(value: false, label: Text('الأقل سعراً')),
                ],
                selected: {value},
                onSelectionChanged: (v) async {
                  await _mem.setValueMode(_key, v.first);
                  await _mem.keep(_want, _run.offers[_key] ?? const []);
                },
              ),
            ],
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              Expanded(
                child: Text(
                  _onlyExact && hasRules ? 'المطابق لاختيارك (${exact.length})' : 'النتائج (${offers.length})',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              if (hasRules)
                FilterChip(
                  label: const Text('المطابق فقط'),
                  selected: _onlyExact,
                  onSelected: (v) => setState(() => _onlyExact = v),
                ),
            ],
          ),
          if (_onlyExact) ...[
            if (exact.isEmpty && !running)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('لا توجد نتيجة تطابق اختيارك. وسّع النوع أو الماركة أو الحجم، أو افتح «قريبة منه».'),
              ),
            for (final o in exact) _tile(o, PriceMatch.exact, unit: picked.length != 1),
            if (near.isNotEmpty)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('قريبة منه: نوع أو ماركة أو حجم آخر (${near.length})'),
                trailing: Icon(_others ? Icons.expand_less : Icons.expand_more),
                onTap: () => setState(() => _others = !_others),
              ),
            if (_others)
              for (final o in near) _tile(o, matchOf(want, o.title) ?? PriceMatch.other),
          ] else
            for (final o in [...offers]..sort((a, b) => a.price.compareTo(b.price)))
              _tile(o, matchOf(want, o.title) ?? PriceMatch.other),
        ],
        if (status.isEmpty && saved.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'يفتح التطبيق صفحات البحث في المتاجر ويقرأ أسعارها، أربعة متاجر في كل مرة. '
              'يمكنك الخروج من التطبيق أثناء البحث.',
            ),
          ),
      ],
    );
  }

  /// «برايسنا 21», or «قوقل للتسوق 0 من 40» when none of what it showed fits.
  String _countOf(PriceSource src) {
    final fit = _run.counts[_key]?[src.id] ?? 0, all = _run.reads[_key]?[src.id] ?? 0;
    return fit == 0 && all > 0 ? '${tr(src.name)} 0 من $all' : '${tr(src.name)} $fit';
  }

  Widget _tile(PriceOffer o, PriceMatch m, {bool unit = false}) {
    final theme = Theme.of(context);
    final before = _mem.lastAt(_key, o.store, o.title, before: _began);
    final each = unit ? unitPrice(o.price, o.title) : null;
    final diff = before == null ? 0 : o.price - before.price;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        contentPadding: const EdgeInsetsDirectional.only(start: 12, end: 4),
        onTap: () => _open(o.url, o.store, o.title, o.price, offer: o),
        title: Row(
          children: [
            Text(formatMoney(o.price), style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(width: 8),
            Flexible(
              child: Text(o.store, style: theme.textTheme.labelLarge, overflow: TextOverflow.ellipsis),
            ),
            if (diff != 0) ...[
              const SizedBox(width: 6),
              Icon(
                diff > 0 ? Icons.arrow_upward : Icons.arrow_downward,
                size: 14,
                color: diff > 0 ? theme.colorScheme.error : Colors.green.shade700,
              ),
            ],
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(o.title, maxLines: 2, overflow: TextOverflow.ellipsis),
            if (each != null)
              Text(
                '${formatMoney(each)} ${tr(unitWord(o.title))}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            if (m != PriceMatch.exact)
              Text(switch (m) {
                PriceMatch.kind => 'نوع آخر',
                PriceMatch.brand => _want.brand.isEmpty ? 'حجم آخر أو غير مذكور' : 'نفس الماركة، حجم آخر أو غير مذكور',
                _ => _want.brand.isEmpty ? 'اسم أو حجم آخر' : 'ماركة أخرى أو غير مذكورة',
              }, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.tertiary)),
            if (diff != 0 && before != null)
              Text('كان ${formatMoney(before.price)} ${priceAgo(before.at)}', style: theme.textTheme.bodySmall),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: tr('ليس ما أريده'),
              icon: const Icon(Icons.block, size: 20),
              onPressed: () => _exclude(o),
            ),
            IconButton(
              tooltip: tr('اعتمد هذا السعر'),
              icon: const Icon(Icons.bookmark_add_outlined),
              onPressed: () => _pick(o),
            ),
          ],
        ),
      ),
    );
  }
}

/// «الأرخص المحفوظ: 8.25 ر.س في نون», or the best value among several sizes, with its size.
String bestLine(String key, PriceRecord best) {
  final size = sizeOf(best.title);
  final at = '${formatMoney(best.price)} في ${best.store}';
  if (!PriceMemory.instance.valueMode(key) || size == null) return 'الأرخص المحفوظ: $at';
  return 'الأفضل قيمة: ${size.label} بـ $at';
}

/// The latest price kept for each store.
class _SavedCard extends StatelessWidget {
  final PriceWant want;
  final List<PriceRecord> saved;
  final void Function(String url, String store, String title, int price) onOpen;
  final void Function(String store) onBlock;
  const _SavedCard({required this.want, required this.saved, required this.onOpen, required this.onBlock});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mem = PriceMemory.instance;
    final best = saved.first;
    return Card(
      margin: const EdgeInsets.only(top: 12),
      color: theme.colorScheme.primaryContainer,
      child: ExpansionTile(
        shape: const Border(),
        title: Text(bestLine(want.key, best)),
        subtitle: Text('${priceAgo(best.at)} · ${saved.length} متجر خلال 3 أسابيع'),
        children: [
          for (final r in saved)
            ListTile(
              dense: true,
              onTap: () => onOpen(r.url, r.store, r.title, r.price),
              leading: Icon(r.sure ? Icons.bookmark : Icons.auto_awesome, size: 18),
              title: Text('${formatMoney(r.price)} · ${r.store}'),
              subtitle: Text(
                [
                  r.title,
                  priceAgo(r.at),
                  if (mem.lastAt(want.key, r.store, r.title, before: r.at) case final p?)
                    'قبله ${formatMoney(p.price)}',
                ].where((x) => x.isNotEmpty).join(' · '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: PopupMenuButton<int>(
                icon: const Icon(Icons.more_vert, size: 18),
                onSelected: (v) => v == 0 ? mem.forget(want.key, r) : onBlock(r.store),
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 0, child: Text('احذف هذا السعر')),
                  if (!mem.sources.any((x) => x.many && x.name == r.store))
                    const PopupMenuItem(value: 1, child: Text('لا أريد هذا المتجر')),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              'الأيقونة ✦ = حُفظ تلقائياً لأنه نفس الماركة والحجم، والإشارة = اعتمدته بنفسك. الأسعار محفوظة على هذا الجوال فقط.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

/// Says of each word whether it is a brand, a kind, or neither. The app keeps
/// it for every product.
class _WordRoles extends StatefulWidget {
  final List<String> brands, kinds, others;
  const _WordRoles({required this.brands, required this.kinds, required this.others});

  @override
  State<_WordRoles> createState() => _WordRolesState();
}

class _WordRolesState extends State<_WordRoles> {
  final _word = TextEditingController();
  late final _roles = <String, String>{
    for (final w in widget.others) w: 'x',
    for (final w in widget.kinds) w: 'k',
    for (final w in widget.brands) w: 'b',
  };
  late final _words = [...widget.brands, ...widget.kinds, ...widget.others];

  @override
  void dispose() {
    _word.dispose();
    super.dispose();
  }

  Future<void> _set(String w, String role) async {
    setState(() => _roles[w] = role);
    await PriceMemory.instance.setRole(w, role);
  }

  void _add() {
    final w = _word.text.trim();
    if (w.isEmpty) return;
    _word.clear();
    if (!_words.contains(w)) _words.insert(0, w);
    _set(w, 'b');
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('صحّح النوع والماركة', style: Theme.of(context).textTheme.titleMedium),
            const Text('حدد لكل كلمة ما هي، ويتذكرها التطبيق في كل الأصناف.'),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final w in _words)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(child: Text(w, style: Theme.of(context).textTheme.bodyLarge)),
                          SegmentedButton<String>(
                            key: ValueKey('role-$w'),
                            showSelectedIcon: false,
                            style: const ButtonStyle(visualDensity: VisualDensity.compact),
                            segments: const [
                              ButtonSegment(value: 'b', label: Text('ماركة')),
                              ButtonSegment(value: 'k', label: Text('نوع')),
                              ButtonSegment(value: 'x', label: Text('لا شيء')),
                            ],
                            selected: {_roles[w]!},
                            onSelectionChanged: (v) => _set(w, v.first),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _word,
                    onSubmitted: (_) => _add(),
                    decoration: const InputDecoration(labelText: 'أضف كلمة أخرى', isDense: true),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(onPressed: _add, child: const Text('أضف')),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton(onPressed: () => Navigator.pop(context), child: const Text('تم')),
          ],
        ),
      ),
    ),
  );
}

/// Short line for a product's card: the cheapest price kept.
class PriceHint extends StatelessWidget {
  final PriceWant want;
  const PriceHint({super.key, required this.want});

  @override
  Widget build(BuildContext context) {
    final mem = PriceMemory.instance;
    mem.load(context.read<AppState>().db);
    return ListenableBuilder(
      listenable: mem,
      builder: (context, _) {
        final best = mem.best(want.key);
        return Card(
          child: ListTile(
            leading: const Icon(Icons.price_check),
            title: const Text('قارن الأسعار في المتاجر'),
            subtitle: Text(
              best == null
                  ? 'يبحث في قوقل للتسوق والمتاجر ويعطيك الأرخص لنفس المنتج والماركة'
                  : '${tr(bestLine(want.key, best))} · ${tr(priceAgo(best.at))}',
            ),
            trailing: const Icon(Icons.chevron_left),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PriceHuntScreen(want: want))),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------- sources

class PriceSourcesScreen extends StatelessWidget {
  const PriceSourcesScreen({super.key});

  static const kinds = {'all': 'الكل', 'grocery': 'مقاضي', 'devices': 'أجهزة ومقتنيات'};

  @override
  Widget build(BuildContext context) {
    final mem = PriceMemory.instance;
    return ListenableBuilder(
      listenable: mem,
      builder: (context, _) {
        final list = mem.sources;
        return Scaffold(
          appBar: AppBar(
            title: const Text('المتاجر التي يُبحث فيها'),
            actions: [
              PopupMenuButton<int>(
                onSelected: (_) => mem.resetSources(),
                itemBuilder: (_) => [const PopupMenuItem(value: 0, child: Text('استرجاع القائمة الأصلية'))],
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            heroTag: 'add-source',
            onPressed: () => _edit(context, null),
            icon: const Icon(Icons.add),
            label: const Text('متجر'),
          ),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text(
                  'قوقل للتسوق وبرايسنا يجمعان أسعار مئات المتاجر. أضف أي متجر آخر: افتح موقعه وابحث عن أي كلمة، '
                  'وانسخ رابط صفحة النتائج، وضع {q} مكان الكلمة.',
                ),
              ),
              for (final s in list)
                SwitchListTile(
                  value: s.on,
                  title: Text(s.name),
                  subtitle: Text('${tr(kinds[s.kind] ?? s.kind)} · ${Uri.tryParse(s.url)?.host ?? s.url}'),
                  secondary: IconButton(icon: const Icon(Icons.edit_outlined), onPressed: () => _edit(context, s)),
                  onChanged: (v) => mem.setSources([for (final x in list) x.id == s.id ? x.copyWith(on: v) : x]),
                ),
              if (mem.blocked.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Text('متاجر لا تريدها', style: Theme.of(context).textTheme.titleMedium),
                ),
                for (final b in mem.blocked)
                  ListTile(
                    leading: const Icon(Icons.block),
                    title: Text(b),
                    trailing: TextButton(onPressed: () => mem.setBlocked(b, false), child: const Text('أظهره من جديد')),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }

  Future<void> _edit(BuildContext context, PriceSource? s) async {
    final mem = PriceMemory.instance;
    final name = TextEditingController(text: s?.name ?? '');
    final url = TextEditingController(text: s?.url ?? 'https://');
    var kind = s?.kind ?? 'all';
    final ok = await showDialog<String>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text(s == null ? 'متجر جديد' : 'تعديل المتجر'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'الاسم'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: url,
                  textDirection: TextDirection.ltr,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(labelText: 'رابط صفحة البحث', helperText: 'ضع {q} مكان كلمة البحث'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: kind,
                  decoration: const InputDecoration(labelText: 'يُبحث فيه عن'),
                  items: [for (final e in kinds.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                  onChanged: (v) => set(() => kind = v ?? 'all'),
                ),
              ],
            ),
          ),
          actions: [
            if (s != null) TextButton(onPressed: () => Navigator.pop(d, 'delete'), child: const Text('حذف')),
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(d, 'save'), child: const Text('حفظ')),
          ],
        ),
      ),
    );
    final list = [...mem.sources];
    if (ok == 'delete' && s != null) {
      await mem.setSources(list..removeWhere((x) => x.id == s.id));
    } else if (ok == 'save') {
      final n = name.text.trim(), u = url.text.trim();
      if (n.isEmpty || !u.startsWith('http') || !u.contains('{q}')) {
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('اكتب الاسم ورابطاً يبدأ بـ http وفيه {q}')));
        }
        return;
      }
      final next = s == null
          ? PriceSource('u${DateTime.now().millisecondsSinceEpoch}', n, u, kind: kind)
          : s.copyWith(name: n, url: u, kind: kind);
      if (s != null) await mem.forgetLink(s.id);
      await mem.setSources(s == null ? [...list, next] : [for (final x in list) x.id == s.id ? next : x]);
    }
  }
}

// ---------------------------------------------------------------- basket

/// «سلة الأسبوع»: the cheapest way to buy the whole shopping list.
class PriceBasketScreen extends StatefulWidget {
  const PriceBasketScreen({super.key});

  @override
  State<PriceBasketScreen> createState() => _PriceBasketScreenState();
}

class _PriceBasketScreenState extends State<PriceBasketScreen> {
  /// Search every store, not only the sites that gather many stores.
  bool _wide = false;

  PriceMemory get _mem => PriceMemory.instance;
  PriceRunner get _run => PriceRunner.instance;

  @override
  void initState() {
    super.initState();
    _mem.load(context.read<AppState>().db);
  }

  List<(ShopItem, PriceWant)> _rows(AppState s) => [for (final r in s.shoppingList) (r, wantOfShop(s, r))];

  List<PriceSource> get _sources {
    final all = _mem.sources.where((x) => x.on && !_mem.isBlocked(x.name) && x.forKind('grocery')).toList();
    final quick = all.where((x) => x.many || const {'panda', 'danube', 'tamimi'}.contains(x.id)).toList();
    return _wide || quick.isEmpty ? all : quick;
  }

  void _start(AppState s, {required bool all}) {
    final wants = [
      for (final r in _rows(s))
        if (all || _mem.best(r.$2.key) == null) r.$2,
    ];
    if (wants.isEmpty || _sources.isEmpty) return;
    _run.onFinished = (title, body) => s.onAlert?.call(title, body);
    final first = _sources;
    _run.huntAll(
      wants,
      first,
      // The big shops whose pages are known to work, for what the first sites do not have.
      more: _mem.sources
          .where((x) => x.on && !_mem.isBlocked(x.name) && x.forKind('grocery') && !first.any((f) => f.id == x.id))
          .where((x) => const {'amazon', 'noon', 'carrefour', 'lulu'}.contains(x.id) || x.id.startsWith('u'))
          .toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final rows = _rows(s);
    final body = ListenableBuilder(
      listenable: Listenable.merge([_mem, _run]),
      builder: (context, _) {
        final sources = _sources.length;
        final running = _run.basketKeys.isNotEmpty && _run.busy;
        final lines = [
          for (final r in rows)
            BasketLine(r.$2.key, [r.$1.name, r.$2.brand].where((x) => x.isNotEmpty).join(' · '), r.$1.wantQty),
        ];
        final res = priceBasket(lines, _mem.latestByStore, rank: _mem.rank);
        final missing = rows.where((r) => _mem.best(r.$2.key) == null).length;
        int minutes(int items) => PriceRunner.minutesFor(items * sources);
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            if (rows.isEmpty)
              const Padding(padding: EdgeInsets.all(24), child: Text('قائمة التسوق فارغة.'))
            else if (running) ...[
              LinearProgressIndicator(value: _run.total == 0 ? null : _run.done / _run.total),
              const SizedBox(height: 8),
              Text('تم ${_run.done} من ${_run.total} صفحة'),
              Text(_run.current, style: theme.textTheme.bodySmall),
              const SizedBox(height: 4),
              Text(
                'يمكنك الخروج من التطبيق أو إطفاء الشاشة، وسيصلك إشعار عند الانتهاء. لا تغلق التطبيق من قائمة التطبيقات المفتوحة.',
                style: theme.textTheme.bodySmall,
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton.icon(
                  onPressed: _run.stop,
                  icon: const Icon(Icons.stop),
                  label: const Text('إيقاف'),
                ),
              ),
            ] else ...[
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('بحث سريع')),
                  ButtonSegment(value: true, label: Text('بحث شامل')),
                ],
                selected: {_wide},
                onSelectionChanged: (v) => setState(() => _wide = v.first),
              ),
              const SizedBox(height: 6),
              Text(
                _wide ? 'يبحث في كل المتاجر المختارة ($sources).' : 'يبحث في قوقل وبرايسنا وبنده والدانوب والتميمي، وما لا يجده فيها يبحث عنه في بقية المتاجر الكبيرة.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (missing > 0)
                    FilledButton.icon(
                      onPressed: () => _start(s, all: false),
                      icon: const Icon(Icons.search),
                      label: Text('ابحث عن $missing بلا سعر (~${minutes(missing)} د)'),
                    ),
                  OutlinedButton.icon(
                    onPressed: () => _start(s, all: true),
                    icon: const Icon(Icons.refresh),
                    label: Text('حدّث الكل (~${minutes(rows.length)} د)'),
                  ),
                ],
              ),
            ],
            if (res.cheapest.picks.isNotEmpty) ...[
              const SizedBox(height: 16),
              _PlanCard(
                title: 'الأفضل لكل صنف (${_storesOf(res.cheapest).length} متاجر)',
                plan: res.cheapest,
                highlight: true,
              ),
              if (res.pair != null && _storesOf(res.cheapest).length > 2)
                _PlanCard(
                  title: 'متجران فقط: ${res.pair!.stores.first} + ${res.pair!.stores.last}',
                  plan: res.pair!,
                  vs: res.singles.firstOrNull,
                ),
              if (res.singles.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('من متجر واحد', style: theme.textTheme.titleMedium),
                for (final p in res.singles.take(4))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${p.stores.first}: ${formatMoney(p.total)}'),
                    subtitle: Text(p.missing.isEmpty ? 'كل الأصناف' : 'ينقصه ${p.missing.length} من ${lines.length}'),
                  ),
              ],
            ],
            const SizedBox(height: 16),
            Text('الأصناف', style: theme.textTheme.titleMedium),
            for (final r in rows)
              Builder(
                builder: (context) {
                  final best = _mem.best(r.$2.key);
                  final review = _run.review.contains(r.$2.key);
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      best != null
                          ? Icons.check_circle_outline
                          : review
                          ? Icons.help_outline
                          : Icons.radio_button_unchecked,
                      color: review ? theme.colorScheme.tertiary : null,
                    ),
                    title: Text('${r.$1.name}${r.$2.brand.isEmpty ? '' : ' · ${r.$2.brand}'} × ${r.$1.wantQty}'),
                    subtitle: Text(
                      best != null
                          ? '${tr(bestLine(r.$2.key, best))} · ${tr(priceAgo(best.at))}\n${best.title}'
                          : review
                          ? 'لم يُعثر على سعر مناسب: اضغط لتعدّل النوع أو الماركة أو الحجم'
                          : 'لا سعر بعد',
                    ),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () =>
                        Navigator.of(context).push(MaterialPageRoute(builder: (_) => PriceHuntScreen(want: r.$2))),
                  );
                },
              ),
          ],
        );
      },
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('سلة الأسبوع: أرخص متجر'),
        actions: [
          IconButton(
            tooltip: tr('المتاجر'),
            icon: const Icon(Icons.storefront_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PriceSourcesScreen())),
          ),
        ],
      ),
      body: body,
    );
  }
}

List<String> _storesOf(BasketPlan p) => {...p.picks.map((x) => x.record.store)}.toList();

class _PlanCard extends StatelessWidget {
  final String title;
  final BasketPlan plan;
  final bool highlight;
  final BasketPlan? vs;
  const _PlanCard({required this.title, required this.plan, this.highlight = false, this.vs});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final byStore = <String, List<BasketPick>>{};
    for (final p in plan.picks) {
      byStore.putIfAbsent(p.record.store, () => []).add(p);
    }
    final saving =
        vs != null && vs!.missing.length == plan.missing.length && vs!.fair == vs!.total && plan.fair == plan.total
        ? vs!.total - plan.total
        : 0;
    return Card(
      color: highlight ? theme.colorScheme.primaryContainer : null,
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ExpansionTile(
        shape: const Border(),
        title: Text(title),
        subtitle: Text(
          [
            formatMoney(plan.total),
            if (plan.missing.isNotEmpty) 'ينقصه ${plan.missing.length} بلا سعر',
            if (saving > 0) 'يوفر ${formatMoney(saving)} عن أرخص متجر واحد',
          ].join(' · '),
        ),
        children: [
          for (final e in byStore.entries) ...[
            ListTile(
              dense: true,
              contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 16),
              title: Text(e.key, style: theme.textTheme.titleSmall),
              trailing: Text(formatMoney(e.value.fold(0, (s, p) => s + p.total))),
            ),
            for (final p in e.value)
              ListTile(
                dense: true,
                visualDensity: VisualDensity.compact,
                contentPadding: const EdgeInsetsDirectional.only(start: 32, end: 16),
                title: Text(
                  [
                        p.line.label,
                        if (PriceMemory.instance.valueMode(p.line.key)) ?sizeOf(p.record.title)?.label,
                      ].join(' · ') +
                      (p.line.qty > 1 ? ' × ${p.line.qty}' : ''),
                ),
                trailing: Text(formatMoney(p.total), style: theme.textTheme.bodySmall),
              ),
          ],
        ],
      ),
    );
  }
}
