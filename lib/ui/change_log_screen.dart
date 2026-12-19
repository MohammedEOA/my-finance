import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'feedback.dart';
import 'month_archive.dart';
import 'month_lock.dart';
import 'widgets.dart';

/// Every transaction that was edited or deleted, newest first.
class ChangeLogScreen extends StatelessWidget {
  const ChangeLogScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('سجل التعديلات والحذف')),
      body: FutureBuilder<List<TxnChange>>(
        // Rebuilt after every change in the app.
        key: ValueKey(s.allTxns),
        future: s.db.txnChanges(),
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final list = snap.data!;
          if (list.isEmpty) {
            return const EmptyHint(icon: Icons.history, text: 'لم تُعدَّل أو تُحذف أي عملية بعد.');
          }
          return ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: monthArchive<TxnChange>(
              context,
              list,
              (c) => c.at,
              (l) => [
                for (final (i, c) in l.indexed) ...[if (i > 0) const Divider(height: 1), _ChangeTile(c)],
              ],
              summary: (l) => '${l.length} تعديل أو حذف',
            ),
          );
        },
      ),
    );
  }
}

class _ChangeTile extends StatelessWidget {
  final TxnChange c;
  const _ChangeTile(this.c);

  static String nameOf(AppState s, Txn t) {
    final d = s.debt(t.debtId);
    if (d != null) return t.kind == d.paymentKind ? 'سداد دين: ${d.person}' : 'دين: ${d.person}';
    if (t.debtId != null) return 'دين';
    if (t.kind == TxnKind.transfer) return 'تحويل';
    return s.category(t.categoryId)?.name ?? 'غير مصنف';
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final theme = Theme.of(context);
    final b = c.before, a = c.after;
    final small = theme.textTheme.bodySmall;
    String acc(String? id) => s.account(id)?.name ?? '؟';
    final diffs = <String>[
      if (a != null) ...[
        if (a.amount != b.amount) 'المبلغ: ${formatMoney(b.amount)} ← ${formatMoney(a.amount)}',
        if (a.kind != b.kind) 'النوع تغيّر',
        if (a.accountId != b.accountId) 'الحساب: ${acc(b.accountId)} ← ${acc(a.accountId)}',
        if (a.toAccountId != b.toAccountId) 'إلى حساب: ${acc(b.toAccountId)} ← ${acc(a.toAccountId)}',
        if (a.categoryId != b.categoryId) 'التصنيف: ${nameOf(s, b)} ← ${nameOf(s, a)}',
        if (dayString(a.date) != dayString(b.date)) 'التاريخ: ${formatShortDate(b.date)} ← ${formatShortDate(a.date)}',
        if (a.note != b.note) 'الملاحظة: «${b.note}» ← «${a.note}»',
      ],
    ];
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: c.deleted ? theme.colorScheme.errorContainer : theme.colorScheme.secondaryContainer,
        child: Icon(c.deleted ? Icons.delete_outline : Icons.edit_outlined),
      ),
      title: Row(
        children: [
          Expanded(child: Text(nameOf(s, b))),
          AmountText(b.amount, kind: b.kind),
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text([acc(b.accountId), 'عملية ${formatShortDate(b.date)}', if (b.note.isNotEmpty) b.note].join(' · ')),
          for (final d in diffs) Text(d),
          // A deleted record can come back as long as what it belongs to still exists.
          if (c.deleted &&
              !s.allTxns.any((t) => t.id == c.txnId) &&
              s.account(b.accountId) != null &&
              (b.debtId == null || s.debt(b.debtId) != null))
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: EdgeInsets.zero),
                onPressed: () async {
                  if (!await mayTouch(context, b)) return;
                  await s.restoreTxn(c.txnId);
                  showMessage('رجعت العملية كما كانت');
                },
                icon: const Icon(Icons.restore, size: 18),
                label: const Text('استرجاع'),
              ),
            ),
          Text(
            '${c.deleted ? 'حُذفت' : 'عُدّلت'} ${formatShortDate(c.at)} · ${formatTime(c.at)}',
            style: small?.copyWith(color: c.deleted ? theme.colorScheme.error : theme.colorScheme.outline),
          ),
        ],
      ),
    );
  }
}
