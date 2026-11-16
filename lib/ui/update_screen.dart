import 'package:flutter/material.dart';
import 'package:ota_update/ota_update.dart';
import 'package:provider/provider.dart';

import '../services/updater.dart';
import '../state/app_state.dart';
import 'more_screen.dart' show appVersion;

/// Checks for a newer version and installs it from inside the app.
class UpdateScreen extends StatefulWidget {
  const UpdateScreen({super.key});

  @override
  State<UpdateScreen> createState() => _UpdateScreenState();
}

class _UpdateScreenState extends State<UpdateScreen> {
  bool _checking = false;
  bool _checked = false;
  int _build = 0;
  double? _progress;
  String? _status;

  @override
  void initState() {
    super.initState();
    Updater.currentBuild().then((b) => mounted ? setState(() => _build = b) : null);
    _check();
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    await Updater.check(context.read<AppState>().db, force: true);
    if (mounted) {
      setState(() {
        _checking = false;
        _checked = true;
      });
    }
  }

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
                    _status = 'اضغط «تحديث» في نافذة التثبيت.';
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
    return Scaffold(
      appBar: AppBar(title: const Text('تحديث التطبيق')),
      body: ValueListenableBuilder<UpdateInfo?>(
        valueListenable: Updater.available,
        builder: (context, u, _) => ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Icon(u == null ? Icons.verified_outlined : Icons.system_update, size: 64, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text('النسخة الحالية: $appVersion${_build > 0 ? ' ($_build)' : ''}', textAlign: TextAlign.center),
            const SizedBox(height: 8),
            if (_checking)
              const Center(child: CircularProgressIndicator())
            else if (u != null) ...[
              Text(
                'نسخة جديدة متاحة: ${u.version.isEmpty ? '' : '${u.version} '}(${u.build})',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 16),
              if (_progress != null) LinearProgressIndicator(value: _progress == 0 ? null : _progress),
              if (_status != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(_status!, textAlign: TextAlign.center),
                ),
              FilledButton.icon(
                onPressed: _progress != null ? null : () => _install(u),
                icon: const Icon(Icons.download),
                label: const Text('تنزيل وتثبيت'),
              ),
              const SizedBox(height: 8),
              Text('بياناتك تبقى كما هي بعد التحديث.', textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
            ] else if (_checked) ...[
              const Text('لديك أحدث نسخة.', textAlign: TextAlign.center),
              const SizedBox(height: 16),
              OutlinedButton(onPressed: _check, child: const Text('تحقق مرة أخرى')),
            ],
          ],
        ),
      ),
    );
  }
}
