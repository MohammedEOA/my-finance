import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';

import '../services/auto_backup.dart';
import '../services/reminders.dart';
import '../services/sync.dart';
import '../services/updater.dart';
import '../state/app_state.dart';

import 'add_txn_screen.dart';
import 'budgets_screen.dart';
import 'debts_screen.dart';
import 'home_screen.dart';
import 'more_screen.dart';
import 'purchases_screen.dart';
import 'freelance_screen.dart';
import 'txns_screen.dart';
import 'update_screen.dart';

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int _index = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Pick up changes made by family members while the app is open.
    HomeWidget.initiallyLaunchedFromHomeWidget().then(_fromWidget);
    _widgetClicks = HomeWidget.widgetClicked.listen(_fromWidget);
    _timer = Timer.periodic(const Duration(minutes: 5), (_) => context.read<SyncService>().sync());
    Reminders.tapped.addListener(_fromNotification);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fromNotification();
      _checkUpdate();
    });
  }

  /// Tells the owner once about each new version (checked every few hours).
  void _checkUpdate() {
    final s = context.read<AppState>();
    Updater.check(
      s.db,
      notify: (u) => s.onAlert?.call(
        'تحديث جديد لتطبيق مالي',
        'النسخة ${u.version.isEmpty ? u.build : u.version} جاهزة. اضغط للتحديث من داخل التطبيق.',
        'update',
      ),
    );
  }

  /// A tapped notification opens the tab it is about.
  void _fromNotification() {
    final p = Reminders.tapped.value;
    if (p == null || !mounted) return;
    Reminders.tapped.value = null;
    Navigator.of(context).popUntil((r) => r.isFirst);
    switch (p) {
      case 'shop':
        purchasesTab.value = 0;
        setState(() => _index = 3);
      case 'debt':
        setState(() => _index = 2);
      case 'bill':
        setState(() => _index = 1);
      case 'budget':
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BudgetsScreen()));
      case 'update':
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const UpdateScreen()));
    }
  }

  StreamSubscription<Uri?>? _widgetClicks;

  /// Quick-add buttons on the home-screen widget open the add screen.
  void _fromWidget(Uri? uri) {
    if (uri == null || uri.host != 'add' || !mounted) return;
    final kind = uri.queryParameters['kind'] == 'income' ? TxnKind.income : TxnKind.expense;
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => AddTxnScreen(initialKind: kind)));
  }

  @override
  void dispose() {
    _widgetClicks?.cancel();
    Reminders.tapped.removeListener(_fromNotification);
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // A keyboard left "open" in the background can shrink the screen to its top half.
      FocusManager.instance.primaryFocus?.unfocus();
      SystemChannels.textInput.invokeMethod('TextInput.hide');
      context.read<SyncService>().sync();
      AutoBackup.runDaily(context.read<AppState>().db);
      _checkUpdate();
    }
  }

  static const _pages = [HomeScreen(), TxnsScreen(), DebtsScreen(), PurchasesScreen(), FreelanceScreen(), MoreScreen()];

  @override
  Widget build(BuildContext context) {
    final mode = context.select<AppState, (bool, bool, bool)>((s) => (s.loaded, s.modeChosen, s.simpleMode));
    if (mode.$1 && !mode.$2) return const WelcomeChoice();
    if (mode.$3) return PurchasesScreen.simple();
    return Scaffold(
      body: IndexedStack(index: _index, children: _pages),
      // The transactions, debts, purchases and freelance tabs have their own add buttons.
      floatingActionButton: _index >= 1 && _index <= 4
          ? null
          : FloatingActionButton(
              heroTag: 'add-txn',
              tooltip: 'إضافة عملية',
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AddTxnScreen())),
              child: const Icon(Icons.add),
            ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'الرئيسية'),
          NavigationDestination(
            icon: Icon(Icons.list_alt_outlined),
            selectedIcon: Icon(Icons.list_alt),
            label: 'العمليات',
          ),
          NavigationDestination(
            icon: Icon(Icons.handshake_outlined),
            selectedIcon: Icon(Icons.handshake),
            label: 'الديون',
          ),
          NavigationDestination(
            icon: Icon(Icons.shopping_basket_outlined),
            selectedIcon: Icon(Icons.shopping_basket),
            label: 'المشتريات',
          ),
          NavigationDestination(
            icon: Icon(Icons.laptop_outlined),
            selectedIcon: Icon(Icons.laptop),
            label: 'العمل الحر',
          ),
          NavigationDestination(icon: Icon(Icons.more_horiz), label: 'المزيد'),
        ],
      ),
    );
  }
}
