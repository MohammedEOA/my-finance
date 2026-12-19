import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'debt_detail_screen.dart';
import 'debt_form_screen.dart';
import 'debt_plan_screen.dart';
import 'space_switcher.dart';
import 'widgets.dart';

class DebtsScreen extends StatefulWidget {
  const DebtsScreen({super.key});

  @override
  State<DebtsScreen> createState() => _DebtsScreenState();
}

class _DebtsScreenState extends State<DebtsScreen> {
  bool _showClosed = false;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Builder(
        builder: (context) {
          return Scaffold(
            appBar: AppBar(
              title: const Text('الديون'),
              actions: [
                const SpaceSwitcher(),
                IconButton(
                  tooltip: tr('خطة السداد الشهرية'),
                  icon: const Icon(Icons.calendar_month_outlined),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => DebtPlanScreen(
                        direction: DefaultTabController.of(context).index == 0
                            ? DebtDirection.iOwe
                            : DebtDirection.owedToMe,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: _showClosed ? 'إخفاء المسددة' : 'إظهار المسددة',
                  icon: Icon(_showClosed ? Icons.visibility_off_outlined : Icons.history),
                  onPressed: () => setState(() => _showClosed = !_showClosed),
                ),
              ],
              bottom: TabBar(
                tabs: [
                  Tab(text: tr('عليّ (للناس)')),
                  Tab(text: tr('لي (عند الناس)')),
                ],
              ),
            ),
            floatingActionButton: FloatingActionButton.extended(
              heroTag: 'add-debt',
              onPressed: () {
                final dir = DefaultTabController.of(context).index == 0 ? DebtDirection.iOwe : DebtDirection.owedToMe;
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => DebtFormScreen(direction: dir)));
              },
              icon: const Icon(Icons.add),
              label: const Text('دين جديد'),
            ),
            body: TabBarView(
              children: [
                _DebtList(direction: DebtDirection.iOwe, showClosed: _showClosed),
                _DebtList(direction: DebtDirection.owedToMe, showClosed: _showClosed),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _DebtList extends StatelessWidget {
  final DebtDirection direction;
  final bool showClosed;
  const _DebtList({required this.direction, required this.showClosed});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final list = s.debts.where((d) => d.direction == direction && (showClosed || !s.isClosed(d))).toList()
      ..sort((a, b) {
        // Open debts with the nearest due date first.
        final na = s.nextDue(a)?.$1, nb = s.nextDue(b)?.$1;
        if (na != null && nb != null) return na.compareTo(nb);
        if (na != null) return -1;
        if (nb != null) return 1;
        return b.startDate.compareTo(a.startDate);
      });
    final total = s.totalRemaining(direction);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
      children: [
        Card(
          color: theme.colorScheme.secondaryContainer,
          child: ListTile(
            title: Text(direction == DebtDirection.owedToMe ? 'إجمالي ما لك عند الناس' : 'إجمالي ما عليك للناس'),
            subtitle: direction == DebtDirection.iOwe && s.trustHeld() > 0
                ? Text('منه أمانات تسلّمها: ${formatMoney(s.trustHeld())}')
                : null,
            trailing: AmountText(total, style: theme.textTheme.titleLarge),
          ),
        ),
        const SizedBox(height: 8),
        if (list.isEmpty)
          EmptyHint(
            icon: Icons.handshake_outlined,
            text: direction == DebtDirection.owedToMe ? 'لا توجد ديون لك عند أحد' : 'لا توجد ديون عليك',
          ),
        for (final d in list) DebtCard(d),
      ],
    );
  }
}

class DebtCard extends StatelessWidget {
  final Debt debt;
  const DebtCard(this.debt, {super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final paid = s.paidOf(debt);
    final remaining = s.remainingOf(debt);
    final next = s.nextDue(debt);
    final today = DateTime.now();
    final overdue = next != null && next.$1.isBefore(DateTime(today.year, today.month, today.day));

    String status;
    if (remaining == 0) {
      status = 'مسدد بالكامل';
    } else if (next != null) {
      status = '${overdue ? 'متأخر منذ' : 'الموعد القادم'} ${formatShortDate(next.$1)} · ${formatMoney(next.$2)}';
    } else {
      status = debtModeLabels[debt.mode]!;
    }

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => DebtDetailScreen(debtId: debt.id))),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(debt.person, style: theme.textTheme.titleMedium)),
                  if (debt.trust)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: Chip(
                        label: const Text('أمانة'),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  AmountText(remaining),
                ],
              ),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: paid / debt.amount, borderRadius: BorderRadius.circular(4)),
              const SizedBox(height: 8),
              Text(status, style: theme.textTheme.bodySmall?.copyWith(color: overdue ? expenseColor : null)),
            ],
          ),
        ),
      ),
    );
  }
}
