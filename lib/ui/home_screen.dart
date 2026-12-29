import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../state/insights.dart';
import '../state/prefs.dart';
import '../util/format.dart';
import '../services/bank_inbox.dart';
import '../services/sync.dart';
import 'account_screen.dart';
import 'add_txn_screen.dart';
import 'feedback.dart';
import 'home_layout_screen.dart';
import 'reports_screen.dart';
import 'accounts_screen.dart';
import 'budgets_screen.dart';
import 'car_tab.dart';
import 'notif_log_screen.dart';
import 'requests_ui.dart';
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

    final hidden = s.homeHidden;
    final unusual = s.unusualSpending();
    final quick = s.quickTxns();
    void open(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));

    List<Widget> card(HomeCard c) => switch (c) {
      HomeCard.bank => const [_BankMessages()],
      HomeCard.balance => [
        Card(
          color: theme.colorScheme.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('الرصيد الكلي', style: theme.textTheme.titleSmall),
                    const InfoButton(
                      title: 'الرصيد الكلي',
                      lines: [
                        'مجموع أرصدة كل حساباتك الآن: النقد والبنوك والبطاقات والمحافظ.',
                        'لا يُطرح منه ما عليك من ديون وفواتير. ما يبقى بعد سدادها تجده في البطاقة التالية.',
                        'الدخل والمصروف والصافي تخص هذا الشهر فقط، ولا تدخل فيها التحويلات بين حساباتك ولا حركات الديون.',
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                AmountText(s.totalBalance, style: theme.textTheme.headlineMedium),
                if (s.trustHeld() > 0)
                  Text(
                    'منه أمانات ${formatMoney(s.trustHeld())} · المتاح لك ${formatMoney(s.totalBalance - s.trustHeld())}',
                    style: theme.textTheme.bodySmall,
                  ),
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
      ],
      HomeCard.outlook => const [MonthOutlookCard()],
      HomeCard.forecast => [if (s.txns.isNotEmpty) const _ForecastCard()],
      HomeCard.quick => [
        if (quick.isNotEmpty) ...[
          const _SectionHeader(title: 'عمليات سريعة'),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final q in quick)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ActionChip(
                      avatar: Icon(iconFor(s.category(q.categoryId)?.icon ?? ''), size: 18),
                      label: Text(
                        [
                          q.note.isEmpty ? (s.category(q.categoryId)?.name ?? '') : q.note,
                          if (q.amount != null) formatMoney(q.amount!),
                        ].join(' · '),
                      ),
                      onPressed: () => open(AddTxnScreen(quick: q)),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
      HomeCard.alerts => [
        if (unusual.isNotEmpty)
          Card(
            color: theme.colorScheme.tertiaryContainer,
            child: Column(
              children: [
                for (final u in unusual.take(3))
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.trending_up),
                    title: Text('${u.category.name}: أعلى من معدلك بـ ${((u.now - u.usual) * 100 / u.usual).round()}٪'),
                    subtitle: Text('هذا الشهر ${formatMoney(u.now)} · المعتاد ${formatMoney(u.usual)}'),
                    onTap: () => open(const ReportsScreen()),
                  ),
              ],
            ),
          ),
      ],
      HomeCard.accounts => [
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
                  subtitle: Text(
                    s.trustHeld(a.id) > 0
                        ? '${accountTypeLabels[a.type]} · منه أمانة ${formatMoney(s.trustHeld(a.id))}'
                        : accountTypeLabels[a.type]!,
                  ),
                  trailing: AmountText(s.balanceOf(a.id)),
                ),
            ],
          ),
        ),
      ],
      HomeCard.debts => [
        if (s.debts.isNotEmpty) ...[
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
      ],
      HomeCard.bills => [
        if (s.billsDue().isNotEmpty) ...[
          _SectionHeader(
            title: 'فواتير ومدفوعات مستحقة',
            action: 'الكل',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RecurringScreen())),
          ),
          for (final r in s.billsDue()) BillTile(r),
        ],
      ],
      HomeCard.requests => [const FamilyRequestsCard()],
      HomeCard.car => [
        if (s.carAlerts.isNotEmpty) ...[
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
      ],
      HomeCard.budgets => [
        if (s.budgetsNearLimit().isNotEmpty) ...[
          _SectionHeader(
            title: 'ميزانيات قاربت الحد',
            action: 'الكل',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BudgetsScreen())),
          ),
          Card(child: Column(children: [for (final b in s.budgetsNearLimit()) BudgetTile(b.$1)])),
        ],
      ],
      HomeCard.goals => [
        if (s.goals.isNotEmpty) ...[
          _SectionHeader(
            title: 'أهداف الادخار',
            action: 'الكل',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const GoalsScreen())),
          ),
          for (final g in s.goals.take(2)) GoalCard(g),
        ],
      ],
      HomeCard.recent => [
        const _SectionHeader(title: 'آخر العمليات'),
        if (recent.isEmpty)
          EmptyHint(
            icon: Icons.receipt_long,
            text: 'لا توجد عمليات بعد.\nسجّل أول دخل أو مصروف لتبدأ.',
            action: 'إضافة عملية',
            onAction: () => open(const AddTxnScreen()),
          )
        else
          Card(child: Column(children: [for (final t in recent) TxnTile(t)])),
      ],
    };

    final blocks = [
      for (final c in s.homeOrder)
        if (!hidden.contains(c)) card(c),
    ].where((b) => b.isNotEmpty);

    return Scaffold(
      appBar: AppBar(
        title: const Text('مالي'),
        actions: [
          const _SyncBadge(),
          IconButton(
            tooltip: tr('سجل الإشعارات'),
            icon: const Icon(Icons.notifications_none),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NotifLogScreen())),
          ),
          IconButton(
            tooltip: s.hideAmounts ? 'إظهار المبالغ' : 'إخفاء المبالغ',
            icon: Icon(s.hideAmounts ? Icons.visibility_off_outlined : Icons.visibility_outlined),
            onPressed: () => s.setHideAmounts(!s.hideAmounts),
          ),
          const SpaceSwitcher(),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => context.read<SyncService>().sync(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
          children: [
            const _CloudWarning(),
            for (final b in blocks) ...[...b, const SizedBox(height: 12)],
            Center(
              child: TextButton.icon(
                onPressed: () => open(const HomeLayoutScreen()),
                icon: const Icon(Icons.tune, size: 18),
                label: const Text('ترتيب الصفحة الرئيسية'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bank messages caught by the phone, each a tap away from being recorded.
class _BankMessages extends StatelessWidget {
  const _BankMessages();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<List<BankMessage>>(
    valueListenable: BankInbox.messages,
    builder: (context, list, _) {
      if (list.isEmpty) return const SizedBox.shrink();
      final theme = Theme.of(context);
      return Card(
        color: theme.colorScheme.tertiaryContainer,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text('رسائل البنك بانتظار التسجيل (${list.length})', style: theme.textTheme.titleSmall),
            ),
            for (final m in list.take(5))
              ListTile(
                leading: Icon(switch (m.parsed!) {
                  _ when m.twin != null => Icons.swap_horiz,
                  final p when p.withdrawal => Icons.local_atm,
                  final p when p.kind == TxnKind.income => Icons.call_received,
                  final p when p.transfer => Icons.swap_horiz,
                  _ => Icons.shopping_bag_outlined,
                }),
                title: Text(
                  [
                    if (m.twin != null)
                      'تحويل بين حساباتك'
                    else if (m.parsed!.withdrawal) 'سحب نقدي' else if (m.parsed!.merchant.isNotEmpty) m.parsed!.merchant,
                    formatMoney(m.parsed!.amount),
                  ].join(' · '),
                ),
                subtitle: Text(
                  '${formatShortDate(m.parsed!.date ?? m.at)} · ${formatTime(m.parsed!.date ?? m.at)}'
                  '${switch ((m.sender, m.twin?.sender ?? '')) {
                    ('', _) => '',
                    (final from, final to) when to.isEmpty || to == from => ' · $from',
                    (final from, final to) => ' · من $from إلى $to',
                  }}',
                ),
                trailing: IconButton(
                  tooltip: tr('إخفاء'),
                  icon: const Icon(Icons.close),
                  onPressed: () => BankInbox.remove(m.id),
                ),
                onTap: () =>
                    Navigator.of(context).push(MaterialPageRoute(builder: (_) => AddTxnScreen(bankMessage: m))),
              ),
            if (list.length > 5)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text('و${list.length - 5} رسائل أخرى بعد تسجيل هذه'),
              ),
          ],
        ),
      );
    },
  );
}

/// Where the month is heading at the current pace of spending.
class _ForecastCard extends StatelessWidget {
  const _ForecastCard();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final f = s.monthForecast();
    if (f.daysLeft == 0 || f.perDay == 0) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.insights, size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(child: Text('توقع نهاية الشهر', style: theme.textTheme.titleSmall)),
                InfoButton(
                  title: 'توقع نهاية الشهر',
                  lines: [
                    'معدل صرفك اليومي: مجموع مصروفاتك العادية في آخر 30 يوماً مقسوماً على عدد الأيام. لا تدخل فيه الفواتير المتكررة ولا رسوم التحويل ولا سداد الديون.',
                    'المعدل ${formatMoney(f.perDay)} × ${f.daysLeft} يوماً متبقية = ${formatMoney(f.spending)}.',
                    'المتوقع = «يتبقى معك بعد سدادها» ناقص هذا المبلغ.',
                    'هو تقدير يتغير كل يوم حسب صرفك، وليس رقماً مؤكداً.',
                  ],
                ),
              ],
            ),
            Row(
              children: [
                Expanded(child: Text('بمعدل ${formatMoney(f.perDay)} يومياً يبقى معك آخر الشهر')),
                AmountText(f.endBalance, style: theme.textTheme.titleMedium),
                const SizedBox(width: 8),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A small cloud that always says where the data stands.
class _SyncBadge extends StatelessWidget {
  const _SyncBadge();

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<SyncService>();
    if (!sync.configured) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final (IconData icon, Color color, String tip) = !sync.signedIn
        ? (Icons.cloud_off_outlined, scheme.error, 'غير مسجّل: بياناتك على هذا الجوال فقط')
        : sync.error != null && sync.pending > 0
        ? (Icons.cloud_off_outlined, scheme.error, '${pendingText(sync.pending)} بانتظار الرفع للسحابة')
        : sync.pending > 0
        ? (Icons.cloud_upload_outlined, scheme.tertiary, 'جارٍ رفع ${pendingText(sync.pending)}')
        : (
            Icons.cloud_done_outlined,
            scheme.primary,
            sync.lastSync == null ? 'تمت المزامنة' : 'تمت المزامنة ${formatTime(sync.lastSync!)}',
          );
    return IconButton(
      tooltip: tip,
      icon: Icon(icon, color: color),
      onPressed: () {
        showMessage(tip);
        if (sync.signedIn) sync.sync();
      },
      onLongPress: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AccountScreen())),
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

/// «تغيير واحد» / «تغييران» / «3 تغييرات» / «11 تغييراً».
String pendingText(int n) => switch (n) {
  1 => 'تغيير واحد',
  2 => 'تغييران',
  >= 3 && <= 10 => '$n تغييرات',
  _ => '$n تغييراً',
};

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
    } else if (sync.error != null &&
        sync.pending > 0 &&
        // A dropped connection is retried by itself: said only once it lasts.
        (!sync.offline ||
            sync.lastSync == null ||
            DateTime.now().difference(sync.lastSync!) > const Duration(hours: 6))) {
      text = '${pendingText(sync.pending)} بانتظار الرفع للسحابة.\n${sync.error}';
    } else if (sync.pending > 0 &&
        (sync.lastSync == null || DateTime.now().difference(sync.lastSync!) > const Duration(hours: 24))) {
      text = '${pendingText(sync.pending)} لم يُرفع للسحابة منذ أكثر من يوم.';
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
