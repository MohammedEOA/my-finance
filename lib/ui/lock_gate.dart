import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:local_auth/local_auth.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';

/// Covers the app with a lock screen when the fingerprint/PIN lock is on.
/// It asks when the app opens and when the owner comes back after being away
/// (in another app or with the screen off) for longer than the chosen time.
/// Using the app, however long, never locks it.
/// It wraps the whole navigator, so open pages and sheets stay hidden under it
/// (and stay open after unlocking). While the app is in the background its
/// content is covered too, so it never shows in the recent-apps view.
class LockGate extends StatefulWidget {
  final Widget child;
  const LockGate({super.key, required this.child});

  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> with WidgetsBindingObserver {
  final _auth = LocalAuthentication();
  bool _locked = true;
  bool _busy = false;
  bool _covered = false;
  DateTime? _awaySince;
  DateTime? _authEndedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _atStart());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Android may close the app while it is in the background; when it is
  /// reopened within the lock time, it does not ask again.
  Future<void> _atStart() async {
    final s = context.read<AppState>();
    if (!s.lockEnabled) return _unlock();
    final away = await s.lockAwayAt();
    if (away != null && DateTime.now().difference(away) < s.lockAfter) {
      if (mounted) setState(() => _locked = false);
      return;
    }
    await _unlock();
  }

  /// The fingerprint dialog itself sends the app to the background and back;
  /// those events must not lock it again (that was the double prompt).
  bool get _authJustEnded =>
      _busy || (_authEndedAt != null && DateTime.now().difference(_authEndedAt!) < const Duration(seconds: 2));

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_authJustEnded) return;
    final s = context.read<AppState>();
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused) {
      if (!_locked) {
        // The latest moment it left (a missed "resumed" never leaves an old time behind).
        _awaySince = DateTime.now();
        s.markAway(_awaySince!);
      }
      // Hide the content from the recent-apps view; it is shown again on return.
      if (s.lockEnabled && !_covered) setState(() => _covered = true);
    } else if (state == AppLifecycleState.resumed) {
      final away = _awaySince;
      _awaySince = null;
      if (s.lockEnabled && !_locked && away != null && DateTime.now().difference(away) >= s.lockAfter) {
        setState(() {
          _locked = true;
          _covered = false;
        });
        _unlock();
      } else if (_covered) {
        setState(() => _covered = false);
      }
    }
  }

  Future<void> _unlock() async {
    if (!context.read<AppState>().lockEnabled) {
      setState(() => _locked = false);
      return;
    }
    if (_busy) return;
    _busy = true;
    try {
      final ok = await _auth.authenticate(
        localizedReason: 'افتح تطبيق مالي',
        biometricOnly: false, // falls back to the phone's PIN or pattern
        persistAcrossBackgrounding: true,
      );
      if (ok && mounted) {
        setState(() {
          _locked = false;
          _covered = false;
        });
      }
    } catch (_) {
      // No biometrics or screen lock set up on the phone: do not lock the owner out.
      if (mounted && !await _auth.isDeviceSupported()) setState(() => _locked = false);
    } finally {
      _busy = false;
      _authEndedAt = DateTime.now();
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = context.select<AppState, bool>((s) => s.lockEnabled);
    final show = enabled && (_locked || _covered);
    final theme = Theme.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        // Kept alive underneath, but never painted or touchable while locked.
        Offstage(
          offstage: show,
          child: TickerMode(enabled: !show, child: widget.child),
        ),
        if (show) _lockScreen(theme),
      ],
    );
  }

  Widget _lockScreen(ThemeData theme) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock_outline, size: 72, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text('مالي مقفل', style: theme.textTheme.headlineSmall),
            const SizedBox(height: 24),
            if (_locked)
              FilledButton.icon(onPressed: _unlock, icon: const Icon(Icons.fingerprint), label: const Text('فتح')),
          ],
        ),
      ),
    );
  }
}

/// Asks for the fingerprint once before turning the lock on, so the owner
/// knows it works on this phone.
Future<String?> verifyLockAvailable() async {
  final auth = LocalAuthentication();
  try {
    if (!await auth.isDeviceSupported()) return 'جوالك لا يدعم القفل، أو لا يوجد قفل شاشة مفعّل فيه';
    final ok = await auth.authenticate(localizedReason: 'تأكيد تفعيل القفل', biometricOnly: false);
    return ok ? null : 'لم يتم التأكيد';
  } catch (e) {
    return 'تعذّر تفعيل القفل: $e';
  }
}
