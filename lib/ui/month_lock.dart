import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../state/month_close.dart';
import '../util/format.dart';
import 'widgets.dart';

/// An operation of a closed month can't be changed or deleted: says so and
/// offers the screen where the month is opened again. True when it may go on.
Future<bool> mayTouch(BuildContext context, Txn t) =>
    mayTouchAt(context, [t.accountId, t.toAccountId], t.date, what: 'هذه العملية');

/// Like [mayTouch] for what [accounts] recorded on [date] (a trip's records, say).
Future<bool> mayTouchAt(
  BuildContext context,
  Iterable<String?> accounts,
  DateTime date, {
  String what = 'هذه العملية',
}) async {
  final s = context.read<AppState>();
  final a = s.closedAccountFor(accounts, date);
  if (a == null) return true;
  await showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('$what في شهر مقفل'),
      content: Text(
        '${formatMonth(date)} مقفل لحساب ${a.name} بعد مطابقته، فلا تُعدّل عملياته ولا تُحذف. '
        'إذا احتجت لذلك افتح الإقفال من «المزيد ← الأشهر المقفلة».',
      ),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.pop(c);
            Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ClosedMonthsScreen()));
          },
          child: const Text('الأشهر المقفلة'),
        ),
        FilledButton(onPressed: () => Navigator.pop(c), child: const Text('حسناً')),
      ],
    ),
  );
  return false;
}

/// A new (or moved) operation dated in a closed month: offers the first open
/// day of that account instead, so a late bank message is not lost. Returns
/// the date to save with, or null to stop.
Future<DateTime?> openDateFor(BuildContext context, Iterable<String?> accounts, DateTime date) async {
  final s = context.read<AppState>();
  final a = s.closedAccountFor(accounts, date);
  if (a == null) return date;
  var open = s.firstOpenDay(a.id);
  for (final id in accounts) {
    if (id != null && s.firstOpenDay(id).isAfter(open)) open = s.firstOpenDay(id);
  }
  final moved = DateTime(open.year, open.month, open.day, date.hour, date.minute);
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('${formatMonth(date)} مقفل'),
      content: Text(
        'أقفلت ${formatMonth(date)} لحساب ${a.name} بعد مطابقته. '
        'أسجّلها بتاريخ ${formatShortDate(moved)} (أول يوم مفتوح)، أو تلغي وتفتح الإقفال من «المزيد ← الأشهر المقفلة»؟',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text('سجّلها في ${formatShortDate(moved)}')),
      ],
    ),
  );
  return ok == true ? moved : null;
}

/// «الأشهر المقفلة»: each account's closed months, and opening the last one again.
class ClosedMonthsScreen extends StatelessWidget {
  const ClosedMonthsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final closed = [
      for (final a in s.accounts)
        if (s.closedThrough(a.id) case final m?) (a, m),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('الأشهر المقفلة')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'الشهر يُقفل من «مطابقة كشف البنك» بعد مطابقته، فلا تُضاف عملية إليه ولا تُعدّل أو تُحذف. '
              'افتح آخر شهر مقفل لحساب إذا احتجت لتصحيحه، ثم أقفله من جديد بعد المطابقة.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          if (closed.isEmpty) const EmptyHint(icon: Icons.lock_open_outlined, text: 'لم يُقفل أي شهر بعد'),
          for (final (a, m) in closed)
            ListTile(
              leading: const Icon(Icons.lock_outline),
              title: Text(a.name),
              subtitle: Text('مقفل حتى نهاية ${formatMonth(m)}'),
              trailing: TextButton(
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: Text('فتح ${formatMonth(m)}؟'),
                      content: Text(
                        'تصبح عمليات ${formatMonth(m)} لحساب ${a.name} قابلة للتعديل، وتحتاج لمطابقته وإقفاله من جديد.',
                      ),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
                        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('افتحه')),
                      ],
                    ),
                  );
                  if (ok == true) await s.reopenMonth(a.id);
                },
                child: Text('افتح ${formatMonth(m)}'),
              ),
            ),
        ],
      ),
    );
  }
}
