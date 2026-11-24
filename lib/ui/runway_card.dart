import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../state/runway.dart';
import '../util/format.dart';
import 'widgets.dart';

String _dayName(DateTime d) => DateFormat('EEEE d MMMM', 'ar').format(d);

String _inDays(int n) => switch (n) {
  0 => 'اليوم',
  1 => 'غداً',
  2 => 'بعد يومين',
  <= 10 => 'بعد $n أيام',
  _ => 'بعد $n يوماً',
};

/// «هل يكفيني الرصيد حتى الراتب؟»: the balance now against the payments with a
/// known day until the next income, with the usual spending kept apart as an estimate.
class RunwayCard extends StatefulWidget {
  const RunwayCard({super.key});

  @override
  State<RunwayCard> createState() => _RunwayCardState();
}

class _RunwayCardState extends State<RunwayCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final r = s.runway();
    final theme = Theme.of(context);
    final ok = r.enough;
    final color = ok ? incomeColor : expenseColor;
    Widget row(String a, int v, {Color? c, bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(a, style: bold ? const TextStyle(fontWeight: FontWeight.w700) : null),
          ),
          Text(
            formatMoney(v),
            style: TextStyle(color: c, fontWeight: bold ? FontWeight.w700 : null),
          ),
        ],
      ),
    );
    final outs = r.items.where((i) => i.amount < 0).length;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _open = !_open),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(ok ? Icons.check_circle_outline : Icons.warning_amber_rounded, color: color),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      r.until != null ? 'هل يكفيني الرصيد حتى ${r.untilName}؟' : 'هل يكفيني الرصيد حتى نهاية الشهر؟',
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                r.until != null
                    ? '${r.untilName} ${_inDays(r.days)} (${_dayName(r.until!)})'
                    : 'لا يوجد دخل متكرر مسجل، فالحساب حتى نهاية الشهر',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Text(
                ok
                    ? 'نعم يكفيك، ويتبقى قبله تقريباً ${formatMoney(r.end)}'
                    : r.lowest < 0
                    ? 'لا يكفيك: المدفوعات المعروفة وحدها تنزل رصيدك إلى ${formatMoney(r.lowest)}'
                    : 'يكفي المدفوعات المعروفة، لكن مع مصروفك المعتاد ينقصك ${formatMoney(-r.lowestAll)}',
                style: theme.textTheme.titleMedium?.copyWith(color: color),
              ),
              if (r.cause != null) ...[
                const SizedBox(height: 8),
                Text(
                  'أقل رصيد من المدفوعات المعروفة: ${formatMoney(r.lowest)} يوم ${_dayName(r.lowestDay)}، '
                  'بعد «${r.cause!.name}» (${formatMoney(-r.cause!.amount)})',
                  style: theme.textTheme.bodyMedium?.copyWith(color: r.lowest < 0 ? expenseColor : null),
                ),
              ],
              if (r.perDay > 0 && r.days > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'تستطيع صرف ${formatMoney(r.perDay)} يومياً تقريباً حتى ${r.until != null ? r.untilName : 'نهاية الشهر'}',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () => setState(() => _open = !_open),
                  icon: Icon(_open ? Icons.expand_less : Icons.expand_more),
                  label: Text(_open ? 'إخفاء التفاصيل' : 'التفاصيل والمدفوعات بتواريخها'),
                ),
              ),
              if (_open) ...[
                const SizedBox(height: 8),
                row('رصيدك الآن (كل الحسابات)', r.start),
                row(
                  '− مدفوعات تاريخها معروف${outs > 0 ? ' ($outs)' : ''}',
                  r.knownOut,
                  c: r.knownOut > 0 ? expenseColor : null,
                ),
                if (r.knownIn > 0) row('+ دخل آخر قبله', r.knownIn, c: incomeColor),
                row('− مصروفك المعتاد (تقدير)', r.estimate, c: r.estimate > 0 ? expenseColor : null),
                const Divider(),
                row(
                  r.until != null ? '= المتوقع قبل ${r.untilName}' : '= المتوقع نهاية الشهر',
                  r.end,
                  bold: true,
                  c: r.end < 0 ? expenseColor : null,
                ),
                const SizedBox(height: 8),
                for (final i in r.items)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 92,
                          child: Text(
                            i.late ? 'متأخر' : DateFormat('EEE d/M', 'ar').format(i.day),
                            style: theme.textTheme.bodySmall?.copyWith(color: i.late ? expenseColor : null),
                          ),
                        ),
                        Expanded(child: Text(i.name, overflow: TextOverflow.ellipsis)),
                        Text(
                          formatMoney(i.amount.abs()),
                          style: TextStyle(color: i.amount < 0 ? expenseColor : incomeColor),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
