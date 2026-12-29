import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';
import '../util/bank_sms.dart';
import '../util/error_log.dart';

/// A bank message waiting to be recorded.
class BankMessage {
  final String id;
  final String sender;
  final String body;
  final DateTime at;
  final BankSms? parsed;

  /// The other bank's message of the same transfer between my accounts: this
  /// one is the money out, [twin] the money in. One record for both.
  final BankMessage? twin;
  const BankMessage(this.id, this.sender, this.body, this.at, this.parsed, {this.twin});
}

/// Bank text messages caught by the phone (Android side: BankSmsReceiver).
class BankInbox {
  static const _ch = MethodChannel('mali/sms');
  static final messages = ValueNotifier<List<BankMessage>>(const []);
  static final enabled = ValueNotifier<bool>(false);

  /// Whether money a message tells of was already recorded elsewhere (a trip's
  /// cash put in the bank, a transfer between accounts): such a message is not offered for recording.
  static bool Function(BankMessage m)? isRecorded;

  /// Whether the phone lets the app receive messages.
  static Future<bool> granted() async {
    try {
      final m = await _ch.invokeMapMethod<String, Object?>('status');
      enabled.value = m?['enabled'] == true;
      return m?['granted'] == true;
    } on MissingPluginException {
      return false;
    } catch (e, st) {
      logError('sms.status', e, st);
      return false;
    }
  }

  static Future<void> request() => _call('request');
  static Future<void> openSettings() => _call('openSettings');

  static Future<void> setEnabled(bool v) async {
    await _call('setEnabled', v);
    enabled.value = v;
    await refresh();
  }

  /// Reads what arrived, the newest first.
  static Future<void> refresh() async {
    try {
      await granted();
      final raw = await _ch.invokeMethod<String>('pending') ?? '[]';
      final previous = messages.value;
      final known = {for (final message in previous) message.id: message};
      final out = <BankMessage>[];
      final pairs = <String, String>{}; // found by BankPair when the second one came
      for (final o in jsonDecode(raw) as List) {
        final m = o as Map<String, dynamic>;
        final at = DateTime.fromMillisecondsSinceEpoch((m['at'] as num).toInt());
        final body = '${m['body']}';
        final id = '${m['id']}', sender = '${m['sender']}';
        if (m['pair'] is String) pairs[id] = m['pair'] as String;
        final before = known[id];
        out.add(
          before != null && before.sender == sender && before.body == body && before.at == at
              ? before
              : BankMessage(id, sender, body, at, parseBankSms(body, now: at)),
        );
      }
      for (final MapEntry(key: id, value: other) in pairs.entries) {
        final a = out.where((m) => m.id == id).firstOrNull, b = out.where((m) => m.id == other).firstOrNull;
        if (a?.parsed == null || b?.parsed == null) continue;
        final (spent, got) = a!.parsed!.kind == TxnKind.income ? (b!, a) : (a, b!);
        out
          ..remove(a)
          ..remove(b);
        final before = known[spent.id];
        out.add(
          before?.twin?.id == got.id
              ? before!
              : BankMessage(spent.id, spent.sender, spent.body, spent.at, spent.parsed, twin: got),
        );
      }
      out.sort((a, b) => b.at.compareTo(a.at));
      // Anything that is not a transaction (a code, an offer), or that is
      // already recorded (a trip's money), is not kept on the phone.
      final done = {
        for (final m in out)
          if (m.parsed == null || (isRecorded?.call(m) ?? false)) ...[m.id, ?m.twin?.id],
      };
      for (final id in done) {
        await _call('remove', id);
      }
      final remaining = [
        for (final m in out)
          if (!done.contains(m.id)) m,
      ];
      if (!listEquals(messages.value, remaining)) messages.value = remaining;
    } on MissingPluginException {
      // Not on Android (tests).
    } catch (e, st) {
      logError('sms.refresh', e, st);
    }
  }

  static Future<void> remove(String id) async {
    final m = byId(id);
    final ids = {id, ?m?.id, ?m?.twin?.id};
    messages.value = [
      for (final m in messages.value)
        if (!ids.contains(m.id)) m,
    ];
    for (final x in ids) {
      await _call('remove', x);
    }
  }

  /// Never keeps a message from [sender] again (its waiting ones go too).
  static Future<void> ignoreSender(String sender) async {
    messages.value = [
      for (final m in messages.value)
        if (m.sender.toLowerCase() != sender.toLowerCase()) m,
    ];
    await _call('ignoreSender', sender);
  }

  static Future<void> unignoreSender(String sender) => _call('unignoreSender', sender);

  /// Senders the owner chose to ignore.
  static Future<List<String>> ignoredSenders() async {
    try {
      final raw = await _ch.invokeMethod<String>('ignored') ?? '[]';
      return [for (final o in jsonDecode(raw) as List) '$o'];
    } on MissingPluginException {
      return const [];
    } catch (e, st) {
      logError('sms.ignored', e, st);
      return const [];
    }
  }

  /// The notifications shown for bank messages (title and time), oldest first.
  static Future<List<(String, DateTime)>> notifications() async {
    try {
      final raw = await _ch.invokeMethod<String>('notifs') ?? '[]';
      return [
        for (final o in jsonDecode(raw) as List)
          ('${(o as Map)['t']}', DateTime.fromMillisecondsSinceEpoch((o['at'] as num).toInt())),
      ];
    } on MissingPluginException {
      return const [];
    } catch (e, st) {
      logError('sms.notifs', e, st);
      return const [];
    }
  }

  static BankMessage? byId(String id) => messages.value.where((m) => m.id == id || m.twin?.id == id).firstOrNull;

  static Future<void> _call(String method, [Object? arg]) async {
    try {
      await _ch.invokeMethod<void>(method, arg);
    } on MissingPluginException {
      // Not on Android (tests).
    } catch (e, st) {
      logError('sms.$method', e, st);
    }
  }
}
