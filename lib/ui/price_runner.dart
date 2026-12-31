import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../i18n/widgets.dart';
import '../state/price_fetch.dart';
import '../state/price_hunt.dart';

/// Opens store pages in a web view and reads the products on them.
class PriceHunter {
  PriceHunter();

  /// Takes over the page of one that got stuck, which gives up.
  PriceHunter.after(PriceHunter old) : _c = old._c {
    old.stopped = true;
    old._c = null;
    if (_c case final c?) {
      unawaited(c.setNavigationDelegate(_delegate()).catchError((Object _) {}));
      rest();
    }
  }

  WebViewController? _c;
  Completer<void>? _page;
  bool stopped = false;

  /// Tests and previews: offers to return instead of opening pages.
  static Future<List<PriceOffer>> Function(PriceSource, String)? fake;

  WebViewController get controller => _c ??= WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setNavigationDelegate(_delegate());

  NavigationDelegate _delegate() => NavigationDelegate(
    onPageFinished: (_) {
      if (_page?.isCompleted == false) _page!.complete();
    },
    // Links that open store apps stay inside the page.
    onNavigationRequest: (r) =>
        r.url.startsWith('http') || r.url == 'about:blank' ? NavigationDecision.navigate : NavigationDecision.prevent,
  );

  /// An empty page: a shop's page goes on working, and slows the phone, as long as it is open.
  void rest() {
    if (_c case final c?) unawaited(c.loadRequest(Uri.parse('about:blank')).catchError((Object _) {}));
  }

  /// Lets the page go.
  void close() {
    rest();
    _c = null;
  }

  /// What [js] gives; a page that hangs does not hold the search up.
  Future<Object> _js(String js) => controller.runJavaScriptReturningResult(js).timeout(const Duration(seconds: 8));

  bool get hasView => _c != null;

  Future<void> open(String url) async {
    try {
      await controller.loadRequest(Uri.parse(url));
    } catch (_) {}
  }

  /// Stores whose own search box gave nothing this session, and how often:
  /// after two times it is not typed in again.
  static final _noBox = <String, int>{};

  Future<List<PriceOffer>> run(PriceSource source, String query, {bool Function(PriceOffer)? fits}) async {
    if (fake != null) return fake!(source, query);
    final mem = PriceMemory.instance;
    final src = mem.linked(source);
    final found = await _read(src, () => controller.loadRequest(Uri.parse(src.urlFor(query))));
    // A wrong link may still show products: the home page's, not what was asked for.
    bool good(List<PriceOffer> l) => fits == null ? l.isNotEmpty : l.any(fits);
    if (good(found) ||
        stopped ||
        source.many ||
        PriceSource.known.contains(source.id) ||
        (_noBox[source.id] ?? 0) >= 2) {
      return found;
    }
    // The link may be wrong: search the way a person would, and learn the link.
    var typed = await _type(query);
    if (!typed && !stopped) {
      await _load(() => controller.loadRequest(Uri.parse(Uri.parse(source.url).origin)));
      typed = await _type(query);
    }
    final again = typed ? await _read(src, null) : const <PriceOffer>[];
    if (!good(again)) {
      if (!stopped) _noBox[source.id] = (_noBox[source.id] ?? 0) + 1;
      return again.isEmpty ? found : again;
    }
    final at = await controller.currentUrl();
    if (at != null) await mem.learnLink(source, at, query);
    return again;
  }

  /// Tests: the page to return instead of looking for it.
  static Future<String?> Function(String store, String title)? fakePage;

  /// The product's own page at [store]: looked for in the store's search when
  /// it is one of the app's, else in Google. Null when none is surely it.
  Future<String?> findPage(String store, String title, int price) async {
    if (fakePage != null) return fakePage!(store, title);
    stopped = false;
    final mem = PriceMemory.instance;
    // A long name finds nothing in many shops.
    final short = titleWords(title).take(5).join(' ');
    for (final s in {...mem.sources, ...PriceSource.defaults}) {
      if (s.many || s.name != store) continue;
      final found = await _read(s, () => controller.loadRequest(Uri.parse(mem.linked(s).urlFor(short))));
      if (samePage(found, title, price) case final url?) return url;
      break;
    }
    if (stopped) return null;
    final words = Uri.encodeQueryComponent('$title $store');
    await _load(() => controller.loadRequest(Uri.parse('https://www.google.com/search?hl=ar&gl=sa&q=$words')));
    if (stopped) return null;
    try {
      const web = PriceSource('web', '', '');
      final links = offersFromJs(web, await _js(webLinksJs));
      return samePage(links.where((o) => siteOf(Uri.tryParse(o.url)?.host ?? '', store)), title, 0);
    } catch (_) {
      return null;
    }
  }

  /// A store looked at by hand (a city picked) gets another chance.
  static void retry(String sourceId) => _noBox.remove(sourceId);

  Future<bool> _type(String query) async {
    for (var i = 0; i < 3 && !stopped; i++) {
      try {
        final r = await _js(typeSearchJs(query));
        final n = num.tryParse('$r') ?? 0;
        if (n == 1) return true;
        if (n == 0) return false;
      } catch (_) {
        return false;
      }
      await Future<void>.delayed(const Duration(milliseconds: 900));
    }
    return false;
  }

  Future<void> _load(Future<void> Function() go) async {
    _page = Completer();
    try {
      await go().timeout(const Duration(seconds: 10));
    } catch (_) {
      return;
    }
    await _page!.future.timeout(const Duration(seconds: 12), onTimeout: () {});
    await Future<void>.delayed(const Duration(milliseconds: 1200));
  }

  /// Offers on the page [go] opens, or on the page open now after typing.
  Future<List<PriceOffer>> _read(PriceSource src, Future<void> Function()? go) async {
    if (go != null) {
      await _load(go);
    } else {
      await Future<void>.delayed(const Duration(milliseconds: 3500));
    }
    var best = <PriceOffer>[];
    var last = -1;
    for (var i = 0; i < 5 && !stopped; i++) {
      if (i > 0) await Future<void>.delayed(const Duration(milliseconds: 1500));
      if (stopped) break;
      try {
        final found = offersFromJs(src, await _js(priceExtractJs));
        if (found.length > best.length) best = found;
        if (found.isNotEmpty && found.length == last) break;
        last = found.length;
        if (i == 1) await controller.runJavaScript(scrollDownJs).timeout(const Duration(seconds: 4));
      } catch (_) {}
    }
    return best;
  }
}

enum HuntState { wait, run, done, fail }

class _Task {
  final PriceWant want;
  final PriceSource source;

  /// Only if the shop answers without opening its page.
  final bool light;

  /// The shop did not answer: its page is opened.
  final bool page;

  /// Which search of the product it belongs to.
  final int turn;
  const _Task(this.want, this.source, this.turn, {this.light = false, this.page = false});

  bool get quick => !page && PriceFetch.ids.contains(source.id);
}

/// Searches running for the whole app, so a search goes on while the person uses
/// other screens. Most shops are asked for their list of products without
/// opening a page, several at a time; the others are read from web pages in
/// [PriceRunnerHost], two at a time, because pages slow the phone.
class PriceRunner extends ChangeNotifier {
  PriceRunner._();
  static final instance = PriceRunner._();

  static const quickLanes = 5, pageLanes = 2;
  static const lanes = quickLanes + pageLanes;

  /// No page holds a search up longer than this.
  static Duration pageLimit = const Duration(seconds: 40);

  final hunters = List.generate(pageLanes, (_) => PriceHunter());

  /// Finds a product's page when its result has no link to it.
  final finder = PriceHunter();

  /// The pages laid out now, for [PriceRunnerHost].
  final pages = ValueNotifier<int>(0);

  void refresh() {
    pages.value++;
    _tell(now: true);
  }

  Timer? _later;

  /// Screens hear of news at most twice a second: drawing them again for every
  /// page read is what made the phone hang.
  void _tell({bool now = false}) {
    if (now || PriceHunter.fake != null) {
      _later?.cancel();
      _later = null;
      notifyListeners();
      return;
    }
    _later ??= Timer(const Duration(milliseconds: 600), () {
      _later = null;
      notifyListeners();
    });
  }

  /// Offers found earlier get the page found for them.
  void setPage(String key, PriceOffer offer, String url) {
    offers[key] = [
      for (final o in offers[key] ?? const <PriceOffer>[])
        identical(o, offer) ? PriceOffer(o.sourceId, o.store, o.title, o.price, url, image: o.image) : o,
    ];
    notifyListeners();
  }

  static const _service = MethodChannel('mali/search');
  bool _awake = false;

  /// Android stops an app soon after the person leaves it, unless it shows
  /// that it is working: a quiet notification with how far the search is.
  void _stayAwake() {
    if (PriceHunter.fake != null) return;
    final args = {
      'title': tr('أبحث عن الأسعار'),
      'text': basketKeys.isEmpty ? tr(current) : tr('تم $doneItems من ${basketKeys.length} صنف'),
    };
    final String call;
    if (!busy) {
      if (!_awake) return;
      _awake = false;
      call = 'stop';
    } else {
      call = _awake ? 'update' : 'start';
      _awake = true;
    }
    unawaited(_service.invokeMethod<Object?>(call, args).catchError((Object _) => null));
  }

  final _queue = <_Task>[];
  int _running = 0;

  /// Offers found this session for each product (key), and each store's state.
  final offers = <String, List<PriceOffer>>{};
  final status = <String, Map<String, HuntState>>{};
  final counts = <String, Map<String, int>>{};

  /// Products read on each store's page, fitting or not.
  final reads = <String, Map<String, int>>{};

  /// What was looked for in the last search of each product.
  final wants = <String, PriceWant>{};

  /// Products of the current basket search, and those where no store had the same brand and size.
  final basketKeys = <String>{};
  final review = <String>{};

  /// Stores to try next for a product of the list that the first ones did not have.
  List<PriceSource> _more = const [];
  bool _notify = false;
  String current = '';

  /// Products of the list whose search is over.
  final _over = <String>{};
  int get doneItems => _over.length;

  /// The space whose list was searched last.
  String spaceId = '';

  /// Says the basket search is over (a notification when the app is in the background).
  void Function(String title, String body)? onFinished;

  bool get busy => _running > 0 || _queue.isNotEmpty;
  bool busyFor(String key) => status[key]?.values.any((s) => s == HuntState.wait || s == HuntState.run) ?? false;

  /// How long a search of [items] products takes, roughly: an answer takes about
  /// 2 seconds, a page about 10.
  static int minutesFor(int items, List<PriceSource> sources) {
    final pages = sources.where((s) => !PriceFetch.ids.contains(s.id)).length;
    final quick = items * (sources.length - pages) * 2 / quickLanes;
    // Some products are not found at first, and are looked for on pages too.
    final slow = items * (pages == 0 ? 0.6 : pages) * 10 / pageLanes;
    return (max(quick, slow) / 60).ceil().clamp(1, 999);
  }

  /// Searches one product in [sources], dropping what was found for it before.
  void hunt(PriceWant want, List<PriceSource> sources, {bool light = false}) {
    _put(want, sources, light);
    _start();
  }

  void _put(PriceWant want, List<PriceSource> sources, bool light) {
    _queue.removeWhere((t) => t.want.key == want.key);
    final turn = _turn[want.key] = (_turn[want.key] ?? 0) + 1;
    wants[want.key] = want;
    offers[want.key] = [];
    counts[want.key] = {};
    reads[want.key] = {};
    foundAt.remove(want.key);
    status[want.key] = {for (final s in sources) s.id: HuntState.wait};
    _queue.addAll([for (final s in sources) _Task(want, s, turn, light: light)]);
  }

  final _turn = <String, int>{};

  /// When the offers shown were found, for those of an earlier day.
  final foundAt = <String, DateTime>{};

  /// Brings back what was found for a product the last time, so it is seen
  /// without a new search.
  Future<bool> recall(PriceWant want) async {
    if (offers[want.key] != null) return true;
    final had = await PriceMemory.instance.found(want.key);
    if (offers[want.key] != null) return true;
    if (had == null) return false;
    wants[want.key] = want;
    offers[want.key] = had.$2;
    foundAt[want.key] = had.$1;
    _tell(now: true);
    return true;
  }

  /// Searches every product, then tells when it is over.
  /// What is not found in [sources] is looked for in [more].
  void huntAll(List<PriceWant> wants, List<PriceSource> sources, {List<PriceSource> more = const []}) {
    _more = more;
    basketKeys.addAll(wants.map((w) => w.key));
    _over.removeAll(wants.map((w) => w.key));
    review.removeAll(wants.map((w) => w.key));
    _notify = true;
    PriceMemory.instance.hold();
    for (final w in wants) {
      var at = sources.where(w.searchedAt).toList();
      if (at.isEmpty) at = more.where(w.searchedAt).toList();
      _put(w, at, more.isNotEmpty);
      // Every shop that has it is turned off.
      if (at.isEmpty) {
        _over.add(w.key);
        review.add(w.key);
      }
    }
    _start();
  }

  void stop() {
    _queue.clear();
    for (final h in hunters) {
      h.stopped = true;
    }
    for (final m in status.values) {
      for (final e in m.entries.toList()) {
        if (e.value == HuntState.wait) m[e.key] = HuntState.fail;
      }
    }
    _notify = false;
    // What was found until now is kept.
    for (final key in offers.keys.toList()) {
      if (offers[key]!.isNotEmpty && !busyFor(key) && !_over.contains(key) && foundAt[key] == null) {
        unawaited(_finish(key, more: false));
      }
    }
    _tell(now: true);
  }

  void _start() {
    // Every page is made now: none can be once the app is off the screen.
    if (PriceHunter.fake == null &&
        !hunters.first.hasView &&
        (_more.isNotEmpty || _queue.any((t) => !t.quick || !t.light))) {
      for (final h in hunters) {
        h.controller;
      }
      pages.value++;
    }
    for (var i = 0; i < lanes; i++) {
      if (!_busyLane.contains(i) && _next(i) >= 0) unawaited(_work(i));
    }
    _stayAwake();
    _tell(now: true);
  }

  final _busyLane = <int>{};

  /// Searches under way now at each site.
  final _open = <String, int>{};

  /// The next task for lane [i]: the first lanes ask shops, the last open pages.
  int _next(int i) => _queue.indexWhere(
    // Not everything at one site at once: it may take that for a robot.
    (t) => t.quick == i < quickLanes && (_open[t.source.id] ?? 0) < (t.quick ? 3 : 1),
  );

  Future<List<PriceOffer>?> _ask(int i, _Task t) async {
    final w = t.want;
    final query = t.source.many ? w.wideQuery : (t.source.id == 'tamimi' ? w.latinQuery : w.query);
    if (PriceHunter.fake case final f?) {
      return f(t.source, query).timeout(pageLimit, onTimeout: () => const []);
    }
    if (t.quick) return PriceFetch.search(t.source, query);
    final at = i - quickLanes;
    final h = hunters[at]..stopped = false;
    try {
      return await h.run(t.source, query, fits: (o) => matchOf(w.open, o.title) != null).timeout(pageLimit);
    } on TimeoutException {
      hunters[at] = PriceHunter.after(h);
      return const [];
    } catch (_) {
      return const [];
    }
  }

  Future<void> _work(int i) async {
    _busyLane.add(i);
    _running++;
    for (var n = _next(i); n >= 0; n = _next(i)) {
      final t = _queue.removeAt(n);
      final site = t.source.id, key = t.want.key;
      _open[site] = (_open[site] ?? 0) + 1;
      status[key]?[site] = HuntState.run;
      current = '${t.want.name} · ${t.source.name}';
      _tell();
      var found = await _ask(i, t);
      _open[site] = _open[site]! - 1;
      // A newer search of the same product replaced this one.
      if (_turn[key] != t.turn) continue;
      if (found == null && !t.light) {
        // The shop has changed, or is busy: its page is opened as a person would.
        status[key]![site] = HuntState.wait;
        _queue.add(_Task(t.want, t.source, t.turn, page: true));
        _start();
        continue;
      }
      found ??= const [];
      final local = found.where((o) => t.want.kind != 'grocery' || !sellsFromAbroad(o.store)).toList();
      final fitting = local.where((o) => matchOf(t.want.open, o.title) != null).toList();
      final wanted = fitting.where((o) => !PriceMemory.instance.isBlocked(o.store)).length;
      // Named otherwise on a page of many shops: still shown, among the near ones.
      final shown = fitting.isEmpty && t.source.many ? local.take(20) : fitting;
      // The same offer read from two sites is shown once.
      final have = {for (final o in offers[key] ?? const <PriceOffer>[]) '${o.store}|${o.title}|${o.price}'};
      offers[key] = [...?offers[key], ...shown.where((o) => have.add('${o.store}|${o.title}|${o.price}'))];
      counts[key]?[site] = wanted;
      reads[key]?[site] = found.length;
      status[key]![site] = found.isEmpty ? HuntState.fail : HuntState.done;
      if (!busyFor(key)) await _finish(key);
      _stayAwake();
      _tell();
    }
    _running--;
    _busyLane.remove(i);
    if (_running > 0) return;
    if (_queue.isNotEmpty) return _start();
    PriceMemory.instance.release();
    // Pages left open would go on slowing the phone.
    for (final h in hunters) {
      h.close();
    }
    pages.value++;
    if (_notify && _over.isNotEmpty) {
      final n = basketKeys.length;
      onFinished?.call(
        'انتهت مقارنة أسعار القائمة',
        review.isEmpty ? 'وُجدت أسعار $n صنف' : '$n صنف، منها ${review.length} تحتاج اختيارك',
      );
    }
    _notify = false;
    basketKeys.clear();
    _over.clear();
    current = '';
    _stayAwake();
    _tell(now: true);
  }

  /// Every store has answered for a product: its best is kept, or other stores are tried.
  Future<void> _finish(String key, {bool more = true}) async {
    final want = wants[key];
    if (want == null) return;
    final mem = PriceMemory.instance;
    final all = offers[key] ?? const <PriceOffer>[];
    final kept = await mem.keep(want, all);
    final inList = basketKeys.contains(key);
    if (inList && kept == 0 && more) {
      final untried = _more
          .where(want.searchedAt)
          .where(
            (s) => status[key]?[s.id] == null || status[key]?[s.id] == HuntState.fail && PriceFetch.ids.contains(s.id),
          )
          .where((s) => _again.add('$key|${s.id}'))
          .toList();
      if (untried.isNotEmpty) {
        status[key]!.addAll({for (final s in untried) s.id: HuntState.wait});
        _queue.addAll([for (final s in untried) _Task(want, s, _turn[key] ?? 0)]);
        _start();
        return;
      }
    }
    _again.removeWhere((x) => x.startsWith('$key|'));
    await mem.setFound(want, all);
    if (!inList) return;
    if (kept == 0) review.add(key);
    _over.add(key);
    if (_over.length % 8 == 0) mem.flush();
  }

  /// Shops tried a second time for a product.
  final _again = <String>{};

  /// Searches one store again (after a city was picked on its page).
  void again(PriceWant want, PriceSource source) {
    final key = want.key;
    PriceHunter.retry(source.id);
    offers[key] = [...?offers[key]]..removeWhere((o) => o.sourceId == source.id);
    wants[key] ??= want;
    status.putIfAbsent(key, () => {})[source.id] = HuntState.wait;
    counts.putIfAbsent(key, () => {});
    reads.putIfAbsent(key, () => {});
    _queue.insert(0, _Task(want, source, _turn[key] ??= 0));
    _start();
  }

  /// Tests: forgets everything.
  @visibleForTesting
  void reset() {
    _queue.clear();
    offers.clear();
    wants.clear();
    status.clear();
    counts.clear();
    reads.clear();
    basketKeys.clear();
    review.clear();
    foundAt.clear();
    _over.clear();
    _again.clear();
    _more = const [];
    _notify = false;
  }
}

/// Keeps the search pages laid out under every screen, so they go on loading
/// whatever screen is open.
class PriceRunnerHost extends StatelessWidget {
  final Widget child;
  const PriceRunnerHost({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final r = PriceRunner.instance;
    // Not at every step of the search: only when a page is made or let go.
    return ListenableBuilder(
      listenable: r.pages,
      builder: (context, _) => Stack(
        children: [
          for (final h in [...r.hunters, r.finder])
            if (h.hasView)
              Positioned.fill(
                key: ObjectKey(h.controller),
                child: ExcludeSemantics(
                  child: IgnorePointer(child: WebViewWidget(controller: h.controller)),
                ),
              ),
          Positioned.fill(key: const ValueKey('app'), child: child),
        ],
      ),
    );
  }
}

/// One store's page on screen, to pick a city or pass a check; the store is
/// searched again when it closes.
class PriceStorePage extends StatefulWidget {
  final PriceWant want;
  final PriceSource source;
  const PriceStorePage({super.key, required this.want, required this.source});

  @override
  State<PriceStorePage> createState() => _PriceStorePageState();
}

class _PriceStorePageState extends State<PriceStorePage> {
  final _page = PriceHunter();

  @override
  void initState() {
    super.initState();
    _page.open(PriceMemory.instance.linked(widget.source).urlFor(widget.want.query));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.source.name),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('تم'))],
    ),
    body: Column(
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Text('اختر المدينة أو أكمل التحقق إن طُلب، ثم اضغط «تم» ليُعاد البحث في هذا المتجر.'),
        ),
        Expanded(child: WebViewWidget(controller: _page.controller)),
      ],
    ),
  );
}
