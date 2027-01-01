import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:provider/provider.dart';

import '../services/bank_inbox.dart';
import '../services/reminders.dart';
import '../state/app_state.dart';
import '../state/requests.dart';
import '../util/format.dart';
import 'month_archive.dart';
import 'widgets.dart';

/// «سجل الإشعارات»: what the app notified, with the time, and what is next.
class NotifLogScreen extends StatefulWidget {
  const NotifLogScreen({super.key});

  @override
  State<NotifLogScreen> createState() => _NotifLogScreenState();
}

class _NotifLogScreenState extends State<NotifLogScreen> {
  bool _allNext = false;

  static IconData _icon(String kind) => switch (kind.split(':').first) {
    'shop' => Icons.shopping_cart_outlined,
    'prices' => Icons.price_check,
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
        future: Future.wait([s.notifHistory(), BankInbox.notifications()]),
        builder: (context, snap) {
          final data = snap.data;
          if (data == null) return const Center(child: CircularProgressIndicator());
          final h = data[0] as ({List<NotifEntry> past, List<NotifEntry> next});
          final sms = [
            for (final (title, at) in data[1] as List<(String, DateTime)>)
              NotifEntry(title, 'إشعار رسالة البنك', at, 'sms'),
          ];
          final past = [...h.past, ...sms]..sort((a, b) => b.at.compareTo(a.at));
          if (past.isEmpty && h.next.isEmpty) {
            return const EmptyHint(icon: Icons.notifications_none, text: 'لم يصل أي إشعار بعد');
          }
          Widget more(int total, bool all, VoidCallback onTap) => total <= 5
              ? const SizedBox.shrink()
              : TextButton(onPressed: onTap, child: Text(all ? 'أقل' : 'المزيد (${total - 5})'));
          Widget tile(NotifEntry e) => ListTile(
            leading: Icon(_icon(e.kind)),
            onTap: e.kind.startsWith('prices') ? () => Reminders.tapped.value = e.kind : null,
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
                for (final e in _allNext ? h.next : h.next.take(5)) tile(e),
                more(h.next.length, _allNext, () => setState(() => _allNext = !_allNext)),
                const Divider(),
              ],
              const _Header('وصلت'),
              ...monthArchive<NotifEntry>(
                context,
                past,
                (e) => e.at,
                (list) => [for (final e in list) tile(e)],
                summary: (l) => '${l.length} إشعار',
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'يُحفظ السجل على هذا الجوال فقط، ويبدأ من الإصدار 0.9.0. تذكيرات المواعيد تظهر هنا بموعدها المجدول.',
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
