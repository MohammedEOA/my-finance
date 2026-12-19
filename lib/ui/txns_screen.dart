import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'add_txn_screen.dart';
import 'recurring_screen.dart';
import 'space_switcher.dart';
import 'search_box.dart';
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
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _clearFilters() => setState(() {
    _search.clear();
    _query = '';
    _kind = null;
    _accountId = null;
    _categoryId = null;
  });

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final q = _query.trim();
    final categories = [...s.categoriesOf(TxnKind.expense), ...s.categoriesOf(TxnKind.income)];
    final accountId = s.accounts.any((a) => a.id == _accountId) ? _accountId : null;
    final categoryId = categories.any((c) => c.id == _categoryId) ? _categoryId : null;
    final filters = [q.isNotEmpty, _kind != null, accountId != null, categoryId != null].where((x) => x).length;
    // A search looks in every month, not only the one shown.
    final amountQuery = parseMoney(q);
    final digits = normalizeMoneyInput(q);
    final wholeAmount = RegExp(r'^\d+$').hasMatch(digits);
    final list = (q.isEmpty ? s.txnsDatedIn(_month) : s.txns).where((t) {
      if (_kind != null && t.kind != _kind) return false;
      if (accountId != null && t.accountId != accountId && t.toAccountId != accountId) return false;
      if (categoryId != null && t.categoryId != categoryId) return false;
      if (q.isEmpty) return true;
      final cat = s.category(t.categoryId)?.name ?? '';
      final person = s.debt(t.debtId)?.person ?? '';
      return matchesAr(t.note, q) ||
          matchesAr(cat, q) ||
          matchesAr(person, q) ||
          matchesAr(s.account(t.accountId)?.name ?? '', q) ||
          matchesAr(s.account(t.toAccountId)?.name ?? '', q) ||
          (amountQuery != null && (t.amount == amountQuery || (wholeAmount && '${t.amount ~/ 100}'.startsWith(digits))));
    }).toList();

    final kind = _kind;
    final totalLabel = switch (kind) {
      TxnKind.debtIn => 'مجموع الديون الداخلة',
      TxnKind.debtOut => 'مجموع الديون الخارجة',
      TxnKind.transfer => 'مجموع التحويلات',
      _ => null,
    };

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
                      tooltip: tr('إضافة عملية'),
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
              Tab(text: tr('العمليات')),
              Tab(
                child: Badge(isLabelVisible: due > 0, label: Text('$due'), child: const Text('المجدولة والفواتير')),
              ),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            Column(
              children: [
                if (q.isEmpty)
                  MonthBar(
                    month: _month,
                    onChanged: (m) => setState(() => _month = m),
                    archive: {for (final t in s.txns) DateTime(t.date.year, t.date.month)},
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: SearchBox(
                          controller: _search,
                          hint: 'بحث في كل الشهور',
                          onChanged: (v) => setState(() => _query = v),
                        ),
                      ),
                      if (filters > 0) ...[
                        const SizedBox(width: 8),
                        Badge.count(
                          count: filters,
                          child: IconButton.filledTonal(
                            tooltip: tr('مسح البحث والفلاتر'),
                            icon: const Icon(Icons.filter_alt_off),
                            onPressed: _clearFilters,
                          ),
                        ),
                      ],
                    ],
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
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    spacing: 12,
                    children: [
                      Expanded(
                        child: DropdownButton<String>(
                          isExpanded: true,
                          value: accountId,
                          hint: const Text('كل الحسابات', overflow: TextOverflow.ellipsis),
                          underline: const SizedBox(),
                          items: [
                            const DropdownMenuItem(value: null, child: Text('كل الحسابات')),
                            for (final a in s.accounts)
                              DropdownMenuItem(value: a.id, child: Text(a.name, overflow: TextOverflow.ellipsis)),
                          ],
                          onChanged: (v) => setState(() => _accountId = v),
                        ),
                      ),
                      Expanded(
                        child: DropdownButton<String>(
                          isExpanded: true,
                          value: categoryId,
                          hint: const Text('كل التصنيفات', overflow: TextOverflow.ellipsis),
                          underline: const SizedBox(),
                          items: [
                            const DropdownMenuItem(value: null, child: Text('كل التصنيفات')),
                            for (final c in categories)
                              DropdownMenuItem(value: c.id, child: Text(c.name, overflow: TextOverflow.ellipsis)),
                          ],
                          onChanged: (v) => setState(() => _categoryId = v),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: totalLabel != null && kind != null
                      ? Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [Text(totalLabel), AmountText(s.sumOf(list, kind))],
                        )
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: FittedBox(
                                child: Row(
                                  children: [
                                    const Text('الدخل: '),
                                    AmountText(s.sumOf(list, TxnKind.income), kind: TxnKind.income),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Flexible(
                              child: FittedBox(
                                child: Row(
                                  children: [
                                    const Text('المصروف: '),
                                    AmountText(s.sumOf(list, TxnKind.expense), kind: TxnKind.expense),
                                  ],
                                ),
                              ),
                            ),
                          ],
                  ),
                ),
                if (q.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      '${list.length} نتيجة في كل الشهور',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: Theme.of(context).colorScheme.primary),
                    ),
                  ),
                const Divider(height: 1),
                Expanded(
                  child: list.isEmpty
                      ? Center(
                          child: EmptyHint(
                            icon: Icons.search_off,
                            text: q.isNotEmpty
                                ? 'لا توجد عملية تطابق «$q»'
                                : filters > 0
                                ? 'لا توجد عمليات تطابق الفلاتر في هذا الشهر'
                                : 'لا توجد عمليات في هذا الشهر',
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.only(bottom: 120),
                          itemCount: list.length,
                          itemBuilder: (context, i) => TxnTile(list[i], balanceOf: accountId),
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
