import 'data/models.dart' show TxnKind;
import 'services/bank_inbox.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide Text, InputDecoration;

import 'i18n/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';

import 'data/db.dart';
import 'i18n/data_translator.dart';
import 'mishwar/device.dart';
import 'mishwar/store.dart';
import 'services/auto_backup.dart';
import 'services/push.dart';
import 'services/reminders.dart';
import 'services/home_widget_sync.dart';
import 'services/sync.dart';
import 'state/app_state.dart';
import 'state/prefs.dart';
import 'state/requests.dart';
import 'ui/price_runner.dart';
import 'ui/feedback.dart';
import 'util/error_log.dart';
import 'ui/input_fixes.dart';
import 'ui/more_screen.dart' show loadAppVersion;
import 'ui/lock_gate.dart';
import 'ui/shell.dart';

/// Keeps the lock's state however the widgets above it change.
final _lockKey = GlobalKey();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ar');
  await initializeDateFormatting('en');
  await loadAppVersion();
  final db = await AppDatabase.open();
  // The language: the interface's English list, and what was translated before.
  try {
    Lang.loadUi(await rootBundle.loadString('assets/i18n/en.json'));
  } catch (e, st) {
    logError('lang', e, st);
  }
  await DataTranslator(db).attach();
  Lang.set(await db.getMeta('lang') ?? 'ar');
  ErrorLog.attach(await db.getMeta('error_log'), (json) => db.setMeta('error_log', json));
  // Errors nothing else caught are kept for More → سجل الأخطاء.
  final shown = FlutterError.onError;
  FlutterError.onError = (d) {
    logError('ui', d.exceptionAsString(), d.stack);
    shown?.call(d);
  };
  PlatformDispatcher.instance.onError = (e, st) {
    logError('app', e, st);
    return true;
  };
  final state = AppState(db);
  final reminders = Reminders();
  try {
    await reminders.init();
  } catch (e, st) {
    // Reminders are a convenience; the app must still open without them.
    logError('reminders.init', e, st);
  }
  final widget = HomeWidgetSync();
  Future<void> updateWidget(AppState s) async {
    try {
      await widget.update(s);
    } catch (e, st) {
      logError('widget', e, st);
    }
  }

  state.onWidgetPrivacyChanged = updateWidget;
  state.onChanged = (s) async {
    try {
      await reminders.sync(s);
    } catch (e, st) {
      logError('reminders', e, st);
    }
    await updateWidget(s);
  };
  state.onAlert = (title, body, [payload]) {
    reminders.showNow(title, body, payload: payload).catchError((Object e) => logError('notify', e));
    state.logNotif(title, body, payload).catchError((Object e) => logError('notif.log', e));
  };
  await state.runRecurring();
  await state.load();
  final trips = MishwarStore(db);
  // A trip's cash already recorded at «وصلت» is not asked about again when the bank's message comes.
  // Nor is a transfer between accounts already recorded, when the second bank's message comes.
  BankInbox.isRecorded = (m) =>
      state.transferInBank(m.parsed!, m.sender, m.at) ||
      (m.twin == null &&
          trips.tripMoneyInBank(
            m.id,
            m.parsed!.amount,
            m.parsed!.date ?? m.at,
            income: m.parsed!.kind != TxnKind.expense && !m.parsed!.withdrawal,
          ));
  MishwarStore.autoPickups = true;
  MishwarStore.onAlerts = (items) => reminders.scheduleTrip(items).catchError((Object e) => logError('trip.alerts', e));
  await trips.load();
  AppDatabase.onTripsFromCloud = () => unawaited(trips.load());
  await state.keepFreelanceIfUsed(hasTrips: !trips.isEmpty);
  await trips.seedJeddah().catchError((Object e) => logError('districts', e));
  unawaited(SharedIn.init());
  unawaited(AutoBackup.runDaily(db));

  final sync = SyncService(state);
  state.whoAmI = () => sync.username;
  if (cloudConfigured) {
    await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseAnonKey);
    await sync.init();
    state.onLocalEdit = sync.sync;
    unawaited(sync.sync());
    unawaited(Push.init(state, reminders));
  }

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: state),
        ChangeNotifierProvider.value(value: sync),
        ChangeNotifierProvider.value(value: trips),
      ],
      child: const MyFinanceApp(),
    ),
  );
}

/// The app's look: one seed colour, the Arabic typeface, soft cards.
ThemeData appTheme(Brightness b) {
  const seed = Color(0xFF00695C);
  final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: b);
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    fontFamily: 'Plex',
    inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    appBarTheme: AppBarTheme(
      centerTitle: false,
      titleTextStyle: TextStyle(fontFamily: 'Plex', fontSize: 20, fontWeight: FontWeight.w600, color: scheme.onSurface),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: FadeForwardsPageTransitionsBuilder()},
    ),
  );
}

const _window = MethodChannel('mali/window');

/// Blocks screenshots and hides the app's content in the recent-apps list.
Future<void> applySecureScreen(bool on) async {
  try {
    await _window.invokeMethod('secure', on);
  } on MissingPluginException {
    // Not on Android (tests).
  } catch (e, st) {
    logError('secure', e, st);
  }
}

class MyFinanceApp extends StatefulWidget {
  const MyFinanceApp({super.key});

  @override
  State<MyFinanceApp> createState() => _MyFinanceAppState();
}

class _MyFinanceAppState extends State<MyFinanceApp> {
  bool? _secure;

  @override
  Widget build(BuildContext context) {
    final (mode, secure, _) = context.select<AppState, (ThemeMode, bool, bool)>(
      (s) => (s.themeMode, s.secureScreen, s.hideAmounts),
    );
    if (_secure != secure) {
      _secure = secure;
      applySecureScreen(secure);
    }
    return ValueListenableBuilder<String>(
      valueListenable: Lang.code,
      builder: (context, lang, _) => _app(context, lang, mode),
    );
  }

  Widget _app(BuildContext context, String lang, ThemeMode mode) {
    return MaterialApp(
      // A new language builds every screen again.
      key: ValueKey(lang),
      title: lang == 'en' ? 'My Finance' : 'مالي',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: messengerKey,
      locale: Locale(lang),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      themeMode: mode,
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      // Keeps every screen (and its save buttons) above the phone's navigation bar.
      builder: (context, child) => ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: SafeArea(
          top: false,
          // The lock sits above every screen, so no page or sheet can show through it.
          child: InputFixes(
            child: PriceRunnerHost(child: LockGate(key: _lockKey, child: child!)),
          ),
        ),
      ),
      home: const Shell(),
    );
  }
}
