import 'dart:async';

import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../mishwar/device.dart';
import '../mishwar/ui/trip_screen.dart';

import '../services/auto_backup.dart';
import '../services/bank_inbox.dart';
import '../services/reminders.dart';
import '../services/sync.dart';
import '../services/updater.dart';
import '../state/app_state.dart';
import '../state/prefs.dart';

import 'add_txn_screen.dart';
import 'budgets_screen.dart';
import 'debts_screen.dart';
import 'home_screen.dart';
import 'more_screen.dart';
import 'price_hunt_screen.dart';
import 'purchases_screen.dart';
import 'reports_screen.dart';
import 'freelance_screen.dart';
import 'tools_screens.dart';
import 'txns_screen.dart';
import 'update_screen.dart';

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int _index = 0;
  Timer? _syncTimer;
  Timer? _updateTimer;
  DateTime? _lastUpdateCheck;
  static const _updateInterval = Duration(hours: 1);

  void _startForegroundChecks() {
    _syncTimer ??= Timer.periodic(
      const Duration(minutes: 3),
      (_) => context.read<SyncService>().sync(onlyReloadOnChange: true),
    );
    _updateTimer?.cancel();
    final last = _lastUpdateCheck;
    final wait = last == null ? Duration.zero : _updateInterval - DateTime.now().difference(last);
    _updateTimer = Timer(wait.isNegative ? Duration.zero : wait, () {
      _lastUpdateCheck = DateTime.now();
      unawaited(_checkUpdate());
      _startForegroundChecks();
    });
  }

  void _stopForegroundChecks() {
    _syncTimer?.cancel();
    _syncTimer = null;
    _updateTimer?.cancel();
    _updateTimer = null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Pick up changes made by family members while the app is open.
    HomeWidget.initiallyLaunchedFromHomeWidget().then(_fromWidget);
    _widgetClicks = HomeWidget.widgetClicked.listen(_fromWidget);
    Reminders.tapped.addListener(_fromNotification);
    SharedIn.text.addListener(_fromShare);
    SharedIn.files.addListener(_fromSharedPdf);
    openTab.addListener(_openTab);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fromNotification();
      _fromShare();
      _fromSharedPdf();
      if (mounted && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) _startForegroundChecks();
      _newVersion();
      BankInbox.refresh();
    });
  }

  /// A tapped bank-message notification opens the form filled from it.
  Future<void> _openSms(String? id) async {
    await BankInbox.refresh();
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    final m = id == null ? null : BankInbox.byId(id);
    if (m == null) {
      setState(() => _index = 0); // already recorded or ignored: the home page lists the rest
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => AddTxnScreen(bankMessage: m)));
  }

  /// After an update, says once what changed.
  Future<void> _newVersion() async {
    final s = context.read<AppState>();
    final seen = await s.db.getMeta('seen_version');
    if (appVersion.isEmpty || seen == appVersion) return;
    await s.db.setMeta('seen_version', appVersion);
    // A fresh install has nothing to compare with.
    if (!mounted || (seen == null && s.txns.isEmpty)) return;
    await showWhatsNew(context);
  }

  /// Each time the app is opened: a newer build has to be installed before
  /// going on (when it can be downloaded now; offline the app stays usable).
  static bool _updateShown = false;

  Future<void> _checkUpdate() async {
    final s = context.read<AppState>();
    final u = await Updater.check(s.db, force: true);
    if (u == null || !Updater.reached || _updateShown || !mounted) return;
    final installed = await Updater.currentBuild();
    if (!mounted || _updateShown) return;
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      _lastUpdateCheck = null;
      return;
    }
    if (u.requiresUpdate(installed)) {
      _updateShown = true;
      await Navigator.of(context)
          .push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => UpdateScreen(initialUpdate: u)));
      _updateShown = false;
      return;
    }
    // Optional: asked once per build until the app is closed («لاحقاً»).
    if (_laterBuild == u.build || !mounted) return;
    // Older releases had no explicit prompt setting.
    if (!u.shouldPromptOptional(freelanceVisible: s.freelanceVisible)) return;
    _updateShown = true;
    final now = await showDialog<bool>(context: context, builder: (_) => UpdateDialog(u));
    _updateShown = false;
    _laterBuild = u.build;
    if (now == true && mounted) {
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const UpdateScreen(start: true)));
    }
  }

  /// The optional build put off with «لاحقاً» (asked again on the next start).
  static int? _laterBuild;

  void _openTab() {
    final t = openTab.value;
    if (t == null || !mounted) return;
    openTab.value = null;
    Navigator.of(context).popUntil((r) => r.isFirst);
    _go(t);
  }

  /// An order or a place shared from WhatsApp or Google Maps opens the trips.
  void _fromShare() {
    final text = SharedIn.text.value;
    if (text == null || !mounted) return;
    SharedIn.text.value = null;
    if (!context.read<AppState>().showFreelance) return;
    openShared(context, text);
  }

  /// A statement PDF shared from the bank's app: the reconcile reads it.
  void _fromSharedPdf() {
    final f = SharedIn.files.value;
    if (f == null || f.isEmpty || !mounted) return;
    SharedIn.files.value = null;
    Navigator.of(context).popUntil((r) => r.isFirst);
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReconcileScreen(sharedPdfs: f)));
  }

  /// A tapped notification opens the tab it is about.
  void _fromNotification() {
    final p = Reminders.tapped.value;
    if (p == null || !mounted) return;
    Reminders.tapped.value = null;
    Navigator.of(context).popUntil((r) => r.isFirst);
    if (p.startsWith('prices')) return _openPrices(p.contains(':') ? p.substring(p.indexOf(':') + 1) : '');
    if (p.startsWith('shop:')) {
      // A family request: show that space's shopping list.
      final space = p.substring(5);
      final s = context.read<AppState>();
      if (space.isNotEmpty && s.listSpaces.any((x) => x.id == space)) s.selectListSpace(space);
      purchasesTab.value = 0;
      return _go(NavTab.purchases);
    }
    switch (p) {
      case 'shop':
        purchasesTab.value = 0;
        _go(NavTab.purchases);
      case 'debt':
        _go(NavTab.debts);
      case 'bill':
        _go(NavTab.txns);
      case 'reports':
        _go(NavTab.reports);
      case 'zakat':
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ZakatScreen()));
      case 'budget':
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BudgetsScreen()));
      case 'reconcile':
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ReconcileScreen()));
      case 'update':
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const UpdateScreen()));
      case 'trip':
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TripScreen()));
    }
  }

  /// The prices found for the shopping list of [space].
  void _openPrices(String space) {
    final s = context.read<AppState>();
    Navigator.of(context).popUntil((r) => r.isFirst);
    if (space.isNotEmpty && space != s.listSpaceId && s.listSpaces.any((x) => x.id == space)) s.selectListSpace(space);
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PriceBasketScreen()));
  }

  static Widget _screen(NavTab t) => switch (t) {
    NavTab.txns => const TxnsScreen(),
    NavTab.debts => const DebtsScreen(),
    NavTab.purchases => const PurchasesScreen(),
    NavTab.freelance => const FreelanceScreen(),
    NavTab.reports => const ReportsScreen(),
  };

  /// Shows [t]: its tab when it is in the bottom bar, otherwise as a page.
  void _go(NavTab t) {
    final at = context.read<AppState>().navTabs.indexOf(t);
    if (at >= 0) {
      setState(() => _index = at + 1);
    } else {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => _screen(t)));
    }
  }

  StreamSubscription<Uri?>? _widgetClicks;

  /// Quick-add buttons on the home-screen widget open the add screen.
  void _fromWidget(Uri? uri) {
    if (uri == null || !mounted) return;
    if (uri.host == 'sms') {
      _openSms(uri.queryParameters['id']);
      return;
    }
    if (uri.host == 'prices') return _openPrices(PriceRunner.instance.spaceId);
    if (uri.host == 'shop') {
      Navigator.of(context).popUntil((r) => r.isFirst);
      purchasesTab.value = 0;
      return _go(NavTab.purchases);
    }
    if (uri.host != 'add') return;
    final kind = switch (uri.queryParameters['kind']) {
      'income' => TxnKind.income,
      'transfer' => TxnKind.transfer,
      _ => TxnKind.expense,
    };
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => AddTxnScreen(initialKind: kind)));
  }

  @override
  void dispose() {
    _widgetClicks?.cancel();
    Reminders.tapped.removeListener(_fromNotification);
    SharedIn.text.removeListener(_fromShare);
    SharedIn.files.removeListener(_fromSharedPdf);
    openTab.removeListener(_openTab);
    _stopForegroundChecks();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // A keyboard left "open" in the background can shrink the screen to its top half.
      FocusManager.instance.primaryFocus?.unfocus();
      SystemChannels.textInput.invokeMethod('TextInput.hide');
      final sync = context.read<SyncService>();
      final last = sync.lastSync;
      if (last == null || DateTime.now().difference(last) >= const Duration(minutes: 1)) {
        sync.sync(onlyReloadOnChange: true);
      }
      AutoBackup.runDaily(context.read<AppState>().db);
      _startForegroundChecks();
      BankInbox.refresh();
    } else {
      _stopForegroundChecks();
    }
  }

  static const _icons = {
    NavTab.txns: (Icons.list_alt_outlined, Icons.list_alt),
    NavTab.debts: (Icons.handshake_outlined, Icons.handshake),
    NavTab.purchases: (Icons.shopping_basket_outlined, Icons.shopping_basket),
    NavTab.freelance: (Icons.laptop_outlined, Icons.laptop),
    NavTab.reports: (Icons.bar_chart_outlined, Icons.bar_chart),
  };

  @override
  Widget build(BuildContext context) {
    final mode = context.select<AppState, (bool, bool, bool)>((s) => (s.loaded, s.modeChosen, s.simpleMode));
    if (mode.$1 && !mode.$2) return const WelcomeChoice();
    if (mode.$3) return PurchasesScreen.simple();
    final tabs = context.select<AppState, String>((s) => s.navTabs.map((t) => t.name).join(','));
    final nav = [for (final k in tabs.split(',')) NavTab.values.firstWhere((t) => t.name == k)];
    final last = nav.length + 1;
    if (_index > last) _index = 0;
    // Only the home, reports and more pages use the shared + button.
    final ownButton = _index > 0 && _index < last && nav[_index - 1] != NavTab.reports;
    // Back on any tab goes to the home page; back on the home page leaves the app.
    return PopScope(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _index != 0) setState(() => _index = 0);
      },
      child: Scaffold(
        body: IndexedStack(
          index: _index,
          children: [
            const HomeScreen(),
            for (final t in nav) KeyedSubtree(key: ValueKey(t), child: _screen(t)),
            const MoreScreen(),
          ],
        ),
        floatingActionButton: ownButton
            ? null
            : FloatingActionButton(
                heroTag: 'add-txn',
                tooltip: tr('إضافة عملية'),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AddTxnScreen())),
                child: const Icon(Icons.add),
              ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: (i) {
            HapticFeedback.selectionClick();
            setState(() => _index = i);
          },
          destinations: [
            NavigationDestination(
              icon: const Icon(Icons.home_outlined),
              selectedIcon: const Icon(Icons.home),
              label: tr('الرئيسية'),
            ),
            for (final t in nav)
              NavigationDestination(icon: Icon(_icons[t]!.$1), selectedIcon: Icon(_icons[t]!.$2), label: tr(t.label)),
            NavigationDestination(icon: const Icon(Icons.more_horiz), label: tr('المزيد')),
          ],
        ),
      ),
    );
  }
}
