import 'dart:async';

import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';

/// Covers the app with a lock screen when the fingerprint/PIN lock is on.
/// It locks at start and again after [idleLimit] without the owner touching the app
/// (in the foreground or away in another app). Leaving for a moment does not lock.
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
  static const idleLimit = Duration(minutes: 5);
  DateTime _lastActive = DateTime.now();
  DateTime? _authEndedAt;
  Timer? _idle;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
    _idle = Timer.periodic(const Duration(seconds: 20), (_) => _checkIdle(prompt: false));
  }

  @override
  void dispose() {
    _idle?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool get _idleTooLong => DateTime.now().difference(_lastActive) > idleLimit;

  /// Locks once the owner has not used the app for [idleLimit].
  void _checkIdle({required bool prompt}) {
    if (!mounted || _locked || _busy || !context.read<AppState>().lockEnabled || !_idleTooLong) return;
    setState(() {
      _locked = true;
      _covered = false;
    });
    if (prompt) _unlock();
  }

  /// The fingerprint dialog itself sends the app to the background and back;
  /// those events must not lock it again (that was the double prompt).
  bool get _authJustEnded =>
      _busy || (_authEndedAt != null && DateTime.now().difference(_authEndedAt!) < const Duration(seconds: 2));

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_authJustEnded) return;
    final enabled = context.read<AppState>().lockEnabled;
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused) {
      // Hide the content from the recent-apps view; it is shown again on return.
      if (enabled && !_covered) setState(() => _covered = true);
    } else if (state == AppLifecycleState.resumed) {
      _checkIdle(prompt: true);
      if (_covered) setState(() => _covered = false);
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
        _lastActive = DateTime.now();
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
        Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => _lastActive = DateTime.now(),
          child: Offstage(
            offstage: show,
            child: TickerMode(enabled: !show, child: widget.child),
          ),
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
