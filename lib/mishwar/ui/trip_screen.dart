import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../../i18n/widgets.dart';

import 'package:provider/provider.dart';

import '../../data/models.dart' show Account, AccountType;
import '../../state/app_state.dart';
import '../../state/prefs.dart' show NavTab, openTab;
import '../../ui/freelance_screen.dart' show forName;
import '../../ui/month_lock.dart' show mayTouchAt;
import '../../state/freelance.dart';
import '../../services/bank_inbox.dart';
import '../../util/error_log.dart';
import '../../util/format.dart';
import '../device.dart';
import '../finance.dart';
import '../geo.dart';
import '../messages.dart';
import '../english.dart';
import '../models.dart';
import '../../ui/caret_after_letter.dart';
import '../parser.dart' show ParsedOrder, afterNow, districtOfPlace, norm, normPhone, telNumber;
import '../smart.dart' show smartNeeded;
import '../store.dart';
import '../text.dart';
import 'history_screen.dart' show TripDetailScreen;
import 'report_screen.dart';
import 'measure_screen.dart';
import 'widgets.dart';
import '../../ui/unsaved_guard.dart';
import '../../ui/search_box.dart';

/// The order text being typed or shared in, kept across tabs.
class OrderDraft {
  static final message = TextEditingController();
  static final location = TextEditingController();

  /// The draft whose message was put back here: reading it again updates that
  /// draft instead of making a second one. Emptying the box forgets it.
  static String? draftId;
  static bool _watching = false;
  static void watch() {
    if (_watching) return;
    _watching = true;
    message.addListener(() {
      if (message.text.trim().isEmpty && location.text.trim().isEmpty) draftId = null;
    });
  }

  /// Puts shared text where it belongs: a place goes to the location.
  static void fill(String text) {
    if (placeOnly(text)) {
      setLocation(text);
    } else {
      message.text = text;
    }
  }

  /// The location box: only the link of «دبوس مثبت https://…» or of a
  /// place shared from Google Maps (its name and address dropped).
  static void setLocation(String text) {
    final url = findUrl(text);
    location.text = url.isNotEmpty && parseLoc(text) == null ? url : text.trim();
  }
}

/// A place and nothing else: a bare link or coordinates, or what Google Maps
/// shares (a place's name and address, then its link). An order with a link
/// inside it has more lines than that.
bool placeOnly(String text) {
  final url = findUrl(text);
  if (url.isEmpty && parseLoc(text) == null) return false;
  final rest = url.isEmpty ? text : text.replaceAll(url, '');
  if (rest.replaceAll(RegExp(r'[^ء-ي\d]'), '').length < 25) return true;
  final lines = rest.split('\n').where((l) => l.trim().isNotEmpty).length;
  return isMapsLink(url) && lines <= 3 && rest.trim().length < 160;
}

/// A link from Google Maps.
bool isMapsLink(String url) =>
    RegExp(r'maps\.app\.goo\.gl|goo\.gl/maps|google\.[a-z.]+/maps|maps\.google\.', caseSensitive: false).hasMatch(url);

/// A place's text as kept: only its link when it has one («دبوس مثبت
/// https://…» → the link), so editing it never loses the place.
String linkOnly(String v) {
  final u = findUrl(v);
  return u.isNotEmpty ? u : v.trim();
}

/// Where shared text went: into the page already open (nothing to open),
/// to an open trip's customer, or to a new order's fields.
enum SharedTo { here, trip, order }

/// Text shared into the app: a place while an order is being looked over or
/// added stays on that page; one for the open trip's customer who has none
/// yet goes straight there; anything else waits in the order fields.
SharedTo takeShared(BuildContext context, String text) {
  text = withoutChatStamps(text);
  final s = context.read<MishwarStore>();
  final t = s.active;
  final url = findUrl(text);
  final onlyLocation = placeOnly(text);
  // The order being checked takes the place first.
  final sheet = OrderReviewSheet.takePlace;
  if (onlyLocation && sheet != null) {
    sheet(url.isNotEmpty ? url : text.trim());
    return SharedTo.here;
  }
  // «إضافة مشوار» is open: it goes into its fields, without leaving it.
  if (sheet != null || TripScreen.adding > 0) {
    OrderDraft.fill(text);
    return SharedTo.here;
  }
  final waiting = t?.dests.where((d) => d.loc == null && d.locRaw.isEmpty).firstOrNull;
  if (onlyLocation && waiting != null) {
    waiting.locRaw = linkOnly(text);
    s.setDestLoc(waiting, parseLoc(text));
    if (waiting.loc == null && isShortLink(text)) {
      resolveShort(text).then((ll) {
        if (ll == null || !t!.dests.contains(waiting)) return;
        s.setDestLoc(waiting, ll);
        s.orderSpecs(t);
        s.save(now: true);
      });
    } else {
      s.orderSpecs(t!);
      s.save(now: true);
    }
    return SharedTo.trip;
  }
  OrderDraft.fill(text);
  // A new trip beside the open ones, else its page moves on to them.
  s.startNewTrip();
  return SharedTo.order;
}

/// Takes [text] and shows where it went: a new trip's page, or the open
/// trip's. A page already open that took it («إضافة مشوار», «هذا ما فهمته»)
/// stays.
void openShared(BuildContext context, String text) {
  final to = takeShared(context, text);
  if (to == SharedTo.here) return;
  Navigator.of(context).popUntil((r) => r.isFirst);
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => TripScreen(add: to == SharedTo.order)));
}

/// «المشاوير»: with [add], a new trip (or a draft to finish); otherwise the
/// open trips, one page each, swiped between, from «صحيح ابدأ المشوار» to
/// «انتهت الجلسة».
class TripScreen extends StatefulWidget {
  final bool add;
  const TripScreen({super.key, this.add = false});

  /// «إضافة مشوار» pages open now (a place shared then goes into them).
  static int adding = 0;

  @override
  State<TripScreen> createState() => _TripScreenState();
}

class _TripScreenState extends State<TripScreen> {
  final _scroll = ScrollController();
  PageController? _pages;
  bool _left = false;
  bool _arriving = false;

  @override
  void initState() {
    super.initState();
    _store = context.read<MishwarStore>();
    if (widget.add) TripScreen.adding++;
    // Trips and their money live in the personal space.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AppState>().toPersonalSpace();
    });
  }

  late final MishwarStore _store;

  @override
  void dispose() {
    if (widget.add) TripScreen.adding--;
    _store.flush();
    _scroll.dispose();
    _pages?.dispose();
    super.dispose();
  }

  void _toTop() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  /// The open trips: not arrived yet, or arrived with the session still going.
  List<Trip> _open(MishwarStore s) =>
      [...s.openTrips, ...s.finished.where((x) => x.inSession)]..sort((a, b) => a.createdAt.compareTo(b.createdAt));

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    if (widget.add) {
      // Started: on to the open trips, showing this one.
      if (s.active != null && !_left) {
        _left = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          // (Not a page already closed, still sliding away.)
          if (mounted && (ModalRoute.of(context)?.isActive ?? true)) {
            Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const TripScreen()));
          }
        });
      }
      return Scaffold(
        appBar: AppBar(title: const Text('إضافة مشوار')),
        body: ListView(controller: _scroll, padding: const EdgeInsets.only(top: 6, bottom: 32), children: _idle(s)),
      );
    }
    final open = _open(s);
    var at = open.indexWhere((x) => x.id == s.currentId);
    if (at < 0) {
      at = 0;
      if (open.isNotEmpty) {
        final id = open.first.id;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          // Not while leaving for «إضافة مشوار»: that would take it back here.
          if (mounted && (ModalRoute.of(context)?.isCurrent ?? true)) s.showTrip(id);
        });
      }
    }
    _pages ??= PageController(initialPage: at);
    return Scaffold(
      appBar: AppBar(title: const Text('المشاوير المفتوحة')),
      body: open.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('لا توجد مشاوير مفتوحة الآن.', textAlign: TextAlign.center),
              ),
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      spacing: 6,
                      children: [
                        for (var i = 0; i < open.length; i++)
                          ChoiceChip(
                            selected: i == at,
                            avatar: open[i].done ? const Icon(Icons.spa_outlined, size: 16) : null,
                            label: Text(
                              [
                                'مشوار ${open[i].no}',
                                if (open[i].specs.isNotEmpty) open[i].specs.map((p) => p.name).join('، '),
                              ].join(' · '),
                            ),
                            onSelected: (_) => _pages!.animateToPage(
                              i,
                              duration: const Duration(milliseconds: 250),
                              curve: Curves.easeOut,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: PageView(
                    controller: _pages,
                    onPageChanged: (i) {
                      final x = open[i];
                      s.showTrip(x.id);
                    },
                    children: [
                      for (final x in open)
                        ListView(
                          key: ValueKey('trip-${x.id}'),
                          padding: const EdgeInsets.only(top: 6, bottom: 32),
                          children: x.done ? [SessionCard(trip: x), GroupMessageCard(trip: x)] : _trip(s, x),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  List<Widget> _idle(MishwarStore s) {
    return [
      const MismatchBanner(),
      const DraftsCard(),
      const NewOrderCard(first: true),
      if (s.specialists.isEmpty)
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'ابدأ بإضافة المختصين ومواقعهم من زر الإعدادات أعلى الصفحة، حتى يتعرّف التطبيق على أسمائهم في الرسائل.',
            textAlign: TextAlign.center,
          ),
        ),
    ];
  }

  List<Widget> _trip(MishwarStore s, Trip t) {
    final app = context.watch<AppState>();
    final owed = app.freelanceOwed;
    final at = t.doneAt ?? DateTime.now();
    final weeklyCosts = app.tripCostsBefore(t, at);
    final weekBefore = s.weekBefore(t, TripMoney.weekOfMoment, at: at) - weeklyCosts;

    Future<void> saveArrival({bool keepSessionTimes = false}) async {
      if (_arriving) return;
      setState(() => _arriving = true);
      try {
        final saved = await arrive(context, t, keepSessionTimes: keepSessionTimes);
        if (!saved || !mounted) return;
        if (keepSessionTimes && !t.inSession) {
          Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => TripDetailScreen(tripId: t.id)));
        } else {
          _toTop();
        }
      } finally {
        if (mounted) setState(() => _arriving = false);
      }
    }

    // From «موقعي»: no start in the link, so Google Maps starts where the phone is
    // when the route is opened (not where it was when the order was set).
    final (url, missing) = s.route(t, from: t.startName.isEmpty || t.startName == 'موقعي' ? null : t.startLoc);
    final free = s.specialists.where((x) => x.available && !t.specs.any((y) => y.sid == x.id)).toList();
    final gold = const Color(0xFF9A5F06);
    return [
      if (t.doneAt != null) _ReopenedCard(trip: t),
      // Back to what was read, at the top (one button per customer).
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Wrap(
          spacing: 6,
          children: [
            for (var i = 0; i < t.dests.length; i++)
              TextButton.icon(
                onPressed: () => reviewOrder(context, s.orderOf(t, t.dests[i]), dest: (t, t.dests[i])),
                icon: const Icon(Icons.fact_check_outlined, size: 18),
                label: Text('رجوع إلى «هذا ما فهمته»${t.dests.length > 1 ? ' ${i + 1}' : ''}'),
              ),
          ],
        ),
      ),
      for (var i = 0; i < t.dests.length; i++)
        _ArrivalControls(key: ValueKey(t.dests[i].id), trip: t, dest: t.dests[i], index: i),
      Section(
        title: 'المسار',
        trailing: TextButton.icon(
          onPressed: () => _startSheet(s, t),
          icon: const Icon(Icons.my_location, size: 18),
          label: const Text('رتّب من…'),
        ),
        children: [
          _stop(null, t.startName.isEmpty || t.startName == 'موقعي' ? 'موقعك الحالي' : 'من ${t.startName}', null),
          if (t.specs.length > 1)
            Row(
              children: [
                Icon(
                  t.manualOrder ? Icons.pan_tool_outlined : Icons.auto_awesome,
                  size: 16,
                  color: Theme.of(context).colorScheme.outline,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    t.manualOrder ? 'رتّبتهم يدوياً' : 'مرتّبون تلقائياً لأقصر طريق، وبالأسهم تغيّر الترتيب',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                if (t.manualOrder)
                  TextButton(
                    onPressed: () {
                      s.orderSpecs(t, force: true);
                      s.save(now: true);
                      toast(context, 'رُتّبوا لأقصر طريق');
                    },
                    child: const Text('أفضل مسار'),
                  ),
              ],
            ),
          if (t.fromTrip.isNotEmpty && !t.dropsDone)
            for (final x in s.trip(t.fromTrip)?.specs ?? const <TripSpec>[])
              if (!t.specs.any((y) => y.sid == x.sid))
                _stop('↩', 'إرجاع ${x.name} لموقعه', null, color: const Color(0xFF5B6B7A)),
          for (var i = 0; i < t.specs.length; i++) ...[
            if (t.via != null && t.viaAt == i) _viaStop(s, t),
            _stop(
              '${i + 1}',
              t.specs[i].name,
              Wrap(
                spacing: 6,
                children: [
                  genderPill(t.specs[i].male),
                  if (t.specs[i].withMe)
                    const Pill('معك', Color(0xFF2E7D32))
                  else if (s.carried(t).contains(t.specs[i].sid))
                    const Pill('معك من المشوار السابق', Color(0xFF2E7D32))
                  else if (s.pickLoc(t.specs[i]) == null)
                    const Pill('بدون موقع', Color(0xFFB4371F)),
                  if (t.specs[i].from != null) const Pill('موقع آخر', Color(0xFF7A4BB8)),
                ],
              ),
              actions: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: t.specs[i].withMe ? 'ليس معي: أمرّ عليه' : 'معي: لا أمرّ عليه',
                  isSelected: t.specs[i].withMe,
                  onPressed: () {
                    final on = !t.specs[i].withMe;
                    unawaited(s.setWithMe(t, t.specs[i], on));
                    toast(context, on ? 'معك: حُذف موقعه من المسار' : 'رجع موقعه للمسار');
                  },
                  icon: const Icon(Icons.person_off_outlined, size: 18),
                  selectedIcon: const Icon(Icons.person_pin_circle, size: 18),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: tr('أعلى'),
                  onPressed: i == 0 ? null : () => _swap(s, t, i, i - 1),
                  icon: const Icon(Icons.arrow_upward, size: 18),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: tr('أسفل'),
                  onPressed: i == t.specs.length - 1 ? null : () => _swap(s, t, i, i + 1),
                  icon: const Icon(Icons.arrow_downward, size: 18),
                ),
              ],
              color: Theme.of(context).colorScheme.primary,
            ),
          ],
          if (t.via != null && t.viaAt >= t.specs.length) _viaStop(s, t),
          for (var i = 0; i < t.dests.length; i++)
            _stop(
              '${t.specs.length + i + 1}',
              'العميل${t.dests.length > 1 ? ' ${i + 1}' : ''}${s.districtName(t.dests[i]).isEmpty ? '' : ' — حي ${s.districtName(t.dests[i])}'}',
              locPill(t.dests[i].loc, t.dests[i].locRaw),
              color: gold,
            ),
          if (url.isNotEmpty)
            FilledButton.icon(
              onPressed: () => openRoute(url),
              icon: const Icon(Icons.map_outlined),
              label: const Text('افتح المسار في خرائط قوقل'),
            ),
          // A customer whose spot is only approximate: their link itself, as Maps opens it.
          for (final d in s.approxDests(t))
            OutlinedButton.icon(
              onPressed: () => openLink(findUrl(d.locRaw)),
              icon: const Icon(Icons.place_outlined),
              label: Text(
                '${url.isEmpty ? '' : 'ثم '}افتح موقع العميل${t.dests.length > 1 ? ' ${t.dests.indexOf(d) + 1}' : ''} من رابطه',
              ),
            ),
          if (missing.isNotEmpty) Text('بدون موقع: ${missing.join('، ')}', style: TextStyle(color: gold)),
          if (t.via == null)
            TextButton.icon(
              onPressed: () async {
                final x = await _askLink('نقطة مرور في الطريق', 'رابط المكان الذي تمر عليه');
                if (x == null) return;
                t
                  ..via = x.$2
                  ..viaRaw = x.$1;
                // Where it makes the drive shortest; the arrows move it by hand.
                t.viaAt = s.bestViaAt(t);
                s.save(now: true);
              },
              icon: const Icon(Icons.add_location_outlined, size: 18),
              label: const Text('أضف نقطة مرور في الطريق'),
            ),
        ],
      ),
      Section(
        title: 'المختصين (${t.specs.length})',
        children: [
          if (t.specs.isEmpty)
            Text(
              'لم يُذكر مختص في الرسالة: اختر بنفسك من القائمة.',
              style: TextStyle(color: gold, fontWeight: FontWeight.w600),
            ),
          if (t.specs.isNotEmpty && s.pickupSig(t).isEmpty)
            Text(
              'وقت المرور على كل مختص يُحسب وحده حين يُعرف موقع العميل ووقت الوصول.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          for (final sp in t.specs) _specTile(s, t, sp),
          if (free.isNotEmpty)
            OutlinedButton.icon(
              onPressed: () async {
                final id = await pickFrom(
                  context,
                  title: 'إضافة مختص',
                  items: [for (final x in free) (x.id, x.name, x.about)],
                );
                if (id != null) s.addAnotherSpec(t, id);
              },
              icon: const Icon(Icons.person_add_alt, size: 18),
              label: const Text('إضافة مختص'),
            ),
        ],
      ),
      for (var i = 0; i < t.dests.length; i++) DestCard(trip: t, dest: t.dests[i], index: i),
      const DraftsCard(),
      Section(
        title: 'الحساب',
        children: [
          if (t.anyCash) _row('كاش (استلمته أنت)', formatMoney(t.collected)),
          if (t.anyPrepaid) _row('تحويل (دُفع للعمل الحر)', formatMoney(t.transferred)),
          if (t.paidNow > 0) _row('للمختصين الآن', '− ${formatMoney(t.paidNow)}'),
          if (t.deferred > 0) _row('للمختصين على الحساب', formatMoney(t.deferred)),
          _row(
            'مندوب${t.dests.any((d) => d.blocks > 1) ? ' (مع الساعات)' : ''}${t.specs.length > 1 && t.rates.extraSpec > 0 ? ' (مع المختصين)' : ''}',
            '− ${formatMoney(t.fees)}',
          ),
          for (final f in s.sessionFees.where((f) => f.name.trim().isNotEmpty)) _chargeTile(s, t, f),
          const Divider(height: 1),
          _row('الجلسة', formatMoney(t.remaining - t.chargesTotal), bold: true, color: gold),
          _row('الإجمالي هذا الأسبوع', formatMoney(weekBefore + t.remaining - t.chargesTotal)),
          if (s.rates.bonus > 0 || t.rates.bonus > 0)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(
                'مبلغك الإضافي الثابت (${formatMoney(t.rates.bonus > 0 ? t.rates.bonus : s.rates.bonus)}) في هذا المشوار',
              ),
              subtitle: const Text('يُخصم مما تدين به للعمل الحر، ولا يُكتب في الرسالة.'),
              value: t.rates.bonus > 0,
              onChanged: (on) => s.setTripBonus(t, on),
            ),
          _row(
            TripMoney.isReopened(t)
                ? 'مستحق للعمل الحر الآن (مع تسجيله السابق)'
                : 'مستحق للعمل الحر الآن (قبل المشوار)',
            formatMoney(owed),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: _arriving ? null : () => saveArrival(keepSessionTimes: t.doneAt != null),
            icon: const Icon(Icons.check_circle_outline),
            label: Text(
              t.doneAt == null ? 'وصلت — جهّز رسالة المجموعة' : 'حفظ التعديلات',
              style: const TextStyle(fontSize: 16),
            ),
          ),
          if (t.reopenedFrom != null)
            OutlinedButton(
              onPressed: _arriving
                  ? null
                  : () async {
                      if (t.editChanged &&
                          !await confirm(
                            context,
                            'خروج بدون حفظ؟',
                            'ستُلغى التعديلات التي أجريتها، ويرجع المشوار كما كان.',
                            yes: 'خروج بدون حفظ',
                          )) {
                        return;
                      }
                      final old = await s.cancelEdit(t);
                      if (old == null || !mounted) return;
                      if (!old.inSession) {
                        Navigator.of(context)
                            .pushReplacement(MaterialPageRoute(builder: (_) => TripDetailScreen(tripId: old.id)));
                      }
                    },
              child: const Text('خروج بدون تعديل'),
            ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            onPressed: () async {
              if (await confirm(
                context,
                t.doneAt == null ? 'إلغاء المشوار؟' : 'حذف وإلغاء المشوار؟',
                t.doneAt == null
                    ? 'سيُحذف المشوار وكل بياناته.'
                    : 'سيُحذف المشوار وما سُجّل له في العمل الحر. لا يمكن التراجع.',
                yes: t.doneAt == null ? 'إلغاء المشوار' : 'حذف وإلغاء',
                danger: true,
              )) {
                if (TripMoney.isReopened(t)) {
                  if (!mounted || !await mayTouchTrip(context, t)) return;
                  await app.unrecordTrip(t);
                }
                await s.deleteTrip(t);
              }
            },
            child: Text(t.doneAt == null ? 'إلغاء المشوار' : 'حذف وإلغاء المشوار'),
          ),
        ],
      ),
    ];
  }

  /// Google Maps from this specialist, past those after them, to the customer
  /// (Maps shows the time with traffic, to compare).
  String _legUrl(MishwarStore s, Trip t, TripSpec sp) {
    final i = t.specs.indexOf(sp);
    final from = s.pickLoc(sp);
    final dest = t.dests.where((x) => x.loc != null).firstOrNull;
    final to = dest?.loc;
    if (from == null || to == null) return '';
    if (s.byLink(dest!)) return s.destUrl(dest);
    return routeUrl([for (var k = i + 1; k < t.specs.length; k++) ?s.pickLoc(t.specs[k]), to], origin: from);
  }

  /// The stop on the way, moved up or down among the specialists.
  Widget _viaStop(MishwarStore s, Trip t) => _stop(
    '•',
    'نقطة مرور',
    Text(t.viaRaw, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
    actions: [
      IconButton(
        visualDensity: VisualDensity.compact,
        tooltip: tr('نقطة المرور أبكر'),
        onPressed: t.viaAt == 0
            ? null
            : () {
                t.viaAt--;
                s.save(now: true);
              },
        icon: const Icon(Icons.arrow_upward, size: 18),
      ),
      IconButton(
        visualDensity: VisualDensity.compact,
        tooltip: tr('نقطة المرور أبعد'),
        onPressed: t.viaAt >= t.specs.length
            ? null
            : () {
                t.viaAt++;
                s.save(now: true);
              },
        icon: const Icon(Icons.arrow_downward, size: 18),
      ),
      IconButton(
        visualDensity: VisualDensity.compact,
        tooltip: tr('احذف نقطة المرور'),
        onPressed: () {
          t
            ..via = null
            ..viaRaw = '';
          s.save(now: true);
        },
        icon: const Icon(Icons.close, size: 18),
      ),
    ],
    color: const Color(0xFF7A4BB8),
  );

  /// A pasted place: its text and where it is (a short link is opened to find out).
  Future<(String, LatLng)?> _askLink(String title, String label) async {
    final c = TextEditingController();
    final raw = await showFormDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(
            labelText: label,
            suffixIcon: IconButton(
              tooltip: tr('لصق'),
              icon: const Icon(Icons.content_paste),
              onPressed: () async => c.text = await pasteText(),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('تم')),
        ],
      ),
    );
    if (raw == null || raw.isEmpty) return null;
    var ll = parseLoc(raw);
    if (ll == null && isShortLink(raw)) {
      if (mounted) toast(context, 'أفتح الرابط لأعرف مكانه…');
      ll = await resolveShort(raw);
    }
    if (ll == null) {
      if (mounted) toast(context, 'لم أجد مكاناً في هذا الرابط');
      return null;
    }
    return (raw, ll);
  }

  /// Where the trip sets off from: here, the previous trip's customer, a saved place, or a link.
  Future<void> _startSheet(MishwarStore s, Trip t) async {
    final prev = s.previousTrip(t);
    final prevLoc = prev?.dests.where((d) => d.loc != null).lastOrNull?.loc;
    final drop = prev == null ? null : s.lastDrop(t, prev);
    final pick = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('رتّب مسار المشوار', style: Theme.of(c).textTheme.titleMedium),
            ),
            ListTile(
              leading: const Icon(Icons.my_location),
              title: const Text('موقعي الحالي'),
              onTap: () => Navigator.pop(c, 'here'),
            ),
            if (prev != null && prevLoc != null)
              ListTile(
                leading: const Icon(Icons.history),
                title: Text('موقع المشوار السابق (مشوار ${prev.no})'),
                subtitle: Text(prev.dests.map(s.districtName).where((e) => e.isNotEmpty).join('، ')),
                onTap: () => Navigator.pop(c, 'prev'),
              ),
            if (prev != null && drop != null)
              ListTile(
                leading: const Icon(Icons.u_turn_left),
                title: Text('بعد إرجاع ${drop.$1.name} (آخر من يرجع من مشوار ${prev.no})'),
                subtitle: const Text('من لا عمل له الآن يُرجع قبل هذا المشوار'),
                onTap: () => Navigator.pop(c, 'drop'),
              ),
            for (final x in s.places)
              if (x.loc != null)
                ListTile(
                  leading: const Icon(Icons.place_outlined),
                  title: Text(x.name.isEmpty ? 'موقع محفوظ' : x.name),
                  onTap: () => Navigator.pop(c, 'place:${x.id}'),
                ),
            ListTile(
              leading: const Icon(Icons.link),
              title: const Text('من رابط موقع ألصقه'),
              onTap: () => Navigator.pop(c, 'link'),
            ),
            if (s.places.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text(
                  'تقدر تحفظ مواقع تنطلق منها (البيت، المكتب) من إعدادات العمل الحر.',
                  style: Theme.of(c).textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
    if (pick == null || !mounted) return;
    if (pick == 'here') {
      toast(context, 'جاري تحديد موقعك…');
      final here = await currentLocation();
      if (!mounted) return;
      if (here == null) {
        s.orderSpecs(t);
        s.save(now: true);
        return toast(context, 'تعذّر تحديد موقعك. رُتّب المختصون حسب قربهم من العميل.');
      }
      s.startFrom(t, here, 'موقعي');
      return toast(context, 'رُتّب المختصون من موقعك الحالي');
    }
    if (pick == 'prev') {
      s.startFrom(t, prevLoc!, 'المشوار ${prev!.no}', fromTrip: prev.id);
      final withMe = s.carried(t).length, home = s.dropsFirst(t).length;
      return toast(
        context,
        [
          'رُتّب من موقع المشوار ${prev.no}',
          if (withMe > 0) '$withMe معك من قبل',
          if (home > 0) 'ترجع $home لموقعه أولاً',
        ].join(' · '),
      );
    }
    if (pick == 'drop') {
      s.startFrom(t, drop!.$2, 'موقع ${drop.$1.name}', fromTrip: prev!.id, dropsDone: true);
      final withMe = s.carried(t).length;
      return toast(context, ['رُتّب من موقع ${drop.$1.name}', if (withMe > 0) '$withMe معك من قبل'].join(' · '));
    }
    if (pick.startsWith('place:')) {
      final x = s.places.firstWhere((p) => p.id == pick.substring(6));
      s.startFrom(t, x.loc!, x.name.isEmpty ? 'موقع محفوظ' : x.name);
      return toast(context, 'رُتّب المختصون من ${x.name}');
    }
    final x = await _askLink('رتّب من موقع', 'رابط الموقع الذي تنطلق منه');
    if (x == null || !mounted) return;
    s.startFrom(t, x.$2, 'الرابط');
    toast(context, 'رُتّب المختصون من الرابط');
  }

  void _swap(MishwarStore s, Trip t, int a, int b) => s.swapSpecs(t, a, b);

  Widget _stop(String? n, String title, Widget? sub, {List<Widget> actions = const [], Color? color}) {
    final c = color ?? Theme.of(context).colorScheme.outline;
    return Row(
      children: [
        CircleAvatar(
          radius: 13,
          backgroundColor: c.withValues(alpha: 0.15),
          child: Text(
            n ?? '●',
            style: TextStyle(fontSize: 12, color: c, fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title), ?sub]),
        ),
        ...actions,
      ],
    );
  }

  /// A session fee: ticked with its usual amount, open to change, and the account it was paid from.
  Widget _chargeTile(MishwarStore s, Trip t, SessionFee f) {
    final c = t.charges.where((c) => c.feeId == f.id).firstOrNull;
    final accounts = context.read<AppState>().accounts;
    return Column(
      children: [
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          value: c != null,
          title: Text(f.name),
          subtitle: c == null ? Text('المعتاد ${formatMoney(f.amount)}') : null,
          onChanged: (v) => s.toggleCharge(t, f, v == true),
        ),
        if (c != null)
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: MoneyField(
                  key: ValueKey('charge-${t.id}-${f.id}'),
                  halalas: c.amount,
                  label: 'المبلغ',
                  onChanged: (v) {
                    c.amount = v;
                    s.save();
                  },
                ),
              ),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: accounts.any((a) => a.id == c.accountId) ? c.accountId : null,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'صُرفت من حساب'),
                  items: [for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
                  onChanged: (v) {
                    c.accountId = v ?? '';
                    s.save(now: true);
                  },
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _specTile(MishwarStore s, Trip t, TripSpec sp) {
    final dial = s.specialist(sp.sid)?.dialNumber ?? '';
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.5), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sp.name,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      [
                        sp.male ? 'رجل' : 'امرأة',
                        if ((s.specialist(sp.sid)?.nationality ?? '').trim().isNotEmpty)
                          s.specialist(sp.sid)!.nationality.trim(),
                      ].join(' · '),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () async {
                  final free = s.specialists.where((x) => x.available && !t.specs.any((y) => y.sid == x.id)).toList();
                  if (free.isEmpty) return toast(context, 'لا يوجد مختص متاح غير المختارين');
                  final id = await pickFrom(
                    context,
                    title: 'بدل ${sp.name}',
                    items: [for (final x in free) (x.id, x.name, x.about)],
                  );
                  if (id != null) s.replaceSpecInTrip(t, sp, id);
                },
                child: const Text('تغيير'),
              ),
              TextButton(onPressed: () => s.removeSpecFromTrip(t, sp), child: const Text('إزالة')),
            ],
          ),
          Row(
            children: [
              Icon(Icons.place_outlined, size: 18, color: Theme.of(context).colorScheme.outline),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  sp.from == null ? 'من موقعه المعتاد' : 'من موقع آخر هذه المرة',
                  style: TextStyle(
                    fontWeight: sp.from == null ? null : FontWeight.w600,
                    color: sp.from == null ? null : const Color(0xFF7A4BB8),
                  ),
                ),
              ),
              TextButton(onPressed: () => _placeSheet(s, t, sp), child: const Text('موقع آخر؟')),
            ],
          ),
          if (sp.from != null)
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: false, label: Text('أرجعه لنفس المكان')),
                ButtonSegment(value: true, label: Text('لموقعه المعتاد')),
              ],
              selected: {sp.backUsual},
              onSelectionChanged: (v) {
                sp.backUsual = v.first;
                s.save(now: true);
              },
            ),
          Row(
            children: [
              Icon(Icons.schedule, size: 18, color: Theme.of(context).colorScheme.outline),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  s.carried(t).contains(sp.sid)
                      ? 'معك، لا تمرّ عليه'
                      : sp.pickup == null
                      ? 'وقت المرور: لم يُحسب'
                      : 'أمرّ عليه: ${clockText(sp.pickup!)}',
                  style: TextStyle(fontWeight: sp.pickup == null ? null : FontWeight.w600),
                ),
              ),
              if (_legUrl(s, t, sp).isNotEmpty)
                IconButton(
                  tooltip: tr('طريقه للعميل في قوقل ماب'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => openLink(_legUrl(s, t, sp)),
                  icon: const Icon(Icons.map_outlined, size: 20),
                ),
              if (sp.pickup != null) ...[
                IconButton(
                  tooltip: tr('أبكر 5 دقائق'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => s.shiftPickup(sp, -5),
                  icon: const Icon(Icons.remove_circle_outline, size: 20),
                ),
                IconButton(
                  tooltip: tr('أبعد 5 دقائق'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => s.shiftPickup(sp, 5),
                  icon: const Icon(Icons.add_circle_outline, size: 20),
                ),
              ],
            ],
          ),
          if (t.dests.any((d) => d.jobs.isNotEmpty) && !t.dests.any((d) => d.jobs.any((j) => j.sids.contains(sp.sid))))
            Text(
              'لم تُحدَّد له خدمة بعد: اختره في خدمات العميل بالأسفل.',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              WhatsAppButton(
                label: 'رسالة الخدمة',
                onPressed: () {
                  final phone = normPhone(s.specialist(sp.sid)?.phone ?? '');
                  if (sp.pickup == null) toast(context, 'لم يُحسب وقت المرور بعد، فلن يُذكر في الرسالة');
                  openLink(whatsappUrl(phone, s.specialistMsg(t, sp)));
                },
              ),
              IconButton.filledTonal(
                tooltip: tr('اتصل بالمختص'),
                icon: const Icon(Icons.call_outlined),
                onPressed: dial.isEmpty ? null : () => openLink('tel:${telNumber(dial)}'),
              ),
              WhatsAppButton(
                label: 'رسالة الوصول',
                onPressed: () {
                  final phone = normPhone(s.specialist(sp.sid)?.phone ?? '');
                  openLink(whatsappUrl(phone, s.approachMsg(sp)));
                },
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              SizedBox(
                width: 110,
                child: MoneyField(
                  key: ValueKey('amt-${t.id}-${sp.sid}'),
                  halalas: sp.amount,
                  label: 'مبلغه',
                  onChanged: (v) {
                    sp.amount = v;
                    s.save();
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: true, label: Text('يستلم الآن')),
                    ButtonSegment(value: false, label: Text('على الحساب')),
                  ],
                  selected: {sp.paidNow},
                  onSelectionChanged: (v) {
                    sp.paidNow = v.first;
                    s.save(now: true);
                  },
                ),
              ),
            ],
          ),
          if (!sp.paidNow && sp.nowPart > 0)
            Text(
              'منه ${formatMoney(sp.nowPart)} كاش الآن، والباقي ${formatMoney(sp.laterPart)} على الحساب',
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
    );
  }

  /// Where [sp] is this time: their usual place, a recent other one, or a new pasted link.
  Future<void> _placeSheet(MishwarStore s, Trip t, TripSpec sp) async {
    final x = s.specialist(sp.sid);
    if (x == null) return;
    final link = TextEditingController();
    final picked = await showFormSheet<Object>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(c).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('أين ${x.name} هذه المرة؟', style: Theme.of(c).textTheme.titleMedium),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(sp.from == null ? Icons.radio_button_checked : Icons.radio_button_off),
              title: const Text('موقعه المعتاد'),
              subtitle: x.loc == null ? const Text('لم يُحفظ له موقع') : null,
              onTap: () => Navigator.pop(c, 'usual'),
            ),
            for (final o in x.otherLocs)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(sp.from == o.loc ? Icons.radio_button_checked : Icons.radio_button_off),
                title: const Text('موقع سابق'),
                subtitle: Text(
                  o.raw.isEmpty ? o.loc.text : o.raw,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textDirection: TextDirection.ltr,
                ),
                onTap: () => Navigator.pop(c, o),
              ),
            const SizedBox(height: 8),
            TextField(
              controller: link,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(labelText: 'رابط الموقع الجديد', isDense: true),
            ),
            const SizedBox(height: 8),
            FilledButton(onPressed: () => Navigator.pop(c, link.text.trim()), child: const Text('استخدم هذا الرابط')),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    if (picked == 'usual') return s.setSpecPlace(sp, null);
    if (picked is OtherPlace) return s.setSpecPlace(sp, picked);
    final raw = '$picked';
    if (raw.isEmpty) return;
    var loc = parseLoc(raw);
    if (loc == null && isShortLink(raw)) loc = await resolveShort(raw);
    if (!mounted) return;
    if (loc == null) return toast(context, 'لم أجد إحداثيات في الرابط');
    s.setSpecPlace(sp, OtherPlace(raw, loc));
    toast(context, 'سأمرّ على ${x.name} من الموقع الجديد. احسب وقت المرور من جديد.');
  }

  Widget _row(String a, String b, {bool bold = false, Color? color}) {
    final st = TextStyle(fontWeight: bold ? FontWeight.w700 : null, color: color, fontSize: bold ? 16 : null);
    return Row(
      children: [
        Expanded(child: Text(a, style: st)),
        Text(b, style: st, textDirection: TextDirection.ltr),
      ],
    );
  }
}

/// Paste an order message and its location; starts a trip or adds a customer.
class NewOrderCard extends StatelessWidget {
  final bool first;
  const NewOrderCard({super.key, required this.first});

  @override
  Widget build(BuildContext context) {
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CaretAfterLetter(
          child: TextField(
            controller: OrderDraft.message,
            inputFormatters: [noChatStamps],
            minLines: 4,
            maxLines: 10,
            decoration: const InputDecoration(labelText: 'رسالة الطلب', hintText: 'الصق رسالة الطلب هنا كما وصلتك'),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: OrderDraft.location,
          inputFormatters: [noChatStamps],
          textDirection: TextDirection.ltr,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(
            labelText: 'موقع العميل (رابط قوقل ماب أو لوكيشن واتساب)',
            isDense: true,
            suffixIcon: IconButton(
              tooltip: tr('الصق الموقع'),
              icon: const Icon(Icons.content_paste, size: 18),
              onPressed: () async {
                final x = await pasteText();
                if (x.isNotEmpty) OrderDraft.setLocation(x);
              },
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: FilledButton(
                onPressed: () => _read(context),
                child: Text(first ? 'اقرأ الطلب وابدأ' : 'أضف الوجهة'),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: () async {
                final x = await pasteText();
                if (x.isNotEmpty) OrderDraft.message.text = x;
              },
              icon: const Icon(Icons.content_paste, size: 18),
              label: const Text('لصق'),
            ),
            // One press empties the message and the location together.
            ListenableBuilder(
              listenable: Listenable.merge([OrderDraft.message, OrderDraft.location]),
              builder: (_, _) => OrderDraft.message.text.isEmpty && OrderDraft.location.text.isEmpty
                  ? const SizedBox.shrink()
                  : IconButton(
                      tooltip: tr('امسح الرسالة والموقع'),
                      onPressed: () {
                        OrderDraft.message.clear();
                        OrderDraft.location.clear();
                      },
                      icon: const Icon(Icons.close),
                    ),
            ),
          ],
        ),
      ],
    );
    if (!first) return Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 14), child: body);
    return Section(title: 'مشوار جديد', children: [body]);
  }

  Future<void> _read(BuildContext context) async {
    final m = withoutChatStamps(OrderDraft.message.text).trim(), l = OrderDraft.location.text.trim();
    if (m.isEmpty && l.isEmpty) {
      toast(context, 'الصق رسالة الطلب أولاً');
      return;
    }
    final s = context.read<MishwarStore>();
    final read = s.parse(m, l)
      ..raw = m
      ..rawLoc = l;
    // The model on the phone fills what the rules missed.
    if (s.smartModel.isNotEmpty && m.isNotEmpty && smartNeeded(read)) {
      final got = await _understand(context, s, read, m);
      if (!context.mounted) return;
      if (got != null && got.isNotEmpty) toast(context, 'فهم النموذج: ${got.join('، ')}');
    }
    if (!context.mounted) return;
    // Show what was read so a mistake is put right before it is used.
    final what = await reviewOrder(context, read, draftId: OrderDraft.draftId, quiet: true);
    // Used (started or kept as a draft): the fields empty for the next order.
    if (what == null) return;
    OrderDraft.draftId = null;
    OrderDraft.message.clear();
    OrderDraft.location.clear();
  }
}

/// Runs the model with a «أفهم الرسالة…» notice; null when it failed or took too long.
Future<List<String>?> _understand(BuildContext context, MishwarStore s, ParsedOrder p, String text) async {
  final nav = Navigator.of(context);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(
      content: Row(
        children: [
          SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
          SizedBox(width: 16),
          Expanded(child: Text('أفهم الرسالة…')),
        ],
      ),
    ),
  );
  List<String>? got;
  try {
    got = await s.smartFill(p, text).timeout(const Duration(seconds: 45));
  } catch (e, st) {
    logError('smart', e, st);
  }
  nav.pop();
  return got;
}

/// Shows what was read from an order. «صحيح» adds it to the trip, «مسودة»
/// keeps it for later. Returns 'go', 'draft' or null (back).
/// One service shown in the boxes of several goes back to the simple fields
/// (kept as a service line only when counted another way or for more people).
void flattenJobs(ParsedOrder p) {
  if (p.jobs.length != 1) return;
  final j = p.jobs.single;
  p
    ..services = j.name.trim()
    ..serviceIds = [...j.serviceIds]
    ..hours = j.hours;
  if (j.per.isEmpty && j.people == 1) {
    p.jobs = [];
  } else {
    j.sids = [...p.specIds];
  }
}

Future<String?> reviewOrder(
  BuildContext context,
  ParsedOrder p, {
  String? draftId,
  bool quiet = false,
  (Trip, Dest)? dest,
}) async {
  final s = context.read<MishwarStore>();
  final before = ParsedOrder.fromJson(p.toJson());
  final what = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    // A pull down while scrolling or a tap beside it closed it (back to the message):
    // it closes only by its buttons.
    enableDrag: false,
    isDismissible: false,
    builder: (_) => ChangeNotifierProvider.value(
      value: s,
      child: OrderReviewSheet(order: p, first: s.active == null, again: dest != null),
    ),
  );
  flattenJobs(p);
  // Back to the message, kept first as a draft: reading it again updates that draft.
  if (what == 'draft-back') {
    OrderDraft.draftId = await s.saveDraft(p, id: draftId);
    if (context.mounted) toast(context, 'حُفظ كمسودة، والرسالة في خانة الطلب');
    return null;
  }
  if (what == null && draftId != null && !quiet && (p.raw.isNotEmpty || p.rawLoc.isNotEmpty)) {
    // Back from a draft: its message as it was pasted, to read again or fix
    // (still the same draft: reading it again updates it).
    OrderDraft.watch();
    OrderDraft.message.text = p.raw;
    OrderDraft.location.text = p.rawLoc;
    OrderDraft.draftId = draftId;
    if (context.mounted) toast(context, 'رجعت رسالة المسودة إلى خانة الطلب');
  }
  // «بعد ساعة» becomes the clock time it means.
  if (what != null) p.time = afterNow(p.time, DateTime.now()) ?? p.time;
  if (what != null) {
    // Each correction teaches the reading (another name of a district, a specialist, a service).
    final learnt = s.learn(before, p);
    if (learnt.isNotEmpty && context.mounted) toast(context, 'تعلّمت: ${learnt.join('، ')}');
  }
  if (dest != null) {
    final (t, d) = dest;
    if (what == 'go') {
      await s.applyOrder(t, d, p);
    } else if (what == 'draft') {
      // Back to the drafts: off the trip (and the trip goes when it had only this one).
      await s.saveDraft(p);
      t.dests.remove(d);
      if (t.dests.isEmpty) {
        await s.deleteTrip(t);
      } else {
        await s.save(now: true);
      }
      if (context.mounted) toast(context, 'حُفظ الطلب في المسودات');
    }
    return what;
  }
  if (what == 'draft') {
    await s.saveDraft(p, id: draftId);
    if (context.mounted) toast(context, 'حُفظ الطلب في المسودات');
  } else if (what == 'go') {
    if (draftId != null) await s.removeDraft(draftId);
    final (_, d) = await s.addParsed(p);
    if (context.mounted && p.specIds.isEmpty) toast(context, 'لم تختر مختصاً بعد: اختره من قسم المختصين');
    if (d.loc == null && isShortLink(d.locRaw)) {
      final ll = await resolveShort(d.locRaw);
      final t = s.active;
      if (ll != null && t != null && t.dests.contains(d)) {
        s.setDestLoc(d, ll);
        s.orderSpecs(t);
        await s.save(now: true);
      }
    }
  }
  return what;
}

/// Orders kept to be finished later.
class DraftsCard extends StatelessWidget {
  const DraftsCard({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    if (s.drafts.isEmpty) return const SizedBox.shrink();
    return Section(
      title: 'المسودات (${s.drafts.length})',
      children: [
        for (final x in s.drafts)
          Container(
            padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        [
                          if (x.order.services.isNotEmpty) x.order.services,
                          if (x.order.time.isNotEmpty) x.order.time,
                        ].join(' · ').ifEmpty('طلب بدون تفاصيل'),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        [
                          if (x.order.specIds.isEmpty)
                            'المختص لم يُحدَّد'
                          else
                            x.order.specIds
                                .map((id) => s.specialist(id)?.name ?? '')
                                .where((e) => e.isNotEmpty)
                                .join('، '),
                          if (s.district(x.order.districtId) != null) 'حي ${s.district(x.order.districtId)!.name}',
                        ].join(' · '),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                FilledButton.tonal(
                  onPressed: () => reviewOrder(context, x.order, draftId: x.id),
                  child: const Text('أكمل'),
                ),
                IconButton(
                  tooltip: tr('حذف المسودة'),
                  onPressed: () async {
                    if (await confirm(context, 'حذف المسودة؟', 'سيُحذف هذا الطلب المحفوظ.', yes: 'حذف', danger: true)) {
                      await s.removeDraft(x.id);
                    }
                  },
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

class _ArrivalControls extends StatefulWidget {
  const _ArrivalControls({super.key, required this.trip, required this.dest, required this.index});

  final Trip trip;
  final Dest dest;
  final int index;

  @override
  State<_ArrivalControls> createState() => _ArrivalControlsState();
}

class _ArrivalControlsState extends State<_ArrivalControls> {
  bool _timing = false;

  /// The arrival time +/- move from.
  DateTime? _base(Dest d) => d.eta ?? parseClock(d.time, DateTime.now());

  /// From here, past the specialists, to this customer; rounded up to 5 minutes.
  Future<void> _timeFromRoute(MishwarStore s, Trip t, Dest d) async {
    if (d.loc == null) return toast(context, 'حدّد موقع العميل أولاً');
    setState(() => _timing = true);
    final here = await currentLocation();
    final pts = s.drivePoints(t, d, here);
    final min = await driveMinutes(pts, googleKey: s.mapsKey);
    if (!mounted || !t.dests.contains(d) || t.done) return;
    setState(() => _timing = false);
    if (min == null) return toast(context, 'تعذّر حساب مدة الطريق. اكتب الوقت بنفسك.');
    s.setEta(d, DateTime.now().add(Duration(minutes: roundUp5(min))));
    toast(
      context,
      'الطريق ${roundUp5(min)} دقيقة${here == null ? ' (من أول مختص، لم يُحدَّد موقعك)' : ''}${s.mapsKey.isEmpty ? ' · بدون حساب الزحام' : ''}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    final t = widget.trip, d = widget.dest;
    final k = 'd-${d.id}';
    return Section(
      title: t.dests.length > 1 ? 'موعد الوصول للعميل ${widget.index + 1}' : 'موعد الوصول',
      children: [
        Row(
          children: [
            Expanded(
              child: InkWell(
                key: ValueKey('$k-time'),
                borderRadius: BorderRadius.circular(8),
                onTap: () async {
                  final at = await pickClock(context, d.eta ?? parseClock(d.time, DateTime.now()));
                  if (at != null) s.setEta(d, at);
                },
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'وقت الوصول',
                    isDense: true,
                    suffixIcon: Icon(Icons.schedule, size: 20),
                  ),
                  child: Text(d.time.isEmpty ? 'اضغط لتختار الوقت' : d.time),
                ),
              ),
            ),
            IconButton(
              tooltip: tr('أبكر 5 دقائق'),
              visualDensity: VisualDensity.compact,
              onPressed: _base(d) == null ? null : () => s.setEta(d, _base(d)!.subtract(const Duration(minutes: 5))),
              icon: const Icon(Icons.remove_circle_outline),
            ),
            IconButton(
              tooltip: tr('أبعد 5 دقائق'),
              visualDensity: VisualDensity.compact,
              onPressed: _base(d) == null ? null : () => s.setEta(d, _base(d)!.add(const Duration(minutes: 5))),
              icon: const Icon(Icons.add_circle_outline),
            ),
          ],
        ),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
          onPressed: _timing ? null : () => _timeFromRoute(s, t, d),
          icon: _timing
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.route_outlined, size: 18),
          label: const Text('احسب الوصول من الطريق'),
        ),
        if (d.byRoute && d.eta == null)
          Text(
            'الرسالة تقول إن الوقت حسب الطريق: اضغط «من الطريق» قبل إرسال رسالة الموعد.',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }
}

/// One customer of the trip: every field can be corrected.
class DestCard extends StatefulWidget {
  final Trip trip;
  final Dest dest;
  final int index;
  const DestCard({super.key, required this.trip, required this.dest, required this.index});

  @override
  State<DestCard> createState() => _DestCardState();
}

class _DestCardState extends State<DestCard> {
  bool _busy = false;

  static String _hoursText(double h) => h == h.roundToDouble() ? '${h.toInt()}' : '$h';
  String _distIgnored = '';

  Widget? _mismatch(MishwarStore s, Dest d) {
    final loc = d.loc;
    final at = d.loc == null
        ? null
        : districtOfPlace(d.loc!, expandedLinks[findUrl(d.locRaw)] ?? d.locRaw, s.districts);
    final chosen = s.district(d.districtId);
    if (at == null || chosen == null || at.id == chosen.id || _distIgnored == '${at.id}>${chosen.id}') return null;
    // Inside the chosen one too (two borders overlap there): nothing wrong.
    if (_inside(loc, chosen)) return null;
    return DistrictMismatch(
      link: at.name,
      chosen: chosen.name,
      onFix: () {
        d.districtId = at.id;
        d.fee = s.districtPrice(at);
        s.save(now: true);
      },
      onIgnore: () => setState(() => _distIgnored = '${at.id}>${chosen.id}'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    final t = widget.trip, d = widget.dest;
    void save() => s.save();
    final k = 'd-${d.id}';
    return Section(
      title: 'العميل${t.dests.length > 1 ? ' ${widget.index + 1}' : ''}',
      accent: const Color(0xFF9A5F06).withValues(alpha: 0.5),
      trailing: t.dests.length > 1
          ? TextButton(
              onPressed: () async {
                if (await confirm(context, 'حذف الوجهة؟', 'سيُحذف هذا العميل من المشوار.', yes: 'حذف', danger: true)) {
                  t.dests.remove(d);
                  await s.save(now: true);
                }
              },
              child: const Text('حذف'),
            )
          : null,
      children: [
        FieldText(
          key: ValueKey('$k-phone'),
          value: d.phone,
          label: 'جوال العميل',
          ltr: true,
          keyboard: TextInputType.phone,
          onChanged: (v) {
            d.phone = v.trim();
            save();
          },
        ),
        SizedBox(
          width: 120,
          child: d.jobs.isNotEmpty
              ? InputDecorator(
                  decoration: const InputDecoration(labelText: 'مدة الجلسة', isDense: true),
                  child: Text(_hoursText(d.hours)),
                )
              : FieldText(
                  key: ValueKey('$k-hours'),
                  value: d.hours == 0 ? '' : _hoursText(d.hours),
                  label: 'مدة الجلسة',
                  hint: '1',
                  keyboard: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (v) => s.setHours(t, d, double.tryParse(westernDigits(v).replaceAll(',', '.')) ?? 0),
                ),
        ),
        if (d.jobs.isNotEmpty)
          JobsEditor(
            keyPrefix: '$k-job',
            jobs: d.jobs,
            options: [for (final x in s.services) x.name],
            idsOf: s.serviceIdsIn,
            perPerson: (j) => jobPerPerson(j, s.services),
            people: [for (final x in t.specs) (x.sid, x.name)],
            english: (j) => jobEnglish(j, s.services),
            onChanged: () => s.jobsChanged(t, d),
            onSingle: (j) {
              // Several specialists: the one service stays with who gives it.
              if (t.specs.length > 1) return s.jobsChanged(t, d);
              d.jobs.clear();
              d
                ..services = j.name
                ..servicesEn = j.en
                ..serviceIds = j.serviceIds
                ..hours = j.hours;
              s.jobsChanged(t, d);
            },
          )
        else ...[
          FieldText(
            key: ValueKey('$k-svc'),
            value: d.services,
            label: 'الخدمة',
            options: [for (final x in s.services) x.name],
            onChanged: (v) {
              d.services = v;
              d.serviceIds = s.serviceIdsIn(v);
              s.jobsChanged(t, d);
            },
          ),
          FieldText(
            key: ValueKey('$k-en'),
            value: destEnglish(d, s.services),
            label: 'الخدمة بالإنجليزي (لرسالة المختص)',
            ltr: true,
            onChanged: (v) {
              d.servicesEn = v.trim();
              save();
            },
          ),
          TextButton.icon(
            onPressed: () {
              // Several services: the one there becomes the first, given by everyone on the trip.
              d.jobs = [
                Job(
                  name: d.services,
                  en: d.servicesEn,
                  serviceIds: [...d.serviceIds],
                  hours: d.hours,
                  sids: [for (final x in t.specs) x.sid],
                ),
                Job(),
              ];
              s.jobsChanged(t, d);
            },
            icon: const Icon(Icons.add, size: 18),
            label: const Text('خدمة أخرى بمختص آخر'),
          ),
        ],
        Row(
          children: [
            Expanded(
              child: MoneyField(
                key: ValueKey('$k-amt'),
                halalas: d.amount,
                label: 'المبلغ (ريال)',
                onChanged: (v) {
                  d.amount = v;
                  save();
                },
              ),
            ),
            Expanded(
              child: CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: d.prepaid,
                title: const Text('مدفوع مسبقاً'),
                onChanged: (v) {
                  d.prepaid = v == true;
                  s.save(now: true);
                },
              ),
            ),
          ],
        ),
        // Rare: part transferred, part cash. Shown only once «مدفوع مسبقاً» is ticked.
        if (d.prepaid && d.amount > 0)
          MoneyField(
            key: ValueKey('$k-cash'),
            halalas: d.cash,
            label: 'منه كاش عند الوصول (إن وُجد)',
            onChanged: (v) {
              d.cash = v;
              save();
            },
          ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          value: d.decor,
          title: const Text('تحتاج ديكور وتزيين'),
          subtitle: const Text('+$decorMinutes دقائق على مدة الجلسة، وتُذكر في رسالة المختص'),
          onChanged: (v) {
            d.decor = v == true;
            s.save(now: true);
          },
        ),
        if (d.old)
          const Align(alignment: AlignmentDirectional.centerStart, child: Pill('زبونة قديمة', Color(0xFF9A5F06))),
        Row(
          children: [
            Expanded(
              child: PickField(
                key: ValueKey('$k-dist'),
                label: 'الحي',
                value:
                    s.district(d.districtId)?.name ??
                    (d.districtGuess.isEmpty ? 'غير محدد' : 'غير مسجّل: ${d.districtGuess}'),
                onTap: () async {
                  final v = await pickFrom(
                    context,
                    title: 'الحي',
                    items: [for (final x in s.districts) (x.id, x.name, x.aliases)],
                  );
                  if (v == null) return;
                  d.districtId = v;
                  final x = s.district(v);
                  if (x != null) d.fee = s.districtPrice(x);
                  s.save(now: true);
                },
              ),
            ),
          ],
        ),
        if (s.district(d.districtId) != null)
          DistrictPriceBox(
            district: s.district(d.districtId)!,
            onSet: (tier, {price}) => s.setDistrictTier(s.district(d.districtId)!, tier, price: price),
          ),
        Row(
          children: [
            const Text('الموقع  '),
            locPill(d.loc, d.locRaw, busy: _busy),
          ],
        ),
        FieldText(
          key: ValueKey('$k-loc'),
          value: d.locRaw,
          label: 'رابط الموقع',
          ltr: true,
          suffix: d.locRaw.startsWith('http')
              ? IconButton(
                  tooltip: tr('فتح'),
                  icon: const Icon(Icons.open_in_new),
                  onPressed: () => openLink(findUrl(d.locRaw)),
                )
              : null,
          clearable: true,
          onChanged: (v) async {
            d.locRaw = linkOnly(v);
            final ll = parseLoc(d.locRaw);
            s.setDestLoc(d, ll);
            if (ll == null && isShortLink(d.locRaw)) {
              setState(() => _busy = true);
              final r = await resolveShort(d.locRaw);
              if (!mounted) return;
              setState(() => _busy = false);
              if (r != null) {
                s.setDestLoc(d, r);
                s.orderSpecs(t);
                s.save(now: true);
              }
            }
          },
        ),
        ?_mismatch(s, d),
        FieldText(
          key: ValueKey('$k-addr'),
          value: d.address,
          label: 'العنوان',
          onChanged: (v) {
            d.address = v;
            save();
          },
        ),
        FieldText(
          key: ValueKey('$k-notes'),
          value: d.notes,
          label: 'ملاحظات',
          maxLines: 3,
          clearable: true,
          onChanged: (v) {
            d.notes = v;
            save();
          },
        ),
        Row(
          children: [
            Expanded(
              child: WhatsAppButton(
                label: 'رسالة الموعد',
                onPressed: () => openLink(whatsappUrl(d.phone, s.customerMsg(d))),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: () => openLink(whatsappUrl(d.phone, s.customerMsgEn(d))),
              child: const Text('بالإنجليزي'),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => openLink(whatsappUrl(d.phone, s.arrivedTemplate)),
                icon: const Icon(Icons.directions_car_outlined),
                label: const Text('وصلت (للعميل)'),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: d.phone.trim().isEmpty ? null : () => openLink('tel:${telNumber(d.phone)}'),
              icon: const Icon(Icons.call_outlined),
              label: const Text('اتصال'),
            ),
          ],
        ),
        if (d.phone.isEmpty) const Text('لا يوجد رقم جوال: سيفتح واتساب لتختار المحادثة بنفسك.'),
      ],
    );
  }
}

/// The finished trip's message for the WhatsApp group.
class GroupMessageCard extends StatelessWidget {
  final Trip trip;
  final VoidCallback? onHide;
  const GroupMessageCard({super.key, required this.trip, this.onHide});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<MishwarStore>();
    final weekMessage = context.watch<AppState>().tripWeekMessage(store, trip);
    return Section(
      title: 'رسالة المجموعة — مشوار ${trip.no}',
      trailing: onHide == null ? null : TextButton(onPressed: onHide, child: const Text('إخفاء')),
      children: [
        GroupMessageBox(label: 'الرسالة الأولى', text: trip.groupMsg),
        if (weekMessage.isNotEmpty) GroupMessageBox(label: 'الرسالة الثانية (الأسبوع)', text: weekMessage),
        Text(
          'كل رسالة تُنسخ أو تُرسل وحدها. زر الإرسال يفتح واتساب لتختار المجموعة.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// One group message with its own copy and send buttons.
class GroupMessageBox extends StatelessWidget {
  final String label;
  final String text;
  const GroupMessageBox({super.key, required this.label, required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Text(label, style: theme.textTheme.labelSmall),
                SelectableText(
                  text,
                  style: const TextStyle(fontSize: 16),
                  // Numbers only (900 / +120 / = 1020) read left to right, as WhatsApp shows them.
                  textDirection: RegExp('[ء-ي]').hasMatch(text) ? null : TextDirection.ltr,
                ),
              ],
            ),
          ),
          Column(
            children: [
              IconButton.filledTonal(
                tooltip: tr('نسخ $label'),
                onPressed: () async {
                  await copyText(text);
                  if (context.mounted) toast(context, 'نُسخت $label');
                },
                icon: const Icon(Icons.copy),
              ),
              IconButton(
                tooltip: tr('إرسال $label'),
                onPressed: () => openLink(whatsappUrl('', text)),
                icon: const Icon(Icons.send_outlined),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// «وصلت»: asks where the cash went, records the trip in the freelance
/// records and shows the group message. False when cancelled.
/// A reopened or finished trip's records in a closed month can't be changed:
/// says so (with the way to open the month). True when it may go on.
Future<bool> mayTouchTrip(BuildContext context, Trip t) {
  // Its records are those of the trip as it was before editing.
  final old = t.before ?? t;
  return mayTouchAt(context, TripMoney.accountsOf(old), old.doneAt ?? old.createdAt, what: 'المشوار ${t.no}');
}

Future<bool> arrive(BuildContext context, Trip t, {bool keepSessionTimes = false}) async {
  final app = context.read<AppState>();
  final store = context.read<MishwarStore>();
  final noAccount = t.charges.where((c) => c.amount > 0 && c.accountId.isEmpty).firstOrNull;
  if (noAccount != null) {
    toast(context, 'اختر الحساب الذي صُرفت منه ${noAccount.name}');
    return false;
  }
  await app.toPersonalSpace();
  if (!context.mounted) return false;
  store.refreshDistrictFees(t);
  // Anything that looks wrong is shown first: back to fix it, or record anyway.
  final issues = store.tripIssues(t);
  if (issues.isNotEmpty) {
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded),
        title: const Text('راجع قبل التسجيل'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final x in issues)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('•  '),
                      Expanded(child: Text(x)),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('سجّل على أي حال')),
          FilledButton(onPressed: () => Navigator.pop(c, false), child: const Text('رجوع للتعديل')),
        ],
      ),
    );
    if (go != true || !context.mounted) return false;
  }
  final paidNow = [
    for (final x in t.specs)
      if (x.nowPart > 0) x,
  ];
  // Prepaid with every specialist on the account: no money moves now (my fee
  // comes off what they owe), so no account is asked; the records stay at zero
  // in the account the weekly party's money is kept in.
  final weeklyDebt = app.personDebt(app.tripWeeklyName);
  final quiet =
      app.account(weeklyDebt == null ? null : app.openingTxnOf(weeklyDebt)?.accountId)?.id ??
      app.activeAccounts.firstOrNull?.id;
  // A reopened trip: the accounts are chosen at the top of its page, no sheet.
  final (String, String?)? fromPage;
  if (keepSessionTimes) {
    final quietOnly = t.collected == 0 && paidNow.isEmpty && quiet != null;
    final two = t.collected > 0 && paidNow.isNotEmpty;
    bool known(String? id) => id != null && app.accounts.any((a) => a.id == id);
    if (quietOnly) {
      fromPage = (quiet, null);
    } else if (!known(t.accountId) || (two && !known(t.payAccountId))) {
      toast(context, 'اختر الحساب أعلى الصفحة');
      return false;
    } else if (t.split > 0 && (t.split >= t.collected || !known(t.splitAccountId) || t.splitAccountId == t.accountId)) {
      toast(context, 'صحّح «جزء منه في حساب آخر» أعلى الصفحة: المبلغ أقل من الكل، وحساب غير الأول');
      return false;
    } else if (!_sentOk(
      paidNow,
      {for (final x in paidNow) x: x.sentPart},
      t.sentAccountId,
      two ? t.payAccountId : t.accountId,
    )) {
      toast(context, 'صحّح «جزء منه تحويل» أعلى الصفحة: المبلغ أقل من الكل، وحساب غير الأول');
      return false;
    } else {
      fromPage = (t.accountId, two ? t.payAccountId : null);
    }
  } else {
    fromPage = null;
  }
  final picked =
      fromPage ??
      await showModalBottomSheet<(String, String?)>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (c) => _ArriveSheet(
          trip: t,
          accounts: app.accounts,
          weekly: app.tripWeeklyName,
          paidNow: paidNow,
          quietAccount: quiet,
          keepSessionTimes: keepSessionTimes,
        ),
      );
  if (picked == null) return false;
  final (accountId, payAccountId) = picked;
  store.refreshDistrictFees(t);
  final at = (keepSessionTimes ? t.doneAt : null) ?? DateTime.now();
  // Neither the records it had (when reopened) nor the new ones may fall in a closed month.
  final reopened = TripMoney.isReopened(t);
  if (!context.mounted || reopened && !await mayTouchTrip(context, t)) return false;
  if (!context.mounted) return false;
  final newAccounts = [
    accountId,
    payAccountId,
    if (t.split > 0) t.splitAccountId,
    if (t.sentNow > 0) t.sentAccountId,
    for (final c in t.charges)
      if (c.amount > 0) c.accountId,
  ];
  if (!await mayTouchAt(context, newAccounts, at, what: 'المشوار ${t.no}')) return false;
  // Reopened: what it recorded stayed until now; it is replaced here.
  if (reopened) await app.unrecordTrip(t);
  final dueBefore = t.dueAt;
  // The same moment determines the receipt, the expenses and the trip's week.
  final costs = app.tripCostsBefore(t, at);
  final key = await app.recordTrip(t, accountId, at: at, payAccountId: payAccountId);
  await app.recordSplit(t, accountId, at: at);
  // This session's own fees are included separately in its message.
  await app.recordCharges(t, at: at);
  await store.finish(
    t,
    weekOf: TripMoney.weekOfMoment,
    fin: key,
    accountId: accountId,
    payAccountId: payAccountId,
    costs: costs,
    at: at,
    keepSessionTimes: keepSessionTimes,
  );
  // A bank message of this money that came already is not asked about again.
  unawaited(BankInbox.refresh());
  // The kilometres for the reports, in the background.
  unawaited(store.measure(t).catchError((Object _) => false));
  if (context.mounted) toast(context, 'سُجّل المشوار ${t.no} في العمل الحر');
  // Late past what is allowed: a reason from his list, if he has one. A saved
  // edit asks only when it changed the appointment.
  final ask = !keepSessionTimes || t.dueAt != dueBefore;
  if (context.mounted && ask && (t.arriveLate ?? 0) > arriveGrace && !t.excuseArrive) {
    await chooseExcuse(context, t, arrive: true);
  }
  return true;
}

/// Part of the specialists' money sent by transfer: how much to each (less than
/// all of it) from [account], which is not [payAccount] (the rest's). Nothing
/// sent and no account is fine too.
bool _sentOk(List<TripSpec> specs, Map<TripSpec, int> sent, String? account, String? payAccount) {
  final total = specs.fold(0, (a, x) => a + (sent[x] ?? 0));
  if (specs.isEmpty || total == 0 && account == null) return true;
  return total > 0 &&
      account != null &&
      account != payAccount &&
      total < specs.fold(0, (a, x) => a + x.nowPart) &&
      specs.every((x) => (sent[x] ?? 0) <= x.nowPart);
}

/// «جزء منه تحويل»: the switch, then how much was sent to each specialist and
/// from which account.
class _SentPart extends StatelessWidget {
  final bool on;
  final List<TripSpec> specs;
  final Map<TripSpec, int> sent;
  final String? account;
  final String? payAccount;
  final List<Account> accounts;
  final ValueChanged<bool> onSwitch;
  final void Function(TripSpec, int) onAmount;
  final ValueChanged<String> onAccount;
  const _SentPart({
    required this.on,
    required this.specs,
    required this.sent,
    required this.account,
    required this.payAccount,
    required this.accounts,
    required this.onSwitch,
    required this.onAmount,
    required this.onAccount,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final banks = accounts.where((a) => a.type != AccountType.cash && a.id != payAccount).toList();
    if (banks.isEmpty && !on) return const SizedBox.shrink();
    final all = specs.fold(0, (a, x) => a + x.nowPart);
    final total = specs.fold(0, (a, x) => a + (sent[x] ?? 0));
    final over = total >= all || specs.any((x) => (sent[x] ?? 0) > x.nowPart);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('جزء منه تحويل'),
          value: on,
          onChanged: onSwitch,
        ),
        if (on) ...[
          for (final x in specs)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: MoneyField(
                key: ValueKey('sent-${x.sid}'),
                halalas: sent[x] ?? 0,
                label: specs.length == 1
                    ? 'المبلغ المحوّل (من ${formatMoney(x.nowPart)})'
                    : 'المحوّل إلى ${x.name} (من ${formatMoney(x.nowPart)})',
                onChanged: (v) => onAmount(x, v),
              ),
            ),
          if (total > 0)
            over
                ? Text(
                    'المحوّل أقل من المبلغ كله. إذا كان كله تحويلاً فاختر البنك أعلاه وأوقف هذا الخيار.',
                    style: TextStyle(color: theme.colorScheme.error),
                  )
                : Text('الباقي ${formatMoney(all - total)} من الحساب المختار أعلاه.', style: theme.textTheme.bodySmall),
          const SizedBox(height: 8),
          Text('من أي حساب حوّلت؟', style: theme.textTheme.titleSmall),
          RadioGroup<String>(
            groupValue: banks.any((a) => a.id == account) ? account : null,
            onChanged: (v) => v == null ? null : onAccount(v),
            child: Column(
              children: [
                for (final a in banks)
                  RadioListTile<String>(value: a.id, title: Text(a.name), contentPadding: EdgeInsets.zero),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// The top of a reopened trip: its actual arrival and end times and the
/// accounts of its money, corrected here before «حفظ التعديلات».
class _ReopenedCard extends StatefulWidget {
  final Trip trip;
  const _ReopenedCard({required this.trip});

  @override
  State<_ReopenedCard> createState() => _ReopenedCardState();
}

class _ReopenedCardState extends State<_ReopenedCard> {
  bool _picking = false;

  /// Part of the cash went to another account (kept on the trip as it is typed).
  late bool _splitOn = widget.trip.split > 0;

  /// Part of the specialists' money was sent by transfer.
  late bool _sentOn = widget.trip.sentNow > 0;

  Future<TimeOfDay?> _pick(DateTime at, String help) async {
    if (_picking) return null;
    setState(() => _picking = true);
    try {
      return await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(at),
        helpText: help,
        confirmText: 'اعتماد الوقت',
        cancelText: 'إلغاء',
      );
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _changed() async {
    setState(() {});
    await context.read<MishwarStore>().save(now: true);
  }

  Widget _radios(String? value, List<Account> list, ValueChanged<String> pick) => RadioGroup<String>(
    groupValue: value,
    onChanged: (v) => v == null ? null : pick(v),
    child: Column(
      children: [
        for (final a in list)
          RadioListTile<String>(value: a.id, title: Text(a.name), dense: true, contentPadding: EdgeInsets.zero),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final t = widget.trip;
    final theme = Theme.of(context);
    final app = context.watch<AppState>();
    final start = t.doneAt!;
    final end = t.sessionEnd;
    final paidNow = t.specs.any((x) => x.nowPart > 0);
    final quiet = t.collected == 0 && !paidNow;
    final two = t.collected > 0 && paidNow;
    final accounts = app.accounts;
    final payAccounts = [
      ...accounts.where((a) => a.type == AccountType.cash),
      ...accounts.where((a) => a.type != AccountType.cash),
    ];
    String? known(String? id) => accounts.any((a) => a.id == id) ? id : null;
    return Card(
      color: theme.colorScheme.secondaryContainer,
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('تعديل المشوار ${t.no}', style: theme.textTheme.titleMedium),
            Text('تسجيله السابق في العمل الحر باقٍ كما هو حتى تحفظ التعديلات.', style: theme.textTheme.bodySmall),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.play_circle_outline),
              title: const Text('وقت الوصول الفعلي'),
              trailing: Text(clockText(start), style: const TextStyle(fontWeight: FontWeight.w700)),
              onTap: () async {
                final x = await _pick(start, 'وقت الوصول الفعلي');
                if (x == null || !mounted) return;
                var v = _onDay(start, x);
                if (v.isAfter(DateTime.now())) v = v.subtract(const Duration(days: 1));
                t.doneAt = v;
                final e = t.sessionEnd;
                if (e != null && !e.isAfter(v)) t.sessionEnd = e.add(const Duration(days: 1));
                final e2 = t.sessionEnd;
                if (e2 != null && e2.difference(v).inHours >= 24) t.sessionEnd = e2.subtract(const Duration(days: 1));
                await _changed();
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.flag_outlined),
              title: const Text('وقت انتهاء الجلسة الفعلي'),
              subtitle: end == null ? null : Text('استغرقت ${minutesText(end.difference(start).inMinutes)}'),
              trailing: Text(
                end == null ? 'لم تنتهِ' : clockText(end),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              onTap: () async {
                final x = await _pick(end ?? start.add(Duration(minutes: t.plannedMinutes)), 'وقت انتهاء الجلسة');
                if (x == null || !mounted) return;
                var v = _onDay(start, x);
                if (!v.isAfter(start)) v = v.add(const Duration(days: 1));
                t.sessionEnd = v;
                await _changed();
              },
            ),
            if (quiet)
              Text(
                'لا مال يتحرك في هذا المشوار (مدفوع مسبقاً والمختصون على الحساب)، فلا حساب يُختار.',
                style: theme.textTheme.bodySmall,
              )
            else ...[
              const Divider(),
              Text(
                t.collected > 0 ? 'الحساب الذي استلمت فيه المبلغ' : 'الحساب الذي دفعت منه للمختصين',
                style: theme.textTheme.titleSmall,
              ),
              _radios(known(t.accountId), accounts, (v) {
                t.accountId = v;
                if (t.splitAccountId == v) t.splitAccountId = null;
                if (!two && t.sentAccountId == v) t.sentAccountId = null;
                _changed();
              }),
              if (t.collected > 0) ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('جزء منه في حساب آخر'),
                  value: _splitOn,
                  onChanged: (v) {
                    _splitOn = v;
                    if (!v) {
                      t.split = 0;
                      t.splitAccountId = null;
                    }
                    _changed();
                  },
                ),
                if (_splitOn) ...[
                  MoneyField(
                    halalas: t.split,
                    label: 'المبلغ في الحساب الآخر (من ${formatMoney(t.collected)})',
                    onChanged: (v) {
                      t.split = v;
                      _changed();
                    },
                  ),
                  if (t.split >= t.collected)
                    Text('أقل من المبلغ كله', style: TextStyle(color: theme.colorScheme.error)),
                  Text('في أي حساب؟', style: theme.textTheme.titleSmall),
                  _radios(known(t.splitAccountId), accounts.where((a) => a.id != t.accountId).toList(), (v) {
                    t.splitAccountId = v;
                    _changed();
                  }),
                ],
              ],
              if (two) ...[
                const Divider(),
                Text('الحساب الذي دفعت منه للمختصين', style: theme.textTheme.titleSmall),
                _radios(known(t.payAccountId), payAccounts, (v) {
                  t.payAccountId = v;
                  if (t.sentAccountId == v) t.sentAccountId = null;
                  _changed();
                }),
              ],
              if (paidNow)
                _SentPart(
                  on: _sentOn,
                  specs: [
                    for (final x in t.specs)
                      if (x.nowPart > 0) x,
                  ],
                  sent: {for (final x in t.specs) x: x.sent},
                  account: t.sentAccountId,
                  payAccount: two ? t.payAccountId : t.accountId,
                  accounts: accounts,
                  onSwitch: (v) {
                    _sentOn = v;
                    if (!v) {
                      for (final x in t.specs) {
                        x.sent = 0;
                      }
                      t.sentAccountId = null;
                    }
                    _changed();
                  },
                  onAmount: (x, v) {
                    x.sent = v;
                    _changed();
                  },
                  onAccount: (v) {
                    t.sentAccountId = v;
                    _changed();
                  },
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ArriveSheet extends StatefulWidget {
  final Trip trip;
  final List<Account> accounts;
  final String weekly;
  final List<TripSpec> paidNow;
  final bool keepSessionTimes;

  /// Used when no money moves now (prepaid, every specialist on the account).
  final String? quietAccount;
  const _ArriveSheet({
    required this.trip,
    required this.accounts,
    required this.weekly,
    required this.paidNow,
    required this.keepSessionTimes,
    this.quietAccount,
  });

  @override
  State<_ArriveSheet> createState() => _ArriveSheetState();
}

class _ArriveSheetState extends State<_ArriveSheet> {
  String? _account;

  /// Where the specialists paid now were paid from: often cash, not the account the money came to.
  String? _pay;

  /// Part of the cash went to another account (rare).
  bool _splitOn = false;
  int _split = 0;
  String? _splitTo;

  /// Part of the specialists' money was sent by transfer, from another account.
  bool _sentOn = false;
  final _sent = <TripSpec, int>{};
  String? _sentFrom;
  String? get _payFrom => _two ? _pay : _account;

  /// Both are asked: the money came in and specialists were paid on the spot.
  bool get _two => widget.trip.collected > 0 && widget.paidNow.isNotEmpty;

  /// Nothing received and nobody paid now: no account to ask about.
  bool get _quiet => widget.trip.collected == 0 && widget.paidNow.isEmpty && widget.quietAccount != null;

  /// Cash first: the specialists are mostly paid in cash.
  List<Account> get _payAccounts => [
    ...widget.accounts.where((a) => a.type == AccountType.cash),
    ...widget.accounts.where((a) => a.type != AccountType.cash),
  ];

  @override
  void initState() {
    super.initState();
    if (!widget.keepSessionTimes) return;
    final t = widget.trip;
    final previous = t.collected == 0 && t.paidNow > 0 ? t.payAccountId ?? t.accountId : t.accountId;
    if (widget.accounts.any((account) => account.id == previous)) _account = previous;
    if (widget.accounts.any((account) => account.id == t.payAccountId)) _pay = t.payAccountId;
    if (t.split > 0 && widget.accounts.any((a) => a.id == t.splitAccountId)) {
      _splitOn = true;
      _split = t.split;
      _splitTo = t.splitAccountId;
    }
    if (t.sentNow > 0 && widget.accounts.any((a) => a.id == t.sentAccountId)) {
      _sentOn = true;
      _sent.addAll({for (final x in widget.paidNow) x: x.sentPart});
      _sentFrom = t.sentAccountId;
    }
  }

  /// Transfer fees of the specialists paid now, when they are paid from a bank.
  int get _fees {
    final from = _payFrom;
    if (from == null || widget.paidNow.isEmpty) return 0;
    final app = context.read<AppState>();
    int fee(String? account, int amount) => amount > 0 ? app.sendFeeFor(account, amount) ?? 0 : 0;
    return widget.paidNow.fold(0, (a, x) {
      final sent = _sentOn ? _sent[x] ?? 0 : 0;
      return a + fee(from, x.nowPart - sent) + fee(_sentFrom, sent);
    });
  }

  bool get _splitOk =>
      !_splitOn || (_split > 0 && _split < widget.trip.collected && _splitTo != null && _splitTo != _account);

  bool get _sentFine => !_sentOn || (_sentFrom != null && _sentOk(widget.paidNow, _sent, _sentFrom, _payFrom));

  void _done(String account, String? pay) {
    final t = widget.trip;
    for (final x in t.specs) {
      x.sent = _sentOn ? _sent[x] ?? 0 : 0;
    }
    t.sentAccountId = _sentOn ? _sentFrom : null;
    t.split = _splitOn ? _split : 0;
    t.splitAccountId = _splitOn ? _splitTo : null;
    Navigator.pop(context, (account, pay));
  }

  Widget _radios(String? value, List<Account> list, ValueChanged<String?> pick) => RadioGroup<String>(
    groupValue: value,
    onChanged: pick,
    child: Column(
      children: [
        for (final a in list) RadioListTile<String>(value: a.id, title: Text(a.name), contentPadding: EdgeInsets.zero),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final t = widget.trip;
    final theme = Theme.of(context);
    Widget line(String a, int v, {bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(a, style: bold ? const TextStyle(fontWeight: FontWeight.w700) : null),
          ),
          Text(formatMoney(v), style: bold ? const TextStyle(fontWeight: FontWeight.w700) : null),
        ],
      ),
    );
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.keepSessionTimes ? 'حفظ تعديل المشوار ${t.no}' : 'وصلت — مشوار ${t.no}',
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text('يُسجَّل في العمل الحر هكذا:', style: theme.textTheme.bodyMedium),
              const SizedBox(height: 6),
              line('كاش استلمته', t.collected),
              line('مندوب (دخل لك)', t.fees),
              if (t.rates.bonus > 0) line('مبلغك الإضافي الثابت (دخل لك)', t.rates.bonus),
              for (final x in widget.paidNow)
                line(
                  x.paidNow ? '${x.name} (جهة ثانية، تُسدَّد الآن)' : '${x.name} (كاش الآن، والباقي على الحساب)',
                  x.nowPart,
                ),
              for (final c in t.charges.where((c) => c.amount > 0))
                line('${c.name} (رسوم، تُخصم من العمل الحر)', c.amount),
              line(
                t.owed >= 0 ? 'يُضاف لما تدين به ${forName(widget.weekly)}' : 'لك عند ${widget.weekly}',
                t.owed.abs(),
                bold: true,
              ),
              if (t.deferred > 0)
                Text('منه للمختصين على الحساب: ${formatMoney(t.deferred)}', style: theme.textTheme.bodySmall),
              const Divider(height: 24),
              if (_quiet)
                Text(
                  'لا مال يتحرك الآن: المشوار مدفوع مسبقاً والمختصون على الحساب، '
                  'فيُخصم مندوبك مما تدين به ${forName(widget.weekly)} دون أن يتغير رصيد أي حساب.',
                  style: theme.textTheme.bodyMedium,
                )
              else ...[
                Text(
                  t.collected > 0 ? 'أين الكاش الذي استلمته؟' : 'من أي حساب دفعت للمختصين؟',
                  style: theme.textTheme.titleSmall,
                ),
                _radios(
                  _account,
                  widget.accounts,
                  (v) => setState(() {
                    _account = v;
                    if (!_two && _sentFrom == v) _sentFrom = null;
                  }),
                ),
                if (t.collected > 0)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('جزء منه في حساب آخر'),
                    value: _splitOn,
                    onChanged: (v) => setState(() => _splitOn = v),
                  ),
                if (_splitOn) ...[
                  MoneyField(
                    halalas: _split,
                    label: 'المبلغ في الحساب الآخر (من ${formatMoney(t.collected)})',
                    onChanged: (v) => setState(() => _split = v),
                  ),
                  if (_split >= t.collected)
                    Text('أقل من المبلغ كله', style: TextStyle(color: theme.colorScheme.error)),
                  Text('في أي حساب؟', style: theme.textTheme.titleSmall),
                  _radios(
                    _splitTo,
                    widget.accounts.where((a) => a.id != _account).toList(),
                    (v) => setState(() => _splitTo = v),
                  ),
                ],
              ],
              if (_two) ...[
                const Divider(height: 24),
                Text('ومن أي حساب دفعت للمختصين (${formatMoney(t.paidNow)})؟', style: theme.textTheme.titleSmall),
                _radios(
                  _pay,
                  _payAccounts,
                  (v) => setState(() {
                    _pay = v;
                    if (_sentFrom == v) _sentFrom = null;
                  }),
                ),
              ],
              if (widget.paidNow.isNotEmpty)
                _SentPart(
                  on: _sentOn,
                  specs: widget.paidNow,
                  sent: _sent,
                  account: _sentFrom,
                  payAccount: _payFrom,
                  accounts: widget.accounts,
                  onSwitch: (v) => setState(() => _sentOn = v),
                  onAmount: (x, v) => setState(() => _sent[x] = v),
                  onAccount: (v) => setState(() => _sentFrom = v),
                ),
              if (_fees > 0)
                Text(
                  'تُسجَّل رسوم تحويل ${formatMoney(_fees)} للمختصين (حساب بنكي)',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary),
                ),
              const SizedBox(height: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: _quiet
                    ? () => Navigator.pop(context, (widget.quietAccount!, null))
                    : _account == null || (_two && _pay == null) || !_splitOk || !_sentFine
                    ? null
                    : () => _done(_account!, _two ? _pay : null),
                icon: const Icon(Icons.check_circle_outline),
                label: Text(widget.keepSessionTimes ? 'حفظ التعديلات' : 'سجّل وجهّز رسالة المجموعة'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What was read from the order, every part open to correction, before it is used.
class OrderReviewSheet extends StatefulWidget {
  final ParsedOrder order;
  final bool first;

  /// A customer already on the trip, looked over again.
  final bool again;
  const OrderReviewSheet({super.key, required this.order, required this.first, this.again = false});

  /// While a sheet is open: a place shared from Maps goes into it.
  static void Function(String raw)? takePlace;

  @override
  State<OrderReviewSheet> createState() => _OrderReviewSheetState();
}

class _OrderReviewSheetState extends State<OrderReviewSheet> {
  static String _hoursText(double h) => h == h.roundToDouble() ? '${h.toInt()}' : '$h';
  bool _all = false;
  String? _asking;
  bool _finding = false;
  String _q = '';
  // Kept with the field, so what is typed never disappears while the list stays filtered.
  final _search = TextEditingController();
  int _picked = 0;

  /// The specialists named in the message: kept on top while others are ticked.
  late final Set<String> _named = {...widget.order.specIds};

  /// The district the link falls in, when it differs from the one chosen and was not waved off.
  String _distIgnored = '';

  /// The order as it was opened: going back to the message asks first if it changed.
  late final String _initial;

  /// Back to the message: if something was put right here, cancel, keep it as a draft, or let it go.
  Future<void> _toMessage() async {
    if (jsonEncode(widget.order.toJson()) == _initial) return Navigator.pop(context);
    final pick = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('الرجوع إلى رسالة الطلب؟'),
        content: const Text('ستفقد ما عدّلته يدوياً هنا، إلا إذا حفظته كمسودة.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(c, 'drop'), child: const Text('رجوع بدون حفظ')),
          FilledButton(onPressed: () => Navigator.pop(c, 'draft-back'), child: const Text('احفظ كمسودة')),
        ],
      ),
    );
    if (pick == null || !mounted) return;
    Navigator.pop(context, pick == 'draft-back' ? 'draft-back' : null);
  }

  /// Bumped when the place is set from outside the box (shared, a past place): the box shows it.
  int _locGen = 0;

  @override
  void initState() {
    super.initState();
    final p = widget.order;
    p.locRaw = linkOnly(p.locRaw);
    // One service in the same boxes as several.
    if (p.jobs.isEmpty) {
      p.jobs = [
        Job(name: p.services, serviceIds: [...p.serviceIds], hours: p.hours, sids: [...p.specIds]),
      ];
    }
    _initial = jsonEncode(p.toJson());
    if (p.loc == null && isShortLink(p.locRaw)) _findLoc(p.locRaw);
    OrderReviewSheet.takePlace = _shared;
  }

  @override
  void dispose() {
    if (OrderReviewSheet.takePlace == _shared) OrderReviewSheet.takePlace = null;
    _search.dispose();
    super.dispose();
  }

  void _shared(String raw) {
    if (!mounted) return;
    final p = widget.order;
    raw = linkOnly(raw);
    setState(() {
      _locGen++;
      p.locRaw = raw;
      _setLoc(parseLoc(raw));
    });
    if (p.loc == null && isShortLink(raw)) _findLoc(raw);
    toast(context, 'وصل الموقع من المشاركة');
  }

  /// A short Maps link: its place is looked up here, before the trip starts.
  Future<void> _findLoc(String raw) async {
    setState(() => _finding = true);
    final ll = await resolveShort(raw);
    if (!mounted) return;
    final p = widget.order;
    setState(() {
      _finding = false;
      if (p.locRaw == raw && ll != null) _setLoc(ll);
    });
  }

  void _setLoc(LatLng? ll) {
    final p = widget.order;
    p.loc = ll;
    if (ll != null && p.districtId.isEmpty) {
      p.districtId =
          districtOfPlace(
            ll,
            expandedLinks[findUrl(p.locRaw)] ?? p.locRaw,
            context.read<MishwarStore>().districts,
          )?.id ??
          '';
    }
  }

  /// A specialist ticked or unticked: with several services, the first one
  /// without anyone gets them (a guess to put right in the boxes above).
  void _toggle(ParsedOrder p, String id, bool on) => setState(() {
    // Picked from a search: the search is done, the whole list comes back.
    if (on && _q.isNotEmpty) {
      _q = '';
      _search.clear();
    }
    if (on) {
      // One service, one specialist: taking another lets the first go.
      if (p.jobs.length <= 1) {
        p.specIds.clear();
        for (final j in p.jobs) {
          j.sids.clear();
        }
        if (p.jobs.isNotEmpty) p.jobs.single.sids.add(id);
      }
      if (!p.specIds.contains(id)) p.specIds.add(id);
      if (p.jobs.length > 1) (p.jobs.where((j) => j.sids.isEmpty).firstOrNull ?? p.jobs.first).sids.add(id);
    } else {
      p.specIds.remove(id);
      for (final j in p.jobs) {
        j.sids.remove(id);
      }
    }
  });

  /// Who is asked for which services: by each service, or all for all.
  List<({List<String> sids, List<String> serviceIds})> _asked(ParsedOrder p) => p.jobs.length > 1
      ? [for (final j in p.jobs) (sids: j.sids, serviceIds: j.serviceIds)]
      : [(sids: p.specIds, serviceIds: p.serviceIds)];

  /// What must be there before the trip starts.
  List<String> _missing(ParsedOrder p) => [
    if (p.phone.trim().isEmpty) 'جوال العميل',
    if (p.jobs.length > 1 ? p.jobs.any((j) => j.name.trim().isEmpty) : p.services.trim().isEmpty) 'الخدمة',
    if (p.amount == 0 && !p.prepaid) 'المبلغ',
    if (p.time.trim().isEmpty && !p.byRoute) 'وقت الوصول',
    if (p.specIds.isEmpty) 'المختص',
    if (p.jobs.length > 1 && p.jobs.any((j) => j.sids.isEmpty)) 'مختص لكل خدمة',
  ];

  /// The specialists whose name or nationality has what was typed in the search.
  List<Specialist> _found(MishwarStore s, ParsedOrder p) => [
    for (final x in s.suggested(p, first: _named))
      if ([...x.names, x.nationality].any((n) => norm(n).contains(_q)) || p.specIds.contains(x.id)) x,
  ];

  /// «الرابط في حي كذا وأنت اخترت حي كذا»: put it right or leave it.
  Widget? _mismatch(MishwarStore s, ParsedOrder p) {
    final loc = p.loc;
    final at = p.loc == null
        ? null
        : districtOfPlace(p.loc!, expandedLinks[findUrl(p.locRaw)] ?? p.locRaw, s.districts);
    final chosen = s.district(p.districtId);
    if (at == null || chosen == null || at.id == chosen.id || _distIgnored == '${at.id}>${chosen.id}') return null;
    // Inside the chosen one too (two borders overlap there): nothing wrong.
    if (_inside(loc, chosen)) return null;
    return DistrictMismatch(
      link: at.name,
      chosen: chosen.name,
      onFix: () => setState(() => p.districtId = at.id),
      onIgnore: () => setState(() => _distIgnored = '${at.id}>${chosen.id}'),
    );
  }

  /// One specialist: tick to take them; ask on WhatsApp if they are free.
  Widget _specRow(MishwarStore s, ParsedOrder p, Specialist x) {
    final on = p.specIds.contains(x.id);
    final far = x.loc == null || p.loc == null ? null : distanceKm(x.loc!, p.loc!);
    return Material(
      color: on ? Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.5) : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _toggle(p, x.id, !on),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              Checkbox(value: on, onChanged: (v) => _toggle(p, x.id, v == true)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(x.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(
                      [x.about, if (far != null) '${far.toStringAsFixed(far < 10 ? 1 : 0)} كم'].join(' · '),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: _asking != null
                    ? null
                    : () async {
                        setState(() => _asking = x.id);
                        final at = await s.pickupFor(p, x);
                        if (!mounted) return;
                        setState(() => _asking = null);
                        await openLink(
                          whatsappUrl(x.phone.isEmpty ? '' : normPhone(x.phone), s.availabilityMsg(p, at, sid: x.id)),
                        );
                      },
                icon: _asking == x.id
                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.chat_outlined, size: 18),
                label: const Text('متاح؟'),
              ),
              IconButton(
                tooltip: tr('اتصال بـ${x.name}'),
                visualDensity: VisualDensity.compact,
                onPressed: x.dialNumber.isEmpty ? null : () => openLink('tel:${telNumber(x.dialNumber)}'),
                icon: const Icon(Icons.call_outlined, size: 20),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<MishwarStore>();
    final p = widget.order;
    final theme = Theme.of(context);
    final gold = const Color(0xFF9A5F06);
    final named = p.specIds.isNotEmpty;
    final asked = [
      if (p.male != null) p.male! ? 'رجل' : 'امرأة',
      if (p.nationality.isNotEmpty) p.nationality,
    ].join(' · ');
    final known = s.district(p.districtId) != null;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Row(
                children: [
                  Expanded(child: Text('هذا ما فهمته من الرسالة', style: theme.textTheme.titleLarge)),
                  if (!widget.again)
                    TextButton.icon(
                      onPressed: _toMessage,
                      icon: const Icon(Icons.arrow_back, size: 18),
                      label: const Text('رسالة الطلب'),
                    ),
                ],
              ),
              Text('صحّح أي خطأ ثم اضغط الزر بالأسفل.', style: theme.textTheme.bodySmall),
              FieldText(
                value: p.phone,
                label: 'جوال العميل',
                ltr: true,
                keyboard: TextInputType.phone,
                onChanged: (v) => setState(() => p.phone = v.trim()),
              ),
              if (p.jobs.isNotEmpty)
                JobsEditor(
                  keyPrefix: 'review-job',
                  jobs: p.jobs,
                  options: [for (final x in s.services) x.name],
                  idsOf: s.serviceIdsIn,
                  perPerson: (j) => jobPerPerson(j, s.services),
                  people: [
                    for (final id in p.specIds)
                      if (s.specialist(id) != null) (id, s.specialist(id)!.name),
                  ],
                  onChanged: () => setState(() {
                    p.services = p.jobs.map((j) => j.name.trim()).where((n) => n.isNotEmpty).join(' + ');
                    p.hours = sessionHours(p.jobs);
                    if (p.jobs.length == 1) p.serviceIds = [...p.jobs.single.serviceIds];
                  }),
                  // Down to one: it stays in the same boxes.
                  onSingle: (j) => setState(() {
                    p
                      ..services = j.name
                      ..serviceIds = [...j.serviceIds]
                      ..hours = j.hours;
                  }),
                )
              else ...[
                FieldText(
                  value: p.services,
                  label: 'الخدمة',
                  options: [for (final x in s.services) x.name],
                  onChanged: (v) => setState(() {
                    p.services = v;
                    p.serviceIds = s.serviceIdsIn(v);
                  }),
                ),
                TextButton.icon(
                  onPressed: () => setState(() {
                    p.jobs = [
                      Job(name: p.services, serviceIds: [...p.serviceIds], hours: p.hours, sids: [...p.specIds]),
                      Job(),
                    ];
                  }),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('خدمة أخرى بمختص آخر'),
                ),
              ],
              Row(
                children: [
                  Expanded(
                    child: MoneyField(
                      halalas: p.amount,
                      label: 'المبلغ (ريال)',
                      onChanged: (v) => setState(() => p.amount = v),
                    ),
                  ),
                  Expanded(
                    child: CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: p.prepaid,
                      title: const Text('مدفوع مسبقاً'),
                      onChanged: (v) => setState(() => p.prepaid = v == true),
                    ),
                  ),
                ],
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: p.decor,
                title: const Text('تحتاج ديكور وتزيين'),
                subtitle: const Text('+$decorMinutes دقائق على مدة الجلسة'),
                onChanged: (v) => setState(() => p.decor = v == true),
              ),
              Row(
                children: [
                  Expanded(
                    child: FieldText(
                      key: ValueKey('review-time-$_picked'),
                      value: p.time,
                      label: 'وقت الوصول',
                      hint: 'مثال: 10:30 مساءً أو بعد ساعة',
                      suffix: IconButton(
                        tooltip: tr('اختر من الساعة'),
                        icon: const Icon(Icons.schedule, size: 20),
                        onPressed: () async {
                          final at = await pickClock(context, parseClock(p.time, DateTime.now()));
                          if (at != null) {
                            setState(() {
                              p.time = clockText(at);
                              _picked++;
                            });
                          }
                        },
                      ),
                      onChanged: (v) => setState(() => p.time = v),
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (p.jobs.isEmpty)
                    Expanded(
                      child: FieldText(
                        value: p.hours == 0 ? '' : _hoursText(p.hours),
                        label: 'مدة الجلسة (ساعات)',
                        hint: '1',
                        keyboard: const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (v) => p.hours = double.tryParse(westernDigits(v).replaceAll(',', '.')) ?? 0,
                      ),
                    ),
                ],
              ),
              if (p.byRoute) Text('الوقت حسب الطريق: احسبه بزر «من الطريق» بعد البدء.', style: TextStyle(color: gold)),
              PickField(
                label: 'الحي',
                value: known
                    ? s.district(p.districtId)!.name
                    : (p.districtGuess.isEmpty ? 'غير محدد' : 'غير مسجّل: ${p.districtGuess}'),
                onTap: () async {
                  final v = await pickFrom(
                    context,
                    title: 'الحي',
                    items: [for (final x in s.districts) (x.id, x.name, x.aliases)],
                  );
                  if (v != null) setState(() => p.districtId = v);
                },
                // Wrong: emptied, it is found again from the link.
                onClear: p.districtId.isEmpty && p.districtGuess.isEmpty
                    ? null
                    : () => setState(() {
                        p.districtId = '';
                        p.districtGuess = '';
                        _distIgnored = '';
                        if (p.loc != null) _setLoc(p.loc);
                      }),
              ),
              if (s.district(p.districtId) != null)
                DistrictPriceBox(
                  district: s.district(p.districtId)!,
                  onSet: (tier, {price}) =>
                      setState(() => s.setDistrictTier(s.district(p.districtId)!, tier, price: price)),
                ),
              Row(
                children: [
                  const Text('الموقع  '),
                  locPill(p.loc, p.locRaw, busy: _finding),
                ],
              ),
              FieldText(
                key: ValueKey('review-loc-$_locGen'),
                value: p.locRaw,
                label: 'رابط الموقع (قوقل ماب أو لوكيشن واتساب)',
                ltr: true,
                clearable: true,
                onChanged: (v) {
                  final raw = linkOnly(v);
                  setState(() {
                    p.locRaw = raw;
                    _setLoc(parseLoc(raw));
                  });
                  if (p.loc == null && isShortLink(raw)) _findLoc(raw);
                },
              ),
              if (p.loc == null && !_finding)
                Text(
                  'بدون موقع: يمكنك البدء، لكن لن يُعرف الحي من الرابط ولن يُحسب الطريق حتى تضيفه.',
                  style: TextStyle(color: gold),
                ),
              ?_mismatch(s, p),
              if (s.placesOf(p.phone).isNotEmpty) ...[
                Text(
                  p.loc != null && s.placesOf(p.phone).any((x) => x.loc != null && distanceKm(p.loc!, x.loc!) < 0.15)
                      // Within 150 m of a place used before: the same place; the route goes to the new link.
                      ? 'عميل سابق: الموقع الجديد هو نفس موقعه السابق المعلَّم بالأسفل (أقل من 150 م)، والمسار على الرابط الجديد.'
                      : 'عميل سابق: اختر أحد مواقعه أو أبقِ الموقع الجديد (المسار على ما تختاره)',
                  style: TextStyle(color: gold),
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final x in s.placesOf(p.phone))
                      InputChip(
                        label: Text(
                          [
                            if (s.districtName(x).isNotEmpty) 'حي ${s.districtName(x)}',
                            if (x.address.isNotEmpty) x.address,
                            // Two places in one district: told apart by when they were last used.
                            if (s.trips.where((t) => t.dests.contains(x)).firstOrNull case final t?)
                              'آخر مرة ${formatShortDate(t.createdAt)}',
                          ].join(' · ').ifEmpty('موقع سابق'),
                          overflow: TextOverflow.ellipsis,
                        ),
                        deleteIcon: const Icon(Icons.map_outlined, size: 18),
                        deleteButtonTooltipMessage: 'افتحه في الخرائط',
                        onDeleted: x.loc == null
                            ? null
                            : () => openLink(
                                s.byLink(x) ? s.destUrl(x) : 'https://maps.google.com/?q=${x.loc!.lat},${x.loc!.lng}',
                              ),
                        selected: p.loc != null && x.loc != null && distanceKm(p.loc!, x.loc!) < 0.15,
                        onSelected: (_) => setState(() {
                          _locGen++;
                          p.old = true;
                          p.loc = x.loc;
                          p.locRaw = x.locRaw;
                          if (x.districtId.isNotEmpty) p.districtId = x.districtId;
                          if (x.address.isNotEmpty) p.address = x.address;
                        }),
                      ),
                  ],
                ),
              ],
              FieldText(
                key: ValueKey('review-addr-$_locGen'),
                value: p.address,
                label: 'العنوان',
                onChanged: (v) => p.address = v,
              ),
              FieldText(value: p.notes, label: 'ملاحظات', maxLines: 3, clearable: true, onChanged: (v) => p.notes = v),
              const Divider(height: 8),
              Text('المختصون', style: theme.textTheme.titleSmall),
              if (!named)
                Text(
                  'لم يُذكر مختص في الرسالة: اختر بنفسك.${asked.isEmpty ? '' : ' المطلوب: $asked'}',
                  style: TextStyle(color: gold, fontWeight: FontWeight.w600),
                )
              else if (asked.isNotEmpty)
                Text('المطلوب: $asked', style: theme.textTheme.bodySmall),
              if (s.specialists.isEmpty)
                const Text('لا يوجد مختصون مسجّلون بعد.')
              else ...[
                SearchBox(
                  key: const ValueKey('spec-search'),
                  controller: _search,
                  hint: 'ابحث باسم المختص أو جنسيته',
                  onChanged: (v) => setState(() => _q = norm(v.trim())),
                ),
                Text('المذكور في الرسالة أولاً، ثم من تختارهم أكثر.', style: theme.textTheme.bodySmall),
                for (final x
                    in _q.isNotEmpty
                        ? _found(s, p)
                        : (_all ? s.suggested(p, first: _named) : s.suggested(p, first: _named).take(6)))
                  _specRow(s, p, x),
                if (_q.isNotEmpty && _found(s, p).isEmpty) const Text('لا يوجد مختص بهذا الاسم.'),
                if (_q.isEmpty && !_all && s.suggested(p).length > 6)
                  TextButton(
                    onPressed: () => setState(() => _all = true),
                    child: Text('عرض الكل (${s.suggested(p).length})'),
                  ),
              ],
              const SizedBox(height: 4),
              for (final w in s.unskilledOf(_asked(p)))
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '⚠ ${MishwarStore.unskilledLine(w)}، ويمكنك المواصلة.',
                        style: TextStyle(color: Colors.orange.shade800),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() => s.teach(w.sp, w.no)),
                      child: Text(w.sp.male ? 'يعرفها' : 'تعرفها'),
                    ),
                  ],
                ),
              if (_missing(p).isNotEmpty)
                Text(
                  'ينقص قبل البدء: ${_missing(p).join('، ')}',
                  style: TextStyle(color: theme.colorScheme.error, fontWeight: FontWeight.w600),
                ),
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: _missing(p).isNotEmpty ? null : () => Navigator.pop(context, 'go'),
                icon: const Icon(Icons.check),
                label: Text(
                  widget.again
                      ? 'صحيح، احفظ التعديل'
                      : widget.first
                      ? 'صحيح، ابدأ المشوار'
                      : 'صحيح، أضف الوجهة',
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => Navigator.pop(context, 'draft'),
                icon: const Icon(Icons.save_outlined),
                label: const Text('احفظ كمسودة وأكمل لاحقاً'),
              ),
              TextButton(
                onPressed: widget.again ? () => Navigator.pop(context) : _toMessage,
                child: Text(widget.again ? 'رجوع بدون تغيير' : 'رجوع للرسالة'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// «A session in progress»: its set length, the time so far, and «انتهت الجلسة».
class SessionCard extends StatefulWidget {
  final Trip trip;
  final bool showOpen;
  const SessionCard({super.key, required this.trip, this.showOpen = true});

  @override
  State<SessionCard> createState() => _SessionCardState();
}

class _SessionCardState extends State<SessionCard> {
  late final Timer _timer;
  int? _displayedMinutes;

  int get _elapsedMinutes => DateTime.now().difference(widget.trip.doneAt!).inMinutes;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final elapsed = _elapsedMinutes;
      if (elapsed != _displayedMinutes) setState(() => _displayedMinutes = elapsed);
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.trip;
    final so = _elapsedMinutes;
    _displayedMinutes = so;
    final over = so - t.plannedMinutes;
    final s = context.read<MishwarStore>();
    final way = t.dests.map(s.destUrl).where((u) => u.isNotEmpty).lastOrNull;
    return Section(
      title: 'جلسة مشوار ${t.no}',
      badge: const Pill('الجلسة الجارية', Color(0xFF2E7D32)),
      accent: const Color(0xFF0B7A5F).withValues(alpha: 0.5),
      trailing: way == null
          ? null
          : IconButton(
              tooltip: tr('الطريق إلى موقع الجلسة'),
              icon: const Icon(Icons.directions),
              onPressed: () => openLink(way),
            ),
      children: [
        Text('بدأت ${clockText(t.doneAt!)} · المحددة ${minutesText(t.plannedMinutes)}'),
        // To check before ending it: my arrival against the customer's time, and the distance.
        const Divider(height: 12),
        Text('راجع قبل إنهاء الجلسة', style: Theme.of(context).textTheme.labelLarge),
        if (t.dueAt != null)
          Text(
            'الوصول ${clockText(t.doneAt!)} · الموعد ${clockText(t.dueAt!)}'
            '${(t.arriveLate ?? 0) > 0 ? ' (متأخر ${minutesText(t.arriveLate!)})' : ' ✓'}',
            style: TextStyle(color: (t.arriveCounted ?? 0) > arriveGrace ? Theme.of(context).colorScheme.error : null),
          ),
        Row(
          children: [
            Expanded(
              child: Text(
                t.km == 0
                    ? 'المسافة: لم تُحسب'
                    : 'المسافة: ${t.km.toStringAsFixed(1)} كم${MishwarStore.lacksDistance(t) ? ' (جزئية)' : ' ✓'}',
                style: TextStyle(color: MishwarStore.lacksDistance(t) ? const Color(0xFF9A5F06) : null),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => MissingDistanceScreen(tripIds: [t.id], title: 'مواقع المشوار ومسافته'),
                ),
              ),
              child: Text(MishwarStore.lacksDistance(t) ? 'المواقع والمسافة' : 'راجع المواقع'),
            ),
          ],
        ),
        const Divider(height: 12),
        Text(
          over > 0 ? 'مضى ${minutesText(so)} (زادت ${minutesText(over)})' : 'مضى ${minutesText(so)}',
          style: TextStyle(fontWeight: FontWeight.w600, color: over > 0 ? Theme.of(context).colorScheme.error : null),
        ),
        Wrap(
          children: [
            TextButton(
              onPressed: () => chooseExcuse(context, t, arrive: true),
              child: Text(t.excuseArrive ? 'عذر الوصول: ${excuseLabel(t, arrive: true)}' : 'عذر تأخر الوصول'),
            ),
            TextButton(
              onPressed: () => chooseExcuse(context, t, arrive: false),
              child: Text(t.excuseSession ? 'عذر الجلسة: ${excuseLabel(t, arrive: false)}' : 'عذر زيادة مدة الجلسة'),
            ),
          ],
        ),
        if (widget.showOpen)
          OutlinedButton.icon(
            onPressed: () =>
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => TripDetailScreen(tripId: t.id))),
            icon: const Icon(Icons.open_in_full),
            label: const Text('افتح الجلسة'),
          ),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: () => endSession(context, t),
          icon: const Icon(Icons.flag_outlined),
          label: const Text('انتهت الجلسة'),
        ),
        TextButton.icon(
          onPressed: () => editSessionTimes(context, t),
          icon: const Icon(Icons.edit_calendar_outlined, size: 18),
          label: const Text('تصحيح الأوقات يدوياً'),
        ),
      ],
    );
  }
}

/// The time [hm] on the day of [day].
DateTime _onDay(DateTime day, TimeOfDay hm) => DateTime(day.year, day.month, day.day, hm.hour, hm.minute);

/// Session times by hand: when it started (= «وصلت») and when it ended, for a
/// button pressed late or forgotten.
Future<void> editSessionTimes(BuildContext context, Trip t) async {
  final s = context.read<MishwarStore>();
  var start = t.doneAt ?? DateTime.now();
  DateTime? end = t.sessionEnd;
  var pickingTime = false;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        Future<TimeOfDay?> pick(DateTime at, String help) async {
          if (pickingTime) return null;
          set(() => pickingTime = true);
          try {
            return await showTimePicker(
              context: c,
              initialTime: TimeOfDay.fromDateTime(at),
              helpText: help,
              confirmText: 'اعتماد الوقت',
              cancelText: 'إلغاء',
              barrierDismissible: false,
            );
          } finally {
            if (c.mounted) set(() => pickingTime = false);
          }
        }

        final len = end?.difference(start).inMinutes;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Text('أوقات جلسة مشوار ${t.no}', style: Theme.of(c).textTheme.titleLarge),
                const Text('إذا نسيت الضغط على «وصلت» أو «انتهت الجلسة» أو تأخرت فيه، صحّح الوقت هنا.'),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event_outlined),
                  title: const Text('تاريخ الجلسة'),
                  trailing: Text(
                    '${start.year}/${start.month}/${start.day}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  onTap: () async {
                    if (pickingTime) return;
                    set(() => pickingTime = true);
                    final DateTime? day;
                    try {
                      day = await showDatePicker(
                        context: c,
                        initialDate: start,
                        firstDate: DateTime(start.year - 1),
                        lastDate: DateTime.now(),
                        helpText: 'تاريخ الجلسة',
                        confirmText: 'اعتماد',
                        cancelText: 'إلغاء',
                      );
                    } finally {
                      if (c.mounted) set(() => pickingTime = false);
                    }
                    if (day == null || !c.mounted) return;
                    final shift = DateTime(
                      day.year,
                      day.month,
                      day.day,
                    ).difference(DateTime(start.year, start.month, start.day)).inDays;
                    set(() {
                      start = _addDays(start, shift);
                      if (end != null) end = _addDays(end!, shift);
                    });
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.play_circle_outline),
                  title: const Text('بدأت الجلسة (الوصول)'),
                  trailing: Text(clockText(start), style: const TextStyle(fontWeight: FontWeight.w700)),
                  onTap: () async {
                    final x = await pick(start, 'بدأت الجلسة');
                    if (x == null || !c.mounted) return;
                    var v = _onDay(start, x);
                    if (v.isAfter(DateTime.now())) v = v.subtract(const Duration(days: 1));
                    set(() {
                      start = v;
                      if (end != null && !end!.isAfter(start)) end = end!.add(const Duration(days: 1));
                      if (end != null && end!.difference(start).inHours >= 24) {
                        end = end!.subtract(const Duration(days: 1));
                      }
                    });
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.flag_outlined),
                  title: const Text('انتهت الجلسة'),
                  trailing: Text(
                    end == null ? 'لم تنتهِ' : clockText(end!),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  onTap: () async {
                    final x = await pick(end ?? start.add(Duration(minutes: t.plannedMinutes)), 'انتهت الجلسة');
                    if (x == null || !c.mounted) return;
                    var v = _onDay(start, x);
                    if (!v.isAfter(start)) v = v.add(const Duration(days: 1));
                    set(() => end = v);
                  },
                ),
                if (end != null)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(onPressed: () => set(() => end = null), child: const Text('الجلسة لم تنتهِ بعد')),
                  ),
                Text(
                  len == null
                      ? 'المحددة ${minutesText(t.plannedMinutes)}'
                      : 'المحددة ${minutesText(t.plannedMinutes)} · استغرقت ${minutesText(len)}',
                ),
                Visibility(
                  visible: !pickingTime,
                  maintainSize: true,
                  maintainAnimation: true,
                  maintainState: true,
                  child: FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حفظ أوقات الجلسة')),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
  if (ok != true || !context.mounted) return;
  final was = t.doneAt;
  final moved = was != null && freelanceWorkDay(was) != freelanceWorkDay(start);
  if (moved && t.done && t.fin.isNotEmpty) {
    // Another day: its records move with it (the receipt, the fees and its week).
    final app = context.read<AppState>();
    if (!await mayTouchTrip(context, t) || !context.mounted) return;
    await app.reopenTrip(s, t);
    await s.setSessionTimes(t, start, end);
    if (!context.mounted || !await arrive(context, t, keepSessionTimes: true)) {
      await s.cancelEdit(t);
      if (context.mounted) toast(context, 'لم يتغير تاريخ المشوار ${t.no}');
      return;
    }
  } else {
    await s.setSessionTimes(t, start, end);
  }
  if (end != null && t.specs.length > 1 && context.mounted) await askSpecialistEnds(context, t);
}

/// [d] moved by whole days, at the same clock time.
DateTime _addDays(DateTime d, int days) => DateTime(d.year, d.month, d.day + days, d.hour, d.minute, d.second);

/// When each specialist of [t] finished (the session's end unless changed).
Future<void> askSpecialistEnds(BuildContext context, Trip t) async {
  final s = context.read<MishwarStore>();
  final start = t.doneAt, end = t.sessionEnd;
  if (start == null || end == null) return;
  final ends = {for (final x in t.specs) x.sid: t.endOf(x)!};
  final ok = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 4,
            children: [
              Text('متى انتهى كل مختص؟', style: Theme.of(c).textTheme.titleLarge),
              Text('بدأت ${clockText(start)}. اضغط الوقت لتغييره.', style: Theme.of(c).textTheme.bodySmall),
              for (final x in t.specs)
                Builder(
                  builder: (_) {
                    final took = ends[x.sid]!.difference(start).inMinutes;
                    final over = took - t.plannedFor(x.sid);
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(x.name),
                      subtitle: Text(
                        'المحددة ${minutesText(t.plannedFor(x.sid))} · استغرقت ${minutesText(took)}'
                        '${over > sessionGrace ? ' (زادت ${minutesText(over)})' : ''}',
                        style: TextStyle(color: over > sessionGrace ? Theme.of(c).colorScheme.error : null),
                      ),
                      trailing: Text(clockText(ends[x.sid]!), style: const TextStyle(fontWeight: FontWeight.w700)),
                      onTap: () async {
                        final hm = await showTimePicker(
                          context: c,
                          initialTime: TimeOfDay.fromDateTime(ends[x.sid]!),
                          helpText: 'انتهى ${x.name}',
                          confirmText: 'اعتماد الوقت',
                          cancelText: 'إلغاء',
                        );
                        if (hm == null || !c.mounted) return;
                        var v = _onDay(start, hm);
                        if (!v.isAfter(start)) v = v.add(const Duration(days: 1));
                        set(() => ends[x.sid] = v);
                      },
                    );
                  },
                ),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حفظ')),
            ],
          ),
        ),
      ),
    ),
  );
  if (ok != true) return;
  await s.setSessionTimes(t, start, end, ends: {for (final e in ends.entries) e.key: e.value == end ? null : e.value});
}

/// «90 دقيقة» / «ساعة و10 د».
String minutesText(int m) {
  if (m < 60) return '$m دقيقة';
  final h = m ~/ 60, r = m % 60;
  final hs = h == 1 ? 'ساعة' : (h == 2 ? 'ساعتين' : '$h ساعات');
  return r == 0 ? hs : '$hs و$r د';
}

/// «انتهت الجلسة»: take the specialists back, go on to the next trip, both, or just end.
Future<void> endSession(BuildContext context, Trip t) async {
  final s = context.read<MishwarStore>();
  final next = s.drafts.isNotEmpty || s.active != null;
  final origin = s.returnOrigin(t);
  final stops = s.returnStops(t);
  final missing = t.specs.where((x) => s.backLoc(x) == null).map((x) => x.name).toList();
  final back = stops.isNotEmpty;
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Text('انتهت جلسة مشوار ${t.no}', style: Theme.of(c).textTheme.titleLarge),
            Text(
              'المحددة ${minutesText(t.plannedMinutes)} · استغرقت ${minutesText(DateTime.now().difference(t.doneAt!).inMinutes)}',
            ),
            if (missing.isNotEmpty)
              TextButton(
                onPressed: () => Navigator.pop(c, 'locations'),
                child: Text('أضف مواقع الإرجاع الناقصة (${missing.length})'),
              ),
            if (back)
              FilledButton.icon(
                onPressed: () => Navigator.pop(c, 'back'),
                icon: const Icon(Icons.u_turn_left),
                label: const Text('أرجع المختصين لمواقعهم'),
              ),
            // Only with another trip already open.
            if (back && s.openTrips.any((o) => o.id != t.id))
              FilledButton.tonalIcon(
                onPressed: () => Navigator.pop(c, 'both'),
                icon: const Icon(Icons.alt_route),
                label: const Text('أرجع المختصين ثم المشوار التالي'),
              ),
            if (next)
              FilledButton.tonalIcon(
                onPressed: () => Navigator.pop(c, 'next'),
                icon: const Icon(Icons.arrow_back),
                label: const Text('انتقل للمشوار التالي'),
              ),
            OutlinedButton(onPressed: () => Navigator.pop(c, 'end'), child: const Text('إنهاء فقط')),
          ],
        ),
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  if (choice == 'locations') {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MissingDistanceScreen(tripIds: [t.id], title: 'مواقع الإرجاع'),
      ),
    );
    return;
  }
  // The route is worked out before the session card is removed, and opened
  // once the reasons for running over are given (Maps would hide them).
  final back2 = choice == 'back' || choice == 'both';
  // Both: one route, the specialists home and on to the next trip.
  final after = choice == 'both' ? s.openTrips.where((o) => o.id != t.id).firstOrNull : null;
  final way = after == null ? stops : s.returnThenNext(t, after).skip(origin == null ? 0 : 1).toList();
  final route = back2 && way.isNotEmpty ? routeUrl(way, origin: origin?.approx == true ? null : origin) : null;
  void openWay() {
    if (route != null) unawaited(openRoute(route));
  }

  final ctx = Navigator.of(context).context;
  await s.endSession(t, back: back2);
  context = ctx;
  if (!context.mounted) return openWay();
  if (t.specs.length > 1) {
    // Each specialist on their own: when they finished, and a reason if over.
    await askSpecialistEnds(context, t);
    if (!context.mounted) return openWay();
    for (final x in t.overSpecs) {
      if (t.excusedFor(x)) continue;
      await chooseExcuse(context, t, arrive: false, spec: x);
      if (!context.mounted) return openWay();
    }
  } else if ((t.overMinutes ?? 0) > sessionGrace && !t.excuseSession) {
    // The session went over what is allowed: a reason from his list, if he has one.
    await chooseExcuse(context, t, arrive: false);
    if (!context.mounted) return openWay();
  }
  openWay();
  if (choice == 'next') {
    if (s.active == null && s.drafts.isNotEmpty) {
      await reviewOrder(context, s.drafts.first.order, draftId: s.drafts.first.id);
    }
    return;
  }
  openTab.value = NavTab.freelance;
}

/// A warning when a trip of this week no longer matches the freelance records.
class MismatchBanner extends StatelessWidget {
  const MismatchBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    final app = context.watch<AppState>();
    final week = TripMoney.weekOfMoment(DateTime.now());
    final bad = app.tripMismatches(s.finished.where((t) => TripMoney.weekOfMoment(t.doneAt ?? t.createdAt) == week));
    if (bad.isEmpty) return const SizedBox.shrink();
    final c = Theme.of(context).colorScheme;
    return Card(
      color: c.errorContainer,
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: ListTile(
        leading: Icon(Icons.warning_amber_rounded, color: c.onErrorContainer),
        title: Text(
          '${bad.length} مشوار هذا الأسبوع لا يطابق العمل الحر',
          style: TextStyle(color: c.onErrorContainer, fontWeight: FontWeight.w600),
        ),
        subtitle: Text('مشوار ${bad.first.$1.no}: ${bad.first.$2}', style: TextStyle(color: c.onErrorContainer)),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TripReportScreen())),
      ),
    );
  }
}

/// A clock to choose a time from; today, or tomorrow when it is well past.
Future<DateTime?> pickClock(BuildContext context, DateTime? base) async {
  final now = DateTime.now();
  final b = base ?? now;
  final x = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: b.hour, minute: b.minute),
    helpText: 'وقت الوصول',
  );
  if (x == null) return null;
  var at = DateTime(now.year, now.month, now.day, x.hour, x.minute);
  if (at.isBefore(now.subtract(const Duration(hours: 2)))) at = at.add(const Duration(days: 1));
  return at;
}

/// Whether [p] falls within [d]'s border.
bool _inside(LatLng? p, District d) {
  final poly = d.polygon;
  return p != null && poly.length >= 3 && inPolygon(p, poly);
}
