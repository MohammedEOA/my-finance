import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';

import '../util/format.dart';

/// A list kept by month: this month as it is, then «الأرشيف» with each
/// finished month folded under its name and year («نوفمبر 2026»), and the
/// months of earlier years folded under their year. [build] makes one
/// month's widgets, [summary] the line under a folded month.
List<Widget> monthArchive<T>(
  BuildContext context,
  List<T> items,
  DateTime Function(T) at,
  List<Widget> Function(List<T>) build, {
  String Function(List<T>)? summary,
  DateTime? now,
}) {
  final n = now ?? DateTime.now();
  final thisMonth = DateTime(n.year, n.month);
  final current = <T>[];
  final months = <DateTime, List<T>>{};
  for (final i in items) {
    final d = at(i);
    final m = DateTime(d.year, d.month);
    if (m.isBefore(thisMonth)) {
      (months[m] ??= []).add(i);
    } else {
      current.add(i);
    }
  }
  final keys = months.keys.toList()..sort((a, b) => b.compareTo(a));
  final theme = Theme.of(context);
  Widget month(DateTime m) {
    final list = months[m]!;
    return ExpansionTile(
      key: PageStorageKey('archive-${m.year}-${m.month}'),
      leading: const Icon(Icons.inventory_2_outlined),
      title: Text(formatMonth(m)),
      subtitle: Text(summary?.call(list) ?? '${list.length}'),
      children: build(list),
    );
  }

  final years = <int, List<DateTime>>{};
  for (final m in keys) {
    (years[m.year] ??= []).add(m);
  }
  return [
    ...build(current),
    if (keys.isNotEmpty) ...[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text('الأرشيف', style: theme.textTheme.titleSmall),
      ),
      for (final y in years.keys)
        if (y == n.year)
          for (final m in years[y]!) month(m)
        else
          ExpansionTile(
            key: PageStorageKey('archive-$y'),
            leading: const Icon(Icons.folder_outlined),
            title: Text('سنة $y'),
            subtitle: Text('${years[y]!.length} ${years[y]!.length > 2 && years[y]!.length < 11 ? 'أشهر' : 'شهر'}'),
            children: [for (final m in years[y]!) month(m)],
          ),
    ],
  ];
}

/// Picks a month from the archive: years, newest first, each with its months;
/// the months in [withRecords] stand out.
Future<DateTime?> pickArchiveMonth(BuildContext context, DateTime shown, {Set<DateTime> withRecords = const {}}) {
  final n = DateTime.now();
  final first = withRecords.isEmpty ? DateTime(n.year, 1) : withRecords.reduce((a, b) => a.isBefore(b) ? a : b);
  return showModalBottomSheet<DateTime>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.7),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Text('الأرشيف', style: Theme.of(c).textTheme.titleMedium),
            for (var y = n.year; y >= first.year; y--) ...[
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 4),
                child: Text('$y', style: Theme.of(c).textTheme.titleSmall),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var m = (y == n.year ? n.month : 12); m >= 1; m--)
                    if (!DateTime(y, m).isBefore(DateTime(first.year, first.month)))
                      ChoiceChip(
                        label: Text(formatMonth(DateTime(y, m)).split(' ').first),
                        selected: shown.year == y && shown.month == m,
                        avatar: withRecords.contains(DateTime(y, m)) ? null : const Icon(Icons.remove, size: 14),
                        onSelected: (_) => Navigator.pop(c, DateTime(y, m)),
                      ),
                ],
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
