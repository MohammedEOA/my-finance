import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/bank_inbox.dart';
import '../state/app_state.dart';
import '../state/requests.dart';
import '../util/format.dart';
import 'widgets.dart';

/// «سجل الإشعارات»: what the app notified, with the time, and what is next.
class NotifLogScreen extends StatelessWidget {
  const NotifLogScreen({super.key});

  static IconData _icon(String kind) => switch (kind) {
    'shop' => Icons.shopping_cart_outlined,
    'debt' => Icons.handshake_outlined,
    'bill' => Icons.receipt_long_outlined,
    'budget' => Icons.pie_chart_outline,
    'sms' => Icons.sms_outlined,
    'update' => Icons.system_update_outlined,
    'zakat' => Icons.volunteer_activism_outlined,
    'reports' => Icons.bar_chart,
    _ => Icons.notifications_none,
  };

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('سجل الإشعارات')),
      body: FutureBuilder(
        future: s.notifHistory(),
        builder: (context, snap) {
          final h = snap.data;
          if (h == null) return const Center(child: CircularProgressIndicator());
          final sms = [
            for (final m in BankInbox.messages.value)
              NotifEntry('رسالة بنك: ${m.body.split('\n').first}', 'بانتظار التسجيل', m.at, 'sms'),
          ];
          final past = [...h.past, ...sms]..sort((a, b) => b.at.compareTo(a.at));
          if (past.isEmpty && h.next.isEmpty) {
            return const EmptyHint(icon: Icons.notifications_none, text: 'لم يصل أي إشعار بعد');
          }
          Widget tile(NotifEntry e, {bool next = false}) => ListTile(
            leading: Icon(_icon(e.kind)),
            title: Text(e.title),
            subtitle: Text(e.body, maxLines: 3, overflow: TextOverflow.ellipsis),
            trailing: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(formatShortDate(e.at), style: Theme.of(context).textTheme.bodySmall),
                Text(formatTime(e.at), style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          );
          return ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              if (h.next.isNotEmpty) ...[
                const _Header('القادمة'),
                for (final e in h.next.take(10)) tile(e, next: true),
                const Divider(),
              ],
              const _Header('وصلت'),
              for (final e in past) tile(e),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'يُحفظ السجل على هذا الجوال فقط. تذكيرات المواعيد تظهر هنا بموعدها المجدول.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final String text;
  const _Header(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
    child: Text(text, style: Theme.of(context).textTheme.titleSmall),
  );
}
