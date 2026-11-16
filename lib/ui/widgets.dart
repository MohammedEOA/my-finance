import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'add_txn_screen.dart';
import 'debt_detail_screen.dart';
import 'feedback.dart';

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
    final tile = ListTile(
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
          AmountText(txn.amount, kind: txn.kind, style: Theme.of(context).textTheme.titleSmall),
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
    // Records made of several parts (debts, freelance, bills) are changed from their own screens.
    final simple = debt == null && txn.debtId == null && !txn.id.startsWith('fl-') && !txn.id.startsWith('fee-');
    if (!simple) return tile;
    final scheme = Theme.of(context).colorScheme;
    Widget side(AlignmentGeometry at, Color color, Color on, IconData icon, String label) => Container(
      color: color,
      alignment: at,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: on),
          const SizedBox(width: 8),
          Text(label, style: TextStyle(color: on)),
        ],
      ),
    );
    return Dismissible(
      key: ValueKey('swipe-${txn.id}'),
      background: side(
        AlignmentDirectional.centerStart,
        scheme.secondaryContainer,
        scheme.onSecondaryContainer,
        Icons.copy_outlined,
        'تكرار',
      ),
      secondaryBackground: side(
        AlignmentDirectional.centerEnd,
        scheme.errorContainer,
        scheme.onErrorContainer,
        Icons.delete_outline,
        'حذف',
      ),
      confirmDismiss: (dir) async {
        if (dir == DismissDirection.startToEnd) {
          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => AddTxnScreen(copyOf: txn)));
        } else {
          await s.deleteTxn(txn.id);
          showUndo('حُذفت العملية', () => s.restoreTxn(txn.id));
        }
        // The list itself drops the row once the data changes.
        return false;
      },
      child: tile,
    );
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

/// A small ⓘ that explains how the number beside it is worked out.
class InfoButton extends StatelessWidget {
  final String title;
  final List<String> lines;
  const InfoButton({super.key, required this.title, required this.lines});

  @override
  Widget build(BuildContext context) => IconButton(
    visualDensity: VisualDensity.compact,
    tooltip: 'كيف حُسب؟',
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
