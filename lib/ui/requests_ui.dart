import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:provider/provider.dart';

import '../data/purchases.dart';
import '../state/app_state.dart';
import '../state/prefs.dart';
import '../state/requests.dart';
import '../util/format.dart';
import 'all_lists_screen.dart';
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

/// Home card: every request from the family, in every family space: the
/// first 5 of each, and «رؤية الكل» shows the rest right here.
class FamilyRequestsCard extends StatefulWidget {
  const FamilyRequestsCard({super.key});

  @override
  State<FamilyRequestsCard> createState() => _FamilyRequestsCardState();
}

class _FamilyRequestsCardState extends State<FamilyRequestsCard> {
  static const _first = 5;
  final _open = <String>{}; // spaces shown in full

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final all = s.familyNeeds;
    if (all.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final spaces = s.listSpaces;
    final late = all.where(s.isLate).length;
    bool fromFamily(ShopItem i) => i.requestedBy.isNotEmpty && i.requestedBy != s.me;

    /// «افتح القائمة» goes to the purchases tab, on that space's shopping list.
    void openList(String spaceId) {
      s.selectListSpace(spaceId);
      purchasesTab.value = 0;
      openTab.value = NavTab.purchases;
    }

    Widget item(ShopItem i) {
      final since = s.requestedSince(i.id);
      final isLate = s.isLate(i); // mine too, once late
      return ListTile(
        dense: true,
        leading: Icon(
          isLate ? Icons.schedule : Icons.shopping_cart_outlined,
          color: isLate ? theme.colorScheme.error : null,
        ),
        title: Text(i.name + (i.wantQty > 1 ? ' × ${i.wantQty}' : '')),
        subtitle: Text(
          [
            fromFamily(i) ? 'طلبه ${s.nameOf(i.requestedBy)}' : 'أضفته أنت',
            if (since != null) sinceLabel(since),
          ].join(' · '),
          style: isLate ? TextStyle(color: theme.colorScheme.error) : null,
        ),
        onTap: () => openList(i.spaceId),
      );
    }

    List<Widget> group(String id, String? name, List<ShopItem> mine) {
      final full = _open.contains(id);
      final onList = mine.length;
      return [
        if (name != null)
          ListTile(
            dense: true,
            leading: const Icon(Icons.groups_outlined),
            title: Text(name, style: theme.textTheme.titleSmall),
            subtitle: Text('$onList في القائمة · ${mine.where(fromFamily).length} من العائلة'),
            trailing: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [Text('افتح القائمة'), Icon(Icons.chevron_left)],
            ),
            onTap: () => openList(id),
          ),
        for (final i in full ? mine : mine.take(_first)) item(i),
        if (mine.length > _first)
          TextButton.icon(
            onPressed: () => setState(() => full ? _open.remove(id) : _open.add(id)),
            icon: Icon(full ? Icons.expand_less : Icons.expand_more),
            label: Text(full ? 'عرض أقل' : 'رؤية الكل (${mine.length})'),
          ),
      ];
    }

    final hour = s.requestRemindHour;
    final orphans = all.where((i) => !spaces.any((sp) => sp.id == i.spaceId)).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Row(
            children: [
              Expanded(child: Text('طلبات مشتريات العائلة (${all.length})', style: theme.textTheme.titleMedium)),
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
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final sp in spaces)
                if (all.where((i) => i.spaceId == sp.id).toList() case final mine when mine.isNotEmpty)
                  ...group(sp.id, sp.name, mine),
              // Requests in a space that is no longer listed (rare).
              if (orphans.isNotEmpty) ...group('', null, orphans),
              const Divider(height: 1),
              ListTile(
                dense: true,
                leading: Icon(hour == null ? Icons.notifications_off_outlined : Icons.notifications_active_outlined),
                title: Text(
                  hour == null
                      ? 'تذكير يومي بالمشتريات: متوقف'
                      : s.remindAllNeeds
                      ? 'تذكير كل يوم ${_hourLabel(hour)} بكل المطلوب'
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
  var all = s.remindAllNeeds;
  var hour = s.requestRemindHour ?? 18;
  var late = s.lateAfterHours;
  const lateChoices = [3, 6, 12, 24, 48, 72, 168];
  if (!lateChoices.contains(late)) late = 24;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: const Text('تذكير يومي بالمشتريات'),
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
            RadioGroup<bool>(
              groupValue: all,
              onChanged: (v) => set(() => all = v ?? all),
              child: const Column(
                children: [
                  RadioListTile(contentPadding: EdgeInsets.zero, value: true, title: Text('بكل المطلوب في القائمة')),
                  RadioListTile(contentPadding: EdgeInsets.zero, value: false, title: Text('بالطلبات المتأخرة فقط')),
                ],
              ),
            ),
            if (!all)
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
              all ? 'يصلك إشعار واحد في هذا الوقت بكل ما في قوائم المساحات العائلية ولم يُشترَ بعد.' : 'يصلك إشعار واحد في هذا الوقت بالطلبات التي مضى عليها هذه المدة ولم تُشترَ، من كل المساحات العائلية.',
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
  await s.setRequestReminder(hour: on ? hour : null, lateHours: late, all: all);
}

/// Above a family's shopping list: requests waiting in the other family
/// lists, which this list does not show, with a tap to open that list.
class OtherListsRequests extends StatelessWidget {
  const OtherListsRequests({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final here = s.listSpaceId;
    final waiting = [
      for (final sp in s.listSpaces)
        if (sp.id != here) (sp, s.allRequests.where((i) => i.spaceId == sp.id && !isBrandLine(i.id)).toList()),
    ].where((x) => x.$2.isNotEmpty).toList();
    if (waiting.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        children: [
          for (final (sp, items) in waiting)
            Card(
              margin: const EdgeInsets.only(bottom: 4),
              color: theme.colorScheme.tertiaryContainer,
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.notifications_active_outlined),
                title: Text('${items.length == 1 ? 'طلب' : '${items.length} طلبات'} في قائمة «${sp.name}»'),
                subtitle: Text(
                  '${{for (final i in items) s.nameOf(i.requestedBy)}.join('، ')}: '
                  '${items.take(3).map((i) => i.name).join('، ')}${items.length > 3 ? '…' : ''}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Text('افتحها'),
                onTap: () => s.selectListSpace(sp.id),
              ),
            ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AllListsScreen())),
              icon: const Icon(Icons.view_list_outlined, size: 18),
              label: const Text('كل القوائم معاً'),
            ),
          ),
        ],
      ),
    );
  }
}
