import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'add_txn_screen.dart';
import 'recurring_screen.dart';
import 'space_switcher.dart';
import 'widgets.dart';

class TxnsScreen extends StatefulWidget {
  const TxnsScreen({super.key});

  @override
  State<TxnsScreen> createState() => _TxnsScreenState();
}

class _TxnsScreenState extends State<TxnsScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  TxnKind? _kind;
  String? _accountId;
  String? _categoryId;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final q = _query.trim();
    final list = s.txnsInMonth(_month).where((t) {
      if (_kind != null && t.kind != _kind) return false;
      if (_accountId != null && t.accountId != _accountId && t.toAccountId != _accountId) return false;
      if (_categoryId != null && t.categoryId != _categoryId) return false;
      if (q.isEmpty) return true;
      final cat = s.category(t.categoryId)?.name ?? '';
      final person = s.debt(t.debtId)?.person ?? '';
      return matchesAr(t.note, q) || matchesAr(cat, q) || matchesAr(person, q);
    }).toList();

    final groups = <String, List<Txn>>{};
    for (final t in list) {
      groups.putIfAbsent(dateKey(t.date), () => []).add(t);
    }

    final due = s.billsDue().length;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        // The + button follows the open tab: a transaction, or a recurring bill.
        floatingActionButton: Builder(
          builder: (context) {
            final tabs = DefaultTabController.of(context);
            return AnimatedBuilder(
              animation: tabs,
              builder: (context, _) => tabs.index == 0
                  ? FloatingActionButton(
                      heroTag: 'add-txn',
                      tooltip: 'إضافة عملية',
                      onPressed: () =>
                          Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AddTxnScreen())),
                      child: const Icon(Icons.add),
                    )
                  : FloatingActionButton.extended(
                      heroTag: 'add-recurring',
                      onPressed: () => openRecurringForm(context, null),
                      icon: const Icon(Icons.add),
                      label: const Text('فاتورة متكررة'),
                    ),
            );
          },
        ),
        appBar: AppBar(
          title: const Text('العمليات'),
          actions: const [SpaceSwitcher()],
          bottom: TabBar(
            tabs: [
              const Tab(text: 'العمليات'),
              Tab(
                child: Badge(isLabelVisible: due > 0, label: Text('$due'), child: const Text('المتكررة والفواتير')),
              ),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            Column(
              children: [
                MonthBar(month: _month, onChanged: (m) => setState(() => _month = m)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextField(
                    decoration: const InputDecoration(
                      hintText: 'بحث في الملاحظات والتصنيفات',
                      prefixIcon: Icon(Icons.search),
                      isDense: true,
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Row(
                    children: [
                      for (final e in {
                        null: 'الكل',
                        TxnKind.expense: 'مصروف',
                        TxnKind.income: 'دخل',
                        TxnKind.transfer: 'تحويل',
                        TxnKind.debtIn: 'ديون داخلة',
                        TxnKind.debtOut: 'ديون خارجة',
                      }.entries)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: ChoiceChip(
                            label: Text(e.value),
                            selected: _kind == e.key,
                            onSelected: (_) => setState(() => _kind = e.key),
                          ),
                        ),
                      DropdownButton<String?>(
                        value: _accountId,
                        hint: const Text('كل الحسابات'),
                        underline: const SizedBox(),
                        items: [
                          const DropdownMenuItem(value: null, child: Text('كل الحسابات')),
                          for (final a in s.accounts) DropdownMenuItem(value: a.id, child: Text(a.name)),
                        ],
                        onChanged: (v) => setState(() => _accountId = v),
                      ),
                      const SizedBox(width: 12),
                      DropdownButton<String?>(
                        value: _categoryId,
                        hint: const Text('كل التصنيفات'),
                        underline: const SizedBox(),
                        items: [
                          const DropdownMenuItem(value: null, child: Text('كل التصنيفات')),
                          for (final c in [...s.categoriesOf(TxnKind.expense), ...s.categoriesOf(TxnKind.income)])
                            DropdownMenuItem(
                              value: c.id,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(iconFor(c.icon), color: Color(c.color), size: 18),
                                  const SizedBox(width: 6),
                                  Text(c.name),
                                ],
                              ),
                            ),
                        ],
                        onChanged: (v) => setState(() => _categoryId = v),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(
                    children: [
                      const Text('الدخل: '),
                      AmountText(s.sumOf(list, TxnKind.income), kind: TxnKind.income),
                      const Spacer(),
                      const Text('المصروف: '),
                      AmountText(s.sumOf(list, TxnKind.expense), kind: TxnKind.expense),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: list.isEmpty
                      ? const Center(
                          child: EmptyHint(icon: Icons.search_off, text: 'لا توجد عمليات في هذا الشهر'),
                        )
                      : ListView(
                          padding: const EdgeInsets.only(bottom: 120),
                          children: [
                            for (final g in groups.entries) ...[
                              Padding(
                                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                                child: Text(
                                  formatDayHeader(parseDateKey(g.key)),
                                  style: Theme.of(context).textTheme.labelLarge,
                                ),
                              ),
                              for (final t in g.value) TxnTile(t),
                            ],
                          ],
                        ),
                ),
              ],
            ),
            const RecurringList(),
          ],
        ),
      ),
    );
  }
}
