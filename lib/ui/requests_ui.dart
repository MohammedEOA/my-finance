import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/purchases.dart';
import '../state/app_state.dart';
import '../state/requests.dart';
import '../util/format.dart';
import 'purchases_screen.dart';

/// «منذ 3 ساعات», «منذ يومين».
String sinceLabel(DateTime t, [DateTime? now]) {
  final d = (now ?? DateTime.now()).difference(t);
  if (d.inMinutes < 60) return 'منذ ${d.inMinutes < 2 ? 'دقيقة' : '${d.inMinutes} دقيقة'}';
  if (d.inHours < 24) {
    return switch (d.inHours) {
      1 => 'منذ ساعة',
      2 => 'منذ ساعتين',
      final h => 'منذ $h ساعات',
    };
  }
  return switch (d.inDays) {
    1 => 'منذ يوم',
    2 => 'منذ يومين',
    final n when n <= 10 => 'منذ $n أيام',
    final n => 'منذ $n يوماً',
  };
}

/// Home card: every request from the family, in every family space.
class FamilyRequestsCard extends StatelessWidget {
  const FamilyRequestsCard({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final all = s.allRequests;
    if (all.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final spaces = s.listSpaces;
    final late = all.where(s.isLate).length;
    void open(String spaceId) {
      s.selectListSpace(spaceId);
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PurchasesScreen()));
    }

    Widget item(ShopItem i) {
      final since = s.requestedSince(i.id);
      final isLate = s.isLate(i);
      return ListTile(
        dense: true,
        leading: Icon(
          isLate ? Icons.schedule : Icons.shopping_cart_outlined,
          color: isLate ? theme.colorScheme.error : null,
        ),
        title: Text(i.name + (i.wantQty > 1 ? ' × ${i.wantQty}' : '')),
        subtitle: Text(
          ['طلبه ${s.nameOf(i.requestedBy)}', if (since != null) sinceLabel(since)].join(' · '),
          style: isLate ? TextStyle(color: theme.colorScheme.error) : null,
        ),
        onTap: () => open(i.spaceId),
      );
    }

    final hour = s.requestRemindHour;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Row(
            children: [
              Expanded(child: Text('طلبات مشتريات من العائلة (${all.length})', style: theme.textTheme.titleMedium)),
              if (late > 0)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 4),
                  child: Text('$late متأخر', style: TextStyle(color: theme.colorScheme.error)),
                ),
            ],
          ),
        ),
        Card(
          child: Column(
            children: [
              for (final sp in spaces)
                if (all.where((i) => i.spaceId == sp.id).toList() case final mine when mine.isNotEmpty) ...[
                  if (spaces.length > 1)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.groups_outlined),
                      title: Text(sp.name, style: theme.textTheme.titleSmall),
                      subtitle: Text(
                        '${mine.length} من العائلة · '
                        '${s.allShopItems.where((i) => i.spaceId == sp.id && i.needed).length} في القائمة كلها',
                      ),
                      trailing: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [Text('افتح القائمة'), Icon(Icons.chevron_left)],
                      ),
                      onTap: () => open(sp.id),
                    ),
                  for (final i in mine) item(i),
                ],
              // Requests in a space that is no longer listed (rare).
              for (final i in all.where((i) => !spaces.any((sp) => sp.id == i.spaceId))) item(i),
              const Divider(height: 1),
              ListTile(
                dense: true,
                leading: Icon(hour == null ? Icons.notifications_off_outlined : Icons.notifications_active_outlined),
                title: Text(
                  hour == null
                      ? 'تذكير بالطلبات المتأخرة: متوقف'
                      : 'تذكير كل يوم ${_hourLabel(hour)} بما مضى عليه ${_lateLabel(s.lateAfterHours)}',
                ),
                trailing: const Icon(Icons.tune),
                onTap: () => showRequestReminderDialog(context),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

String _hourLabel(int h) => formatTime(DateTime(2000, 1, 1, h));

String _lateLabel(int hours) => switch (hours) {
  < 24 => '$hours ساعة',
  24 => 'يوم',
  48 => 'يومان',
  final h => '${h ~/ 24} أيام',
};

/// Sets when a request counts as late and the hour of the daily reminder.
Future<void> showRequestReminderDialog(BuildContext context) async {
  final s = context.read<AppState>();
  var on = s.requestRemindHour != null;
  var hour = s.requestRemindHour ?? 18;
  var late = s.lateAfterHours;
  const lateChoices = [3, 6, 12, 24, 48, 72, 168];
  if (!lateChoices.contains(late)) late = 24;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: const Text('تذكير بالطلبات المتأخرة'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('ذكّرني كل يوم'),
              value: on,
              onChanged: (v) => set(() => on = v),
            ),
            DropdownButtonFormField<int>(
              initialValue: late,
              decoration: const InputDecoration(labelText: 'يصبح الطلب متأخراً بعد'),
              items: [for (final h in lateChoices) DropdownMenuItem(value: h, child: Text(_lateLabel(h)))],
              onChanged: (v) => set(() => late = v ?? late),
            ),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              enabled: on,
              leading: const Icon(Icons.schedule),
              title: Text('وقت التذكير: ${_hourLabel(hour)}'),
              onTap: () async {
                final t = await showTimePicker(
                  context: ctx,
                  initialTime: TimeOfDay(hour: hour, minute: 0),
                );
                if (t != null) set(() => hour = t.hour);
              },
            ),
            Text(
              'يصلك إشعار واحد في هذا الوقت بالطلبات التي مضى عليها هذه المدة ولم تُشترَ، من كل المساحات العائلية.',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
        ],
      ),
    ),
  );
  if (ok != true) return;
  await s.setRequestReminder(hour: on ? hour : null, lateHours: late);
}
