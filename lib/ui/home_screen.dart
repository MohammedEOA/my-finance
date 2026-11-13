import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import '../services/sync.dart';
import 'account_screen.dart';
import 'accounts_screen.dart';
import 'budgets_screen.dart';
import 'car_tab.dart';
import 'purchases_screen.dart';
import 'goals_screen.dart';
import 'recurring_screen.dart';
import 'debt_detail_screen.dart';
import 'space_switcher.dart';
import 'widgets.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final month = s.txnsInMonth(DateTime.now());
    final income = s.sumOf(month, TxnKind.income);
    final expense = s.sumOf(month, TxnKind.expense);
    final recent = s.txns.take(6).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('مالي'), actions: const [SpaceSwitcher()]),
      body: RefreshIndicator(
        onRefresh: () => context.read<SyncService>().sync(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
          children: [
            const _CloudWarning(),
            Card(
              color: theme.colorScheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('الرصيد الكلي', style: theme.textTheme.titleSmall),
                    const SizedBox(height: 4),
                    AmountText(s.totalBalance, style: theme.textTheme.headlineMedium),
                    const SizedBox(height: 16),
                    Text(formatMonth(DateTime.now()), style: theme.textTheme.labelLarge),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _Stat(label: 'الدخل', value: income, kind: TxnKind.income),
                        ),
                        Expanded(
                          child: _Stat(label: 'المصروف', value: expense, kind: TxnKind.expense),
                        ),
                        Expanded(
                          child: _Stat(label: 'الصافي', value: income - expense),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            const MonthOutlookCard(),
            const SizedBox(height: 16),
            _SectionHeader(
              title: 'الحسابات',
              action: 'إدارة',
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AccountsScreen())),
            ),
            Card(
              child: Column(
                children: [
                  for (final a in s.activeAccounts)
                    ListTile(
                      leading: CategoryAvatar(icon: accountTypeIcons[a.type]!, color: a.color),
                      title: Text(a.name),
                      subtitle: Text(accountTypeLabels[a.type]!),
                      trailing: AmountText(s.balanceOf(a.id)),
                    ),
                ],
              ),
            ),
            if (s.debts.isNotEmpty) ...[
              const SizedBox(height: 16),
              _SectionHeader(title: 'الديون'),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.call_received, color: incomeColor),
                      title: const Text('لي عند الناس'),
                      trailing: AmountText(s.totalRemaining(DebtDirection.owedToMe)),
                    ),
                    ListTile(
                      leading: const Icon(Icons.call_made, color: expenseColor),
                      title: const Text('عليّ للناس'),
                      trailing: AmountText(s.totalRemaining(DebtDirection.iOwe)),
                    ),
                    for (final d in _dueSoon(s))
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.alarm),
                        title: Text(d.$1.person),
                        subtitle: Text('${formatShortDate(d.$2)} · ${formatMoney(d.$3)}'),
                        onTap: () =>
                            Navigator.of(context)
                                .push(MaterialPageRoute(builder: (_) => DebtDetailScreen(debtId: d.$1.id))),
                      ),
                  ],
                ),
              ),
            ],
            if (s.billsDue().isNotEmpty) ...[
              const SizedBox(height: 16),
              _SectionHeader(
                title: 'فواتير ومدفوعات مستحقة',
                action: 'الكل',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RecurringScreen())),
              ),
              for (final r in s.billsDue()) BillTile(r),
            ],
            if (s.requestsFromOthers.isNotEmpty) ...[
              const SizedBox(height: 16),
              _SectionHeader(
                title: 'طلبات مشتريات من العائلة',
                action: 'القائمة',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PurchasesScreen())),
              ),
              Card(
                child: Column(
                  children: [
                    for (final i in s.requestsFromOthers.take(8))
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.shopping_cart_outlined),
                        title: Text(i.name),
                        subtitle: Text('طلبه ${s.nameOf(i.requestedBy)}'),
                      ),
                    if (s.requestsFromOthers.length > 8)
                      ListTile(dense: true, title: Text('و${s.requestsFromOthers.length - 8} أصناف أخرى')),
                  ],
                ),
              ),
            ],
            if (s.carAlerts.isNotEmpty) ...[
              const SizedBox(height: 16),
              _SectionHeader(
                title: 'صيانة السيارة',
                action: 'الكل',
                onTap: () =>
                    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PurchasesScreen(initialTab: 2))),
              ),
              Card(
                child: Column(
                  children: [
                    for (final st in s.carAlerts)
                      ListTile(
                        leading: const Icon(Icons.build_outlined),
                        title: Text(st.part.name),
                        subtitle: Text(partStatusText(st)),
                        onTap: () => openPart(context, st.part),
                      ),
                  ],
                ),
              ),
            ],
            if (s.budgetsNearLimit().isNotEmpty) ...[
              const SizedBox(height: 16),
              _SectionHeader(
                title: 'ميزانيات قاربت الحد',
                action: 'الكل',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BudgetsScreen())),
              ),
              Card(child: Column(children: [for (final b in s.budgetsNearLimit()) BudgetTile(b.$1)])),
            ],
            if (s.goals.isNotEmpty) ...[
              const SizedBox(height: 16),
              _SectionHeader(
                title: 'أهداف الادخار',
                action: 'الكل',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const GoalsScreen())),
              ),
              for (final g in s.goals.take(2)) GoalCard(g),
            ],
            const SizedBox(height: 16),
            _SectionHeader(title: 'آخر العمليات'),
            if (recent.isEmpty)
              const EmptyHint(icon: Icons.receipt_long, text: 'لا توجد عمليات بعد.\nاضغط زر + لإضافة أول دخل أو مصروف.')
            else
              Card(child: Column(children: [for (final t in recent) TxnTile(t)])),
          ],
        ),
      ),
    );
  }
}

/// Open debts due within the next 7 days (or already late).
List<(Debt, DateTime, int)> _dueSoon(AppState s) {
  final limit = DateTime.now().add(const Duration(days: 7));
  final list = <(Debt, DateTime, int)>[];
  for (final d in s.debts) {
    final n = s.nextDue(d);
    if (n != null && n.$1.isBefore(limit)) list.add((d, n.$1, n.$2));
  }
  list.sort((a, b) => a.$2.compareTo(b.$2));
  return list;
}

class _Stat extends StatelessWidget {
  final String label;
  final int value;
  final TxnKind? kind;
  const _Stat({required this.label, required this.value, this.kind});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.bodySmall),
      FittedBox(child: AmountText(value, kind: kind)),
    ],
  );
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onTap;
  const _SectionHeader({required this.title, this.action, this.onTap});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
    child: Row(
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const Spacer(),
        if (action != null) TextButton(onPressed: onTap, child: Text(action!)),
      ],
    ),
  );
}

/// Loud warning while data exists only on this phone.
class _CloudWarning extends StatelessWidget {
  const _CloudWarning();

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<SyncService>();
    if (!sync.configured) return const SizedBox.shrink();
    String? text;
    if (!sync.signedIn) {
      text = 'بياناتك محفوظة على هذا الجوال فقط. سجّل الدخول لحفظها في السحابة، ولا تحذف التطبيق قبل ذلك.';
    } else if (sync.error != null && sync.pending > 0) {
      text = '${sync.pending} تغيير لم يُرفع للسحابة بعد: ${sync.error}';
    } else if (sync.pending > 0 &&
        (sync.lastSync == null || DateTime.now().difference(sync.lastSync!) > const Duration(hours: 24))) {
      text = '${sync.pending} تغيير لم يُرفع للسحابة منذ أكثر من يوم.';
    }
    if (text == null) return const SizedBox.shrink();
    return Card(
      color: Theme.of(context).colorScheme.errorContainer,
      child: ListTile(
        leading: Icon(Icons.cloud_off, color: Theme.of(context).colorScheme.error),
        title: Text(text),
        trailing: const Icon(Icons.chevron_left),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AccountScreen())),
      ),
    );
  }
}
