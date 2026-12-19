import 'dart:convert';

import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:flutter/services.dart' show MethodChannel, MissingPluginException, rootBundle;
import 'package:ota_update/ota_update.dart';
import 'package:provider/provider.dart';

import '../services/updater.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'more_screen.dart' show appVersion;

/// Checks for a newer version and installs it from inside the app.
class UpdateScreen extends StatefulWidget {
  const UpdateScreen({super.key, this.initialUpdate, this.start = false});

  /// Starts the download as soon as the newer build is found («حدّث الآن»).
  final bool start;

  /// Already confirmed by the foreground check, so opening this page needs no second request.
  final UpdateInfo? initialUpdate;

  @override
  State<UpdateScreen> createState() => _UpdateScreenState();
}

class _UpdateScreenState extends State<UpdateScreen> with WidgetsBindingObserver {
  static const _window = MethodChannel('mali/window');
  bool _checking = false;

  /// The file is downloaded: the installer can be opened (again) without downloading.
  bool _downloaded = false;

  /// Downloaded while he was in another app: Android blocks the installer from the
  /// background, so it opens when he comes back.
  bool _installOnReturn = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _installOnReturn) {
      _installOnReturn = false;
      _openInstaller();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Opens the installer for the file already downloaded. False when there is none.
  Future<bool> _openInstaller() async {
    try {
      return await _window.invokeMethod<bool>('installApk') ?? false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  bool _checked = false;
  int _build = 0;
  double? _progress;
  String? _status;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Updater.currentBuild().then((b) => mounted ? setState(() => _build = b) : null);
    if (widget.initialUpdate == null) {
      _check();
    } else {
      _checked = true;
    }
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    final u = await Updater.check(context.read<AppState>().db, force: true);
    if (mounted) {
      setState(() {
        _checking = false;
        _checked = true;
      });
      if (widget.start && !_started && u != null) {
        _started = true;
        _install(u);
      }
    }
  }

  bool _started = false;

  void _install(UpdateInfo u) {
    setState(() {
      _progress = 0;
      _status = 'جارٍ التنزيل...';
    });
    try {
      OtaUpdate()
          .execute(u.url, destinationFilename: 'my-finance.apk')
          .listen(
            (e) {
              if (!mounted) return;
              setState(() {
                switch (e.status) {
                  case OtaStatus.DOWNLOADING:
                    _progress = (double.tryParse(e.value ?? '') ?? 0) / 100;
                    _status = 'جارٍ التنزيل...';
                  case OtaStatus.INSTALLING:
                  case OtaStatus.INSTALLATION_DONE:
                    _progress = null;
                    _downloaded = true;
                    _status = 'اكتمل التنزيل. اضغط «تحديث» في نافذة التثبيت.';
                    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) _installOnReturn = true;
                  case OtaStatus.PERMISSION_NOT_GRANTED_ERROR:
                    _progress = null;
                    _status = 'اسمح للتطبيق بتثبيت التطبيقات من الإعدادات ثم حاول مرة أخرى.';
                  default:
                    _progress = null;
                    _status = 'تعذّر التحديث. تأكد من الإنترنت وحاول مرة أخرى.';
                }
              });
            },
            onError: (_) {
              if (mounted) {
                setState(() {
                  _progress = null;
                  _status = 'تعذّر التحديث. تأكد من الإنترنت وحاول مرة أخرى.';
                });
              }
            },
          );
    } catch (_) {
      setState(() {
        _progress = null;
        _status = 'تعذّر التحديث.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ValueListenableBuilder<UpdateInfo?>(
      valueListenable: Updater.available,
      builder: (context, available, _) {
        final update = available ?? widget.initialUpdate;
        final required = Updater.reached && (update?.requiresUpdate(_build) ?? false);
        return PopScope(
          canPop: !required,
          child: _page(theme, update, required: required),
        );
      },
    );
  }

  Widget _page(ThemeData theme, UpdateInfo? u, {required bool required}) {
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !required,
        title: Text(required ? 'تحديث جديد' : 'تحديث التطبيق'),
        actions: [
          IconButton(
            tooltip: tr('سجل الإصدارات'),
            icon: const Icon(Icons.history),
            onPressed: () =>
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ReleaseHistoryScreen())),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Icon(u == null ? Icons.verified_outlined : Icons.system_update, size: 64, color: theme.colorScheme.primary),
          const SizedBox(height: 16),
          Text('نسختك الحالية: $appVersion', textAlign: TextAlign.center),
          const SizedBox(height: 8),
          if (_checking)
            const Center(child: CircularProgressIndicator())
          else if (u != null) ...[
            if (required)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  'هذا التحديث مهم، ثبّته لمتابعة استخدام التطبيق.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
              ),
            Text(
              u.version.isEmpty ? 'نسخة جديدة متاحة' : 'الإصدار ${u.version} متاح',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            ...[
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('ما الجديد', style: theme.textTheme.titleSmall),
                      const SizedBox(height: 8),
                      Text(u.nothingPublic ? 'تحسينات وإصلاحات لتجربة أفضل.' : u.shownNotes),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            if (_progress != null) LinearProgressIndicator(value: _progress == 0 ? null : _progress),
            if (_status != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(_status!, textAlign: TextAlign.center),
              ),
            FilledButton.icon(
              onPressed: _progress != null
                  ? null
                  : () async {
                      // Already downloaded: only the installer again (no second download).
                      if (_downloaded && await _openInstaller()) return;
                      if (mounted) _install(u);
                    },
              icon: Icon(_downloaded ? Icons.install_mobile : Icons.download),
              label: Text(_downloaded ? 'ثبّت التحديث' : 'تحديث الآن'),
            ),
            if (_progress != null && _progress! > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'يمكنك الانتقال لتطبيق آخر، ويكمل التنزيل وتظهر نافذة التثبيت حين تعود.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
              ),
            const SizedBox(height: 8),
            Text('تبقى بياناتك كما هي.', textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
          ] else if (_checked) ...[
            const Text('لديك أحدث نسخة.', textAlign: TextAlign.center),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: _check, child: const Text('تحقق مرة أخرى')),
            TextButton(onPressed: () => showWhatsNew(context), child: const Text('ما الجديد في هذه النسخة')),
          ],
        ],
      ),
    );
  }
}

/// A newer optional build: «حدّث الآن» (true) or «لاحقاً» (false).
class UpdateDialog extends StatelessWidget {
  const UpdateDialog(this.u, {super.key});
  final UpdateInfo u;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      icon: Icon(Icons.system_update, color: theme.colorScheme.primary),
      title: Text('تحديث جديد${u.version.isEmpty ? '' : ' ${u.version}'}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('ما الجديد', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            Text(u.nothingPublic ? 'تحسينات وإصلاحات لتجربة أفضل.' : u.shownNotes),
            const SizedBox(height: 12),
            Text('تبقى بياناتك كما هي.', style: theme.textTheme.bodySmall),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('لاحقاً')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('حدّث الآن')),
      ],
    );
  }
}

/// Notes starting with «§» are about the freelance work: shown (without the
/// mark) only to whom sees that section.
List<String> releaseNotes(List? raw, {required bool freelance}) => [
  for (final l in raw ?? const [])
    if (!'$l'.startsWith('§')) '$l' else if (freelance) '$l'.substring(1),
];

/// What changed in the installed version, from the notes shipped with it.
Future<List<String>> whatsNew({bool freelance = true}) async {
  try {
    final all = jsonDecode(await rootBundle.loadString('assets/whats_new.json')) as Map<String, dynamic>;
    return releaseNotes(all[appVersion] as List?, freelance: freelance);
  } catch (_) {
    return const [];
  }
}

Future<void> showWhatsNew(BuildContext context) async {
  final lines = await whatsNew(freelance: context.read<AppState>().freelanceVisible);
  if (lines.isEmpty || !context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.75),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          children: [
            Text('ما الجديد في نسخة $appVersion', style: Theme.of(c).textTheme.titleLarge),
            const SizedBox(height: 12),
            for (final l in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Icon(Icons.circle, size: 8, color: Theme.of(c).colorScheme.primary),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(l)),
                  ],
                ),
              ),
            FilledButton(onPressed: () => Navigator.pop(c), child: const Text('تمام')),
          ],
        ),
      ),
    ),
  );
}

/// One version of the app and what it brought.
class AppRelease {
  final String version;
  final DateTime? date;
  final List<String> items;
  const AppRelease(this.version, this.date, this.items);
}

int _cmpVersion(String a, String b) {
  final x = a.split('.').map(int.tryParse).toList(), y = b.split('.').map(int.tryParse).toList();
  for (var k = 0; k < 3; k++) {
    final d = (k < x.length ? x[k] ?? 0 : 0) - (k < y.length ? y[k] ?? 0 : 0);
    if (d != 0) return d;
  }
  return 0;
}

/// Every version since the first, newest first.
Future<List<AppRelease>> releaseHistory({bool freelance = true}) async {
  try {
    final notes = jsonDecode(await rootBundle.loadString('assets/whats_new.json')) as Map<String, dynamic>;
    final h = jsonDecode(await rootBundle.loadString('assets/history.json')) as Map<String, dynamic>;
    final dates = h['dates'] as Map<String, dynamic>;
    final older = h['older'] as Map<String, dynamic>;
    final versions = {...notes.keys, ...older.keys, ...dates.keys}.toList()..sort((a, b) => _cmpVersion(b, a));
    return [
      for (final v in versions)
        AppRelease(
          v,
          DateTime.tryParse('${dates[v] ?? ''}'),
          releaseNotes(notes[v] as List? ?? older[v] as List?, freelance: freelance),
        ),
    ].where((r) => r.items.isNotEmpty).toList();
  } catch (_) {
    return const [];
  }
}

/// «سجل الإصدارات»: each version with its date; tap one to see what it brought.
class ReleaseHistoryScreen extends StatelessWidget {
  const ReleaseHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('سجل الإصدارات')),
      body: FutureBuilder(
        future: releaseHistory(freelance: context.read<AppState>().freelanceVisible),
        builder: (context, snap) {
          final list = snap.data;
          if (list == null) return const Center(child: CircularProgressIndicator());
          return ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              for (final r in list)
                ExpansionTile(
                  key: PageStorageKey(r.version),
                  initiallyExpanded: r.version == appVersion,
                  leading: Icon(r.version == appVersion ? Icons.check_circle_outline : Icons.history),
                  title: Text('الإصدار ${r.version}${r.version == appVersion ? ' (المثبت)' : ''}'),
                  subtitle: r.date == null ? null : Text(formatShortDate(r.date!)),
                  childrenPadding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 12),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final l in r.items)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('•  '),
                            Expanded(child: Text(l)),
                          ],
                        ),
                      ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}
