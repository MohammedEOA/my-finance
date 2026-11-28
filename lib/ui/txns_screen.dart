import 'package:flutter/material.dart';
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

  /// How many filters are on (search, kind, account, category).
  int get _filters =>
      [_query.trim().isNotEmpty, _kind != null, _accountId != null, _categoryId != null].where((x) => x).length;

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
    // A search looks in every month, not only the one shown.
    final amountQuery = parseMoney(q);
    final list = (q.isEmpty ? s.txnsDatedIn(_month) : s.txns).where((t) {
      if (_kind != null && t.kind != _kind) return false;
      if (_accountId != null && t.accountId != _accountId && t.toAccountId != _accountId) return false;
      if (_categoryId != null && t.categoryId != _categoryId) return false;
      if (q.isEmpty) return true;
      final cat = s.category(t.categoryId)?.name ?? '';
      final person = s.debt(t.debtId)?.person ?? '';
      final digits = q.replaceAll(',', '');
      return matchesAr(t.note, q) ||
          matchesAr(cat, q) ||
          matchesAr(person, q) ||
          matchesAr(s.account(t.accountId)?.name ?? '', q) ||
          (amountQuery != null && (t.amount == amountQuery || '${t.amount ~/ 100}'.startsWith(digits)));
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
                child: Badge(isLabelVisible: due > 0, label: Text('$due'), child: const Text('المجدولة والفواتير')),
              ),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            Column(
              children: [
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
                          hint: 'بحث في كل الشهور بالاسم أو المبلغ',
                          onChanged: (v) => setState(() => _query = v),
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Shows whether a filter is on; pressing it clears them all.
                      Badge(
                        isLabelVisible: _filters > 0,
                        label: Text('$_filters'),
                        child: IconButton.filledTonal(
                          tooltip: _filters > 0 ? 'إزالة الفلترة' : 'لا توجد فلترة',
                          icon: Icon(_filters > 0 ? Icons.filter_alt_off : Icons.filter_alt_outlined),
                          onPressed: _filters > 0 ? _clearFilters : null,
                        ),
                      ),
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
                            text: q.isEmpty ? 'لا توجد عمليات في هذا الشهر' : 'لا توجد عملية تطابق «$q»',
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.only(bottom: 120),
                          itemCount: list.length,
                          itemBuilder: (context, i) => TxnTile(list[i]),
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
