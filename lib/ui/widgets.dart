import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'add_txn_screen.dart';
import 'debt_detail_screen.dart';
import 'month_archive.dart';

const incomeColor = Color(0xFF2E7D32);
const expenseColor = Color(0xFFC62828);

/// Neither income nor expense: transfers and debt movements.
const neutralColor = Color(0xFF546E7A);

/// An amount: digits of equal width (so columns line up), small halalas, and
/// one colour per kind everywhere. Shows dots while amounts are hidden.
class AmountText extends StatelessWidget {
  final int halalas;
  final TxnKind? kind;
  final TextStyle? style;
  const AmountText(this.halalas, {super.key, this.kind, this.style});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = switch (kind) {
      TxnKind.income => dark ? const Color(0xFF81C784) : incomeColor,
      TxnKind.expense => dark ? const Color(0xFFEF9A9A) : expenseColor,
      TxnKind.debtIn || TxnKind.debtOut || TxnKind.transfer => dark ? const Color(0xFFB0BEC5) : neutralColor,
      null => null,
    };
    final sign = switch (kind) {
      TxnKind.income || TxnKind.debtIn => '+',
      TxnKind.expense || TxnKind.debtOut => '−',
      _ => '',
    };
    final base = DefaultTextStyle.of(context).style
        .merge(style)
        .copyWith(color: color, fontWeight: FontWeight.w600, fontFeatures: const [FontFeature.tabularFigures()]);
    if (amountsHidden) return Text('••••', style: base);
    final text = formatMoney(halalas, withCurrency: false);
    final dot = text.indexOf('.');
    final whole = dot < 0 ? text : text.substring(0, dot);
    final cents = dot < 0 ? '' : text.substring(dot);
    final small = base.copyWith(fontSize: (base.fontSize ?? 14) * 0.72, fontWeight: FontWeight.w500);
    return Text.rich(
      TextSpan(
        children: [
          // Kept left-to-right as one piece, so the sign stays in front of the digits.
          TextSpan(text: '\u2066$sign$whole'),
          TextSpan(text: '$cents\u2069', style: small),
          TextSpan(text: ' ر.س', style: small),
        ],
      ),
      textDirection: TextDirection.rtl,
      style: base,
      maxLines: 1,
    );
  }
}

class CategoryAvatar extends StatelessWidget {
  final String icon;
  final int color;
  const CategoryAvatar({super.key, required this.icon, required this.color});

  @override
  Widget build(BuildContext context) => CircleAvatar(
    backgroundColor: Color(color).withValues(alpha: 0.15),
    child: Icon(iconFor(icon), color: Color(color)),
  );
}

class TxnTile extends StatelessWidget {
  final Txn txn;

  /// The account whose balance is shown under the amount (the filtered one).
  final String? balanceOf;
  const TxnTile(this.txn, {super.key, this.balanceOf});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final account = s.account(txn.accountId);
    Widget leading;
    String title;
    String subtitle;
    final debt = s.debt(txn.debtId);
    if (debt != null) {
      final owed = debt.direction == DebtDirection.owedToMe;
      final isPayment = txn.kind == debt.paymentKind;
      leading = const CircleAvatar(child: Icon(Icons.handshake_outlined));
      title = isPayment
          ? (owed ? 'تحصيل دين من ${debt.person}' : 'سداد دين لـ ${debt.person}')
          : (owed ? 'إقراض ${debt.person}' : 'اقتراض من ${debt.person}');
      subtitle = account?.name ?? '';
    } else if (txn.kind == TxnKind.transfer) {
      leading = const CircleAvatar(child: Icon(Icons.swap_horiz));
      title = 'تحويل';
      subtitle = '${account?.name ?? '؟'} ← ${s.account(txn.toAccountId)?.name ?? '؟'}';
    } else {
      final c = s.category(txn.categoryId);
      leading = CategoryAvatar(icon: c?.icon ?? 'other_out', color: c?.color ?? 0xFF9E9E9E);
      title = c?.name ?? 'غير مصنف';
      subtitle = account?.name ?? '';
    }
    if (txn.note.isNotEmpty) subtitle = '$subtitle · ${txn.note}';
    if (txn.receipt != null) subtitle = '📎 $subtitle';
    final tile = ListTile(
      leading: leading,
      title: Text(title),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
          Row(
            children: [
              Flexible(
                child: Text(
                  [
                    formatShortDate(txn.date),
                    ?txnTime(txn),
                    if (txn.otherMonth) 'يُحسب لـ${formatMonth(txn.month)}',
                  ].join(' · '),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.outline),
                ),
              ),
              if (s.feeOf(txn.id) case final fee?) ...[const SizedBox(width: 6), FeeBadge(fee)],
            ],
          ),
        ],
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          AmountText(txn.amount, kind: txn.kind, style: Theme.of(context).textTheme.titleSmall),
          if (s.balanceAfter(txn, accountId: balanceOf) case final bal?)
            Text(
              formatMoney(bal),
              textDirection: TextDirection.rtl,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.outline),
            ),
        ],
      ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => debt != null ? DebtDetailScreen(debtId: debt.id) : AddTxnScreen(existing: txn),
        ),
      ),
    );
    return tile;
  }
}

class EmptyHint extends StatelessWidget {
  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onAction;
  const EmptyHint({super.key, required this.icon, required this.text, this.action, this.onAction});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 132,
            height: 112,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned(
                  right: 6,
                  top: 4,
                  child: CircleAvatar(radius: 14, backgroundColor: scheme.tertiaryContainer),
                ),
                Positioned(
                  left: 10,
                  bottom: 6,
                  child: CircleAvatar(radius: 9, backgroundColor: scheme.secondaryContainer),
                ),
                CircleAvatar(
                  radius: 44,
                  backgroundColor: scheme.primaryContainer,
                  child: Icon(icon, size: 44, color: scheme.onPrimaryContainer),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          if (action != null) ...[
            const SizedBox(height: 16),
            FilledButton.tonal(onPressed: onAction, child: Text(action!)),
          ],
        ],
      ),
    );
  }
}

/// Month switcher used by the transactions and reports screens.
class MonthBar extends StatelessWidget {
  final DateTime month;
  final ValueChanged<DateTime> onChanged;

  /// Months with records: a tap on the month's name opens the archive with them.
  final Set<DateTime>? archive;
  const MonthBar({super.key, required this.month, required this.onChanged, this.archive});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final isCurrent = month.year == now.year && month.month == now.month;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          tooltip: tr('الشهر السابق'),
          icon: const Icon(Icons.chevron_right),
          onPressed: () => onChanged(DateTime(month.year, month.month - 1)),
        ),
        if (archive == null)
          Text(formatMonth(month), style: Theme.of(context).textTheme.titleMedium)
        else
          TextButton.icon(
            onPressed: () async {
              final m = await pickArchiveMonth(context, month, withRecords: archive!);
              if (m != null) onChanged(m);
            },
            icon: const Icon(Icons.inventory_2_outlined, size: 18),
            label: Text(formatMonth(month), style: Theme.of(context).textTheme.titleMedium),
          ),
        IconButton(
          tooltip: tr('الشهر التالي'),
          icon: const Icon(Icons.chevron_left),
          onPressed: isCurrent ? null : () => onChanged(DateTime(month.year, month.month + 1)),
        ),
      ],
    );
  }
}

/// Tapping anywhere in an amount field puts the cursor after the last digit,
/// so the delete key always works (even when tapping the empty part).
void cursorToEnd(TextEditingController c) {
  c.selection = TextSelection.collapsed(offset: c.text.length);
}

enum UnsavedChoice { save, discard }

/// Asked when leaving a form with changes: save, discard, or keep editing (null).
Future<UnsavedChoice?> askUnsaved(BuildContext context) => showDialog<UnsavedChoice>(
  context: context,
  builder: (c) => AlertDialog(
    title: const Text('لديك تعديلات لم تُحفظ'),
    content: const Text('هل تريد حفظها قبل الخروج؟'),
    actions: [
      TextButton(onPressed: () => Navigator.pop(c), child: const Text('متابعة التعديل')),
      TextButton(onPressed: () => Navigator.pop(c, UnsavedChoice.discard), child: const Text('خروج دون حفظ')),
      FilledButton(onPressed: () => Navigator.pop(c, UnsavedChoice.save), child: const Text('حفظ')),
    ],
  ),
);

/// A small ⓘ that explains how the number beside it is worked out.
class InfoButton extends StatelessWidget {
  final String title;
  final List<String> lines;
  const InfoButton({super.key, required this.title, required this.lines});

  @override
  Widget build(BuildContext context) => IconButton(
    visualDensity: VisualDensity.compact,
    tooltip: tr('كيف حُسب؟'),
    icon: Icon(Icons.info_outline, size: 18, color: Theme.of(context).colorScheme.outline),
    onPressed: () => showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [for (final l in lines) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(l))],
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('فهمت'))],
      ),
    ),
  );
}

/// A small mark on a transaction that a bank transfer fee was recorded with it.
class FeeBadge extends StatelessWidget {
  final int fee;
  const FeeBadge(this.fee, {super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: 'سُجلت معها رسوم تحويل ${formatMoney(fee)} كمصروف منفصل',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(color: scheme.secondaryContainer, borderRadius: BorderRadius.circular(8)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.account_balance_outlined, size: 12, color: scheme.onSecondaryContainer),
            const SizedBox(width: 3),
            Text(
              'رسوم ${formatMoney(fee, withCurrency: false)}',
              style: TextStyle(fontSize: 11, color: scheme.onSecondaryContainer),
            ),
          ],
        ),
      ),
    );
  }
}

/// «دُفع بتحويل بنكي»: records the bank's fee with it as an expense.
class FeeChip extends StatelessWidget {
  final int? fee;
  final bool selected;
  final ValueChanged<bool> onChanged;
  const FeeChip({super.key, required this.fee, required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: FilterChip(
      avatar: const Icon(Icons.account_balance_outlined, size: 18),
      label: Text('بتحويل بنكي${fee == null ? '' : ' (رسوم ${formatMoney(fee!)})'}'),
      selected: selected,
      onSelected: onChanged,
    ),
  );
}

/// The time of a transaction: the one it happened at (from a bank message, or
/// when the form was opened); when only a day was picked, the time it was saved.
/// The hour of an operation: its own, else when it was recorded.
String? txnTime(Txn t) {
  final d = t.date;
  if (d.hour != 0 || d.minute != 0) return formatTime(d);
  return t.createdAt == null ? null : formatTime(t.createdAt!);
}

/// «الساعة» under a date: the hour of a money record (none set: «بدون ساعة»).
class TimeTile extends StatelessWidget {
  final DateTime value;
  final ValueChanged<DateTime> onChanged;
  const TimeTile({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final none = value.hour == 0 && value.minute == 0;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.schedule),
      title: Text(none ? 'بدون ساعة' : formatTime(value)),
      subtitle: const Text('الساعة'),
      onTap: () async {
        final t = await showTimePicker(
          context: context,
          initialTime: TimeOfDay.fromDateTime(none ? DateTime.now() : value),
        );
        if (t != null) onChanged(DateTime(value.year, value.month, value.day, t.hour, t.minute));
      },
    );
  }
}

/// [day] with the hour of [time] kept (a new date picked after the hour).
DateTime withTimeOf(DateTime day, DateTime time) => DateTime(day.year, day.month, day.day, time.hour, time.minute);
