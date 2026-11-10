import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';

import '../services/auto_backup.dart';
import '../services/sync.dart';
import '../state/app_state.dart';

import 'add_txn_screen.dart';
import 'debts_screen.dart';
import 'home_screen.dart';
import 'more_screen.dart';
import 'purchases_screen.dart';
import 'reports_screen.dart';
import 'txns_screen.dart';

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
    }
  }

  static const _pages = [HomeScreen(), TxnsScreen(), DebtsScreen(), PurchasesScreen(), ReportsScreen(), MoreScreen()];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: _index, children: _pages),
      // The transactions, debts and purchases tabs have their own add buttons.
      floatingActionButton: _index == 1 || _index == 2 || _index == 3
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
            icon: Icon(Icons.pie_chart_outline),
            selectedIcon: Icon(Icons.pie_chart),
            label: 'التقارير',
          ),
          NavigationDestination(icon: Icon(Icons.more_horiz), label: 'المزيد'),
        ],
      ),
    );
  }
}
