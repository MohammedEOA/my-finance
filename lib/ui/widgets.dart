import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'add_txn_screen.dart';
import 'debt_detail_screen.dart';

const incomeColor = Color(0xFF2E7D32);
const expenseColor = Color(0xFFC62828);

class AmountText extends StatelessWidget {
  final int halalas;
  final TxnKind? kind;
  final TextStyle? style;
  const AmountText(this.halalas, {super.key, this.kind, this.style});

  @override
  Widget build(BuildContext context) {
    final color = switch (kind) {
      TxnKind.income || TxnKind.debtIn => incomeColor,
      TxnKind.expense || TxnKind.debtOut => expenseColor,
      _ => null,
    };
    final sign = switch (kind) {
      TxnKind.income || TxnKind.debtIn => '+',
      TxnKind.expense || TxnKind.debtOut => '−',
      _ => '',
    };
    return Text(
      '$sign${formatMoney(halalas)}',
      textDirection: TextDirection.rtl,
      style: (style ?? const TextStyle()).copyWith(color: color, fontWeight: FontWeight.w600),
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
  const TxnTile(this.txn, {super.key});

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
    return ListTile(
      leading: leading,
      title: Text(title),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(
            [formatShortDate(txn.date), if (txn.createdAt != null) formatTime(txn.createdAt!)].join(' · '),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.outline),
          ),
        ],
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          AmountText(txn.amount, kind: txn.kind),
          if (s.balanceAfter(txn) case final bal?)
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
  }
}

class EmptyHint extends StatelessWidget {
  final IconData icon;
  final String text;
  const EmptyHint({super.key, required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(32),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 56, color: Theme.of(context).colorScheme.outline),
        const SizedBox(height: 12),
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(color: Theme.of(context).colorScheme.outline),
        ),
      ],
    ),
  );
}

/// Month switcher used by the transactions and reports screens.
class MonthBar extends StatelessWidget {
  final DateTime month;
  final ValueChanged<DateTime> onChanged;
  const MonthBar({super.key, required this.month, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final isCurrent = month.year == now.year && month.month == now.month;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          tooltip: 'الشهر السابق',
          icon: const Icon(Icons.chevron_right),
          onPressed: () => onChanged(DateTime(month.year, month.month - 1)),
        ),
        Text(formatMonth(month), style: Theme.of(context).textTheme.titleMedium),
        IconButton(
          tooltip: 'الشهر التالي',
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
