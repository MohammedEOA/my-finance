import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';

import 'data/db.dart';
import 'services/auto_backup.dart';
import 'services/reminders.dart';
import 'services/home_widget_sync.dart';
import 'services/sync.dart';
import 'state/app_state.dart';
import 'ui/input_fixes.dart';
import 'ui/lock_gate.dart';
import 'ui/shell.dart';

/// Keeps the lock's state however the widgets above it change.
final _lockKey = GlobalKey();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ar');
  final db = await AppDatabase.open();
  final state = AppState(db);
  final reminders = Reminders();
  try {
    await reminders.init();
  } catch (_) {
    // Reminders are a convenience; the app must still open without them.
  }
  final widget = HomeWidgetSync();
  state.onChanged = (s) async {
    try {
      await reminders.sync(s);
    } catch (_) {}
    try {
      await widget.update(s);
    } catch (_) {}
  };
  state.onAlert = (title, body, [payload]) {
    reminders.showNow(title, body, payload: payload).catchError((_) {});
  };
  await state.runRecurring();
  await state.load();
  unawaited(AutoBackup.runDaily(db));

  final sync = SyncService(state);
  state.whoAmI = () => sync.username;
  if (cloudConfigured) {
    await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseAnonKey);
    await sync.init();
    state.onLocalEdit = sync.sync;
    unawaited(sync.sync());
  }

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: state),
        ChangeNotifierProvider.value(value: sync),
      ],
      child: const MyFinanceApp(),
    ),
  );
}

class MyFinanceApp extends StatelessWidget {
  const MyFinanceApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF00695C);
    return MaterialApp(
      title: 'مالي',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        colorSchemeSeed: seed,
        useMaterial3: true,
        inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
      ),
      darkTheme: ThemeData(
        colorSchemeSeed: seed,
        brightness: Brightness.dark,
        useMaterial3: true,
        inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
      ),
      // Keeps every screen (and its save buttons) above the phone's navigation bar.
      builder: (context, child) => ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: SafeArea(
          top: false,
          // The lock sits above every screen, so no page or sheet can show through it.
          child: InputFixes(
            child: LockGate(key: _lockKey, child: child!),
          ),
        ),
      ),
      home: const Shell(),
    );
  }
}
