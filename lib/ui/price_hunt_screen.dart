import 'dart:async';

import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../data/purchases.dart';
import '../i18n/widgets.dart';
import '../state/app_state.dart';
import '../state/price_hunt.dart';
import '../util/format.dart';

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
  return PriceWant(
    PriceMemory.shopKey(baseShopId(row.id), b?.id),
    row.name,
    brand: b?.brand ?? '',
    size: b?.size ?? '',
  );
}

PriceWant wantOfWish(WishItem w) => PriceWant(PriceMemory.wishKey(w.id), w.name, kind: 'devices');

/// Opens store pages in one hidden web view and reads the products on them.
class PriceHunter {
  WebViewController? _c;
  Completer<void>? _page;
  bool stopped = false;

  /// Tests and previews: offers to return instead of opening pages.
  static Future<List<PriceOffer>> Function(PriceSource, String)? fake;

  WebViewController get controller => _c ??= WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setNavigationDelegate(
      NavigationDelegate(
        onPageFinished: (_) {
          if (_page?.isCompleted == false) _page!.complete();
        },
        // Links that open store apps stay inside the page.
        onNavigationRequest: (r) => r.url.startsWith('http') ? NavigationDecision.navigate : NavigationDecision.prevent,
      ),
    );

  bool get hasView => _c != null;

  Future<List<PriceOffer>> run(PriceSource src, String query) async {
    if (fake != null) return fake!(src, query);
    final c = controller;
    _page = Completer();
    try {
      await c.loadRequest(Uri.parse(src.urlFor(query)));
    } catch (_) {
      return const [];
    }
    await _page!.future.timeout(const Duration(seconds: 15), onTimeout: () {});
    var best = <PriceOffer>[];
    var last = -1;
    for (var i = 0; i < 5 && !stopped; i++) {
      await Future<void>.delayed(Duration(milliseconds: i == 0 ? 1500 : 1800));
      if (stopped) break;
      try {
        final found = offersFromJs(src, await c.runJavaScriptReturningResult(priceExtractJs));
        if (found.length > best.length) best = found;
        if (found.isNotEmpty && found.length == last) break;
        last = found.length;
        if (i == 1) await c.runJavaScript(scrollDownJs);
      } catch (_) {}
    }
    return best;
  }
}

enum _St { wait, run, done, fail }

class PriceHuntScreen extends StatefulWidget {
  final PriceWant want;

  /// Start searching at once.
  final bool auto;
  const PriceHuntScreen({super.key, required this.want, this.auto = true});

  @override
  State<PriceHuntScreen> createState() => _PriceHuntScreenState();
}

class _PriceHuntScreenState extends State<PriceHuntScreen> {
  final _hunter = PriceHunter();
  late final _query = TextEditingController(text: widget.want.query);
  final _offers = <PriceOffer>[];
  final _status = <String, _St>{};
  final _counts = <String, int>{};
  Map<String, PriceRecord> _before = {};
  bool _running = false;
  bool _showPage = false;
  bool _onlyExact = true;
  bool _others = false;
  String? _current;

  PriceMemory get _mem => PriceMemory.instance;

  List<PriceSource> get _sources => _mem.sources.where((x) => x.on && x.forKind(widget.want.kind)).toList();

  @override
  void initState() {
    super.initState();
    _onlyExact = widget.want.brand.isNotEmpty || widget.want.size.isNotEmpty;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _mem.load(context.read<AppState>().db);
      if (widget.auto && mounted) _search();
    });
  }

  @override
  void dispose() {
    _hunter.stopped = true;
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _query.text.trim();
    if (q.isEmpty || _running) return;
    final key = widget.want.key;
    final want = PriceWant(key, widget.want.name, brand: widget.want.brand, size: widget.want.size);
    setState(() {
      _running = true;
      _hunter.stopped = false;
      _offers.clear();
      _counts.clear();
      _before = {
        for (final s in {..._mem.history(key).map((r) => r.store)}) s: _mem.lastAt(key, s)!,
      };
      for (final s in _sources) {
        _status[s.id] = _St.wait;
      }
    });
    for (final src in _sources) {
      if (_hunter.stopped || !mounted) break;
      setState(() {
        _status[src.id] = _St.run;
        _current = src.name;
      });
      final found = await _hunter.run(src, q);
      if (!mounted) return;
      final fitting = found.where((o) => matchOf(want, o.title) != null).toList();
      setState(() {
        _offers.addAll(fitting);
        _counts[src.id] = fitting.length;
        _status[src.id] = found.isEmpty ? _St.fail : _St.done;
      });
      await _mem.addAll(key, PriceMemory.autoRecords(want, fitting, DateTime.now()));
    }
    if (mounted) {
      setState(() {
        _running = false;
        _current = null;
      });
    }
  }

  void _stop() => setState(() {
    _hunter.stopped = true;
    _running = false;
    _current = null;
    for (final e in _status.entries.toList()) {
      if (e.value == _St.wait || e.value == _St.run) _status[e.key] = _St.fail;
    }
  });

  Future<void> _pick(PriceOffer o) async {
    await _mem.add(widget.want.key, PriceRecord(o.store, o.title, o.price, o.url, DateTime.now(), sure: true));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('حُفظ: ${formatMoney(o.price)} في ${o.store}')));
  }

  Future<void> _open(String url) async {
    if (url.isEmpty) return;
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    context.watch<AppState>();
    final theme = Theme.of(context);
    final want = widget.want;
    final grouped = <PriceMatch, List<PriceOffer>>{};
    for (final o in _offers) {
      grouped.putIfAbsent(matchOf(want, o.title)!, () => []).add(o);
    }
    for (final l in grouped.values) {
      l.sort((a, b) => a.price.compareTo(b.price));
    }
    final exact = grouped[PriceMatch.exact] ?? const [];
    final near = [...?grouped[PriceMatch.brand], ...?grouped[PriceMatch.other]]
      ..sort((a, b) => a.price.compareTo(b.price));

    final results = ListenableBuilder(
      listenable: _mem,
      builder: (context, _) {
        final saved = _mem.latestByStore(want.key);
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
                _running
                    ? OutlinedButton.icon(onPressed: _stop, icon: const Icon(Icons.stop), label: const Text('إيقاف'))
                    : FilledButton(onPressed: _search, child: const Text('ابحث')),
              ],
            ),
            if (want.brand.isNotEmpty || want.size.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'المطلوب: ${want.brand.isEmpty
                      ? want.size
                      : want.size.isEmpty
                      ? want.brand
                      : '${want.brand} · ${want.size}'}',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            const SizedBox(height: 8),
            if (_status.isNotEmpty)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final src in _sources)
                    if (_status[src.id] case final st?)
                      Chip(
                        visualDensity: VisualDensity.compact,
                        avatar: switch (st) {
                          _St.run => const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          _St.done => const Icon(Icons.check, size: 16),
                          _St.fail => const Icon(Icons.remove, size: 16),
                          _St.wait => const Icon(Icons.schedule, size: 16),
                        },
                        label: Text(
                          st == _St.done ? '${src.name} ${_counts[src.id] ?? 0}' : src.name,
                          style: theme.textTheme.labelSmall,
                        ),
                      ),
                ],
              ),
            if (_running && _current != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('يقرأ الأسعار من $_current…', style: theme.textTheme.bodySmall),
              ),
            if (saved.isNotEmpty) _SavedCard(want: want, saved: saved, onOpen: _open),
            if (_offers.isNotEmpty || (!_running && _status.isNotEmpty)) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _onlyExact && (want.brand.isNotEmpty || want.size.isNotEmpty)
                          ? 'نفس المنتج والماركة والحجم (${exact.length})'
                          : 'النتائج (${_offers.length})',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  if (want.brand.isNotEmpty || want.size.isNotEmpty)
                    FilterChip(
                      label: const Text('المطابق فقط'),
                      selected: _onlyExact,
                      onSelected: (v) => setState(() => _onlyExact = v),
                    ),
                ],
              ),
              if (_onlyExact) ...[
                if (exact.isEmpty && !_running)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('لم يُعثر على نفس الماركة والحجم. جرّب تعديل كلمات البحث، أو افتح «قريبة منه».'),
                  ),
                for (final o in exact) _tile(o, PriceMatch.exact),
                if (near.isNotEmpty)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('قريبة منه: حجم أو ماركة أخرى (${near.length})'),
                    trailing: Icon(_others ? Icons.expand_less : Icons.expand_more),
                    onTap: () => setState(() => _others = !_others),
                  ),
                if (_others)
                  for (final o in near) _tile(o, matchOf(want, o.title)!),
              ] else
                for (final o in [..._offers]..sort((a, b) => a.price.compareTo(b.price)))
                  _tile(o, matchOf(want, o.title)!),
            ],
            if (_status.isEmpty && saved.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  'يفتح التطبيق صفحات البحث في المتاجر واحدة بعد الأخرى ويقرأ أسعارها. '
                  'إذا طلب متجر اختيار المدينة أو التحقق، اضغط «عرض الصفحة» وأكمل مرة واحدة.',
                ),
              ),
          ],
        );
      },
    );

    return Scaffold(
      appBar: AppBar(
        title: Text('أرخص سعر: ${want.name}'),
        actions: [
          if (_hunter.hasView)
            IconButton(
              tooltip: tr(_showPage ? 'عرض النتائج' : 'عرض الصفحة'),
              icon: Icon(_showPage ? Icons.list_alt : Icons.web),
              onPressed: () => setState(() => _showPage = !_showPage),
            ),
          IconButton(
            tooltip: tr('المتاجر'),
            icon: const Icon(Icons.storefront_outlined),
            onPressed: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PriceSourcesScreen()));
              if (mounted) setState(() {});
            },
          ),
        ],
      ),
      body: Stack(
        children: [
          // The page stays laid out under the results so it keeps loading.
          if (_hunter.hasView) Positioned.fill(child: WebViewWidget(controller: _hunter.controller)),
          if (!_showPage)
            Positioned.fill(
              child: Material(color: theme.scaffoldBackgroundColor, child: results),
            ),
        ],
      ),
    );
  }

  Widget _tile(PriceOffer o, PriceMatch m) {
    final theme = Theme.of(context);
    final before = _before[o.store];
    final diff = before == null ? 0 : o.price - before.price;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        contentPadding: const EdgeInsetsDirectional.only(start: 12, end: 4),
        onTap: () => _open(o.url),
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
            if (m != PriceMatch.exact)
              Text(
                m == PriceMatch.brand ? 'نفس الماركة، حجم آخر أو غير مذكور' : 'ماركة أخرى أو غير مذكورة',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.tertiary),
              ),
            if (diff != 0 && before != null)
              Text('كان ${formatMoney(before.price)} ${priceAgo(before.at)}', style: theme.textTheme.bodySmall),
          ],
        ),
        trailing: IconButton(
          tooltip: tr('اعتمد هذا السعر'),
          icon: const Icon(Icons.bookmark_add_outlined),
          onPressed: () => _pick(o),
        ),
      ),
    );
  }
}

/// The latest price kept for each store.
class _SavedCard extends StatelessWidget {
  final PriceWant want;
  final List<PriceRecord> saved;
  final void Function(String url) onOpen;
  const _SavedCard({required this.want, required this.saved, required this.onOpen});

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
        title: Text('الأرخص المحفوظ: ${formatMoney(best.price)} في ${best.store}'),
        subtitle: Text('${priceAgo(best.at)} · ${saved.length} متجر خلال 3 أسابيع'),
        children: [
          for (final r in saved)
            ListTile(
              dense: true,
              onTap: () => onOpen(r.url),
              leading: Icon(r.sure ? Icons.bookmark : Icons.auto_awesome, size: 18),
              title: Text('${formatMoney(r.price)} · ${r.store}'),
              subtitle: Text(
                [
                  r.title,
                  priceAgo(r.at),
                  if (mem.previousAt(want.key, r.store) case final p?) 'قبله ${formatMoney(p.price)}',
                ].where((x) => x.isNotEmpty).join(' · '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: IconButton(
                tooltip: tr('حذف'),
                icon: const Icon(Icons.close, size: 18),
                onPressed: () => mem.forget(want.key, r),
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
                  : 'الأرخص المحفوظ: ${formatMoney(best.price)} في ${best.store} · ${priceAgo(best.at)}',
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
  final _hunter = PriceHunter();
  bool _running = false;
  bool _showPage = false;
  String _progress = '';
  final _review = <String>{};

  PriceMemory get _mem => PriceMemory.instance;

  @override
  void initState() {
    super.initState();
    _mem.load(context.read<AppState>().db);
  }

  @override
  void dispose() {
    _hunter.stopped = true;
    super.dispose();
  }

  List<(ShopItem, PriceWant)> _rows(AppState s) => [for (final r in s.shoppingList) (r, wantOfShop(s, r))];

  Future<void> _start(AppState s, {required bool all}) async {
    final rows = _rows(s).where((r) => all || _mem.best(r.$2.key) == null).toList();
    final sources = _mem.sources.where((x) => x.on && x.forKind('grocery')).toList();
    if (rows.isEmpty || sources.isEmpty) return;
    setState(() {
      _running = true;
      _hunter.stopped = false;
      _review.clear();
    });
    for (var i = 0; i < rows.length && !_hunter.stopped; i++) {
      final want = rows[i].$2;
      var exact = 0;
      for (final src in sources) {
        if (_hunter.stopped || !mounted) break;
        setState(() => _progress = 'الصنف ${i + 1} من ${rows.length}: ${want.name} · ${src.name}');
        final found = await _hunter.run(src, want.query);
        final recs = PriceMemory.autoRecords(want, found, DateTime.now());
        exact += recs.length;
        await _mem.addAll(want.key, recs);
      }
      if (exact == 0 && mounted) setState(() => _review.add(want.key));
    }
    if (mounted) {
      setState(() {
        _running = false;
        _progress = '';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final rows = _rows(s);
    final sources = _mem.sources.where((x) => x.on && x.forKind('grocery')).length;
    final body = ListenableBuilder(
      listenable: _mem,
      builder: (context, _) {
        final lines = [
          for (final r in rows)
            BasketLine(r.$2.key, [r.$1.name, r.$2.brand].where((x) => x.isNotEmpty).join(' · '), r.$1.wantQty),
        ];
        final res = priceBasket(lines, _mem.latestByStore);
        final missing = rows.where((r) => _mem.best(r.$2.key) == null).length;
        final minutes = ((all) => (all * sources * 8 / 60).ceil());
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            if (rows.isEmpty)
              const Padding(padding: EdgeInsets.all(24), child: Text('قائمة التسوق فارغة.'))
            else if (_running) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 8),
              Text(_progress),
              const SizedBox(height: 4),
              Text('اترك الشاشة مفتوحة حتى ينتهي.', style: theme.textTheme.bodySmall),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton.icon(
                  onPressed: () => setState(() => _hunter.stopped = true),
                  icon: const Icon(Icons.stop),
                  label: const Text('إيقاف'),
                ),
              ),
            ] else ...[
              Text(
                'يبحث عن كل صنف بنفس ماركته وحجمه في $sources متجر، ويحفظ الأسعار المطابقة تلقائياً.',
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
                title: 'الأرخص لكل صنف (${_storesOf(res.cheapest).length} متاجر)',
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
                  final review = _review.contains(r.$2.key);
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
                          ? '${formatMoney(best.price)} في ${best.store} · ${priceAgo(best.at)}'
                          : review
                          ? 'لم يُعثر على نفس الماركة والحجم: اضغط لتختار بنفسك'
                          : 'لا سعر بعد',
                    ),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: _running
                        ? null
                        : () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => PriceHuntScreen(want: r.$2, auto: best == null),
                            ),
                          ),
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
          if (_hunter.hasView)
            IconButton(
              tooltip: tr(_showPage ? 'عرض النتائج' : 'عرض الصفحة'),
              icon: Icon(_showPage ? Icons.list_alt : Icons.web),
              onPressed: () => setState(() => _showPage = !_showPage),
            ),
          IconButton(
            tooltip: tr('المتاجر'),
            icon: const Icon(Icons.storefront_outlined),
            onPressed: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PriceSourcesScreen()));
              if (mounted) setState(() {});
            },
          ),
        ],
      ),
      body: Stack(
        children: [
          if (_hunter.hasView) Positioned.fill(child: WebViewWidget(controller: _hunter.controller)),
          if (!_showPage)
            Positioned.fill(
              child: Material(color: theme.scaffoldBackgroundColor, child: body),
            ),
        ],
      ),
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
    final saving = vs != null && vs!.missing.length == plan.missing.length ? vs!.total - plan.total : 0;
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
                title: Text('${p.line.label} × ${p.line.qty}'),
                trailing: Text(formatMoney(p.total), style: theme.textTheme.bodySmall),
              ),
          ],
        ],
      ),
    );
  }
}
