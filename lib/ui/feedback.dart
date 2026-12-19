import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:flutter/services.dart';

/// Lets a message outlive the screen that caused it (a deleted record's
/// screen closes, the «تراجع» bar stays).
final messengerKey = GlobalKey<ScaffoldMessengerState>();

/// A light tick felt when something is saved or ticked.
void hapticOk() => HapticFeedback.lightImpact();

/// A stronger one for deletions.
void hapticDelete() => HapticFeedback.mediumImpact();

void showMessage(String text) {
  messengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));
}

/// Says what was deleted and offers to bring it back for a few seconds.
void showUndo(String text, Future<void> Function() undo) {
  hapticDelete();
  messengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 6),
        // With an action a snack bar stays until touched; this one leaves on its own.
        persist: false,
        action: SnackBarAction(label: tr('تراجع'), onPressed: () => undo()),
      ),
    );
}
