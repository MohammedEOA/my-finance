import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';

import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../state/forecast.dart';
import '../util/format.dart';
import 'widgets.dart';

/// Every income and expense category of a month on one page: the expected
/// amount of each, written and saved all at once, with two amounts to weigh
/// (the monthly average since the first record, and last month).
class PlanEditScreen extends StatefulWidget {
  final DateTime month;
  const PlanEditScreen({super.key, required this.month});

  @override
  State<PlanEditScreen> createState() => _PlanEditScreenState();
}

/// One row: a category, or a bill or income that repeats ([parent]: its category).
typedef _Row = ({String key, String name, String icon, int color, String? categoryId, String? parent});

class _PlanEditScreenState extends State<PlanEditScreen> {
  final _fields = <String, TextEditingController>{};
  final _start = <String, int>{};
  final _manual = <String>{};
  final _hints = <String, (int, int)>{};
  final _within = <String, List<String>>{};
  // Monthly limits of the expense categories (the same in every month): category → field.
  final _limits = <String, TextEditingController>{};
  final _limitStart = <String, int>{};
  late final List<_Row> _income, _expense;
  bool _onlyThis = false;

  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>();
    final p = s.planFor(widget.month);
    List<_Row> rows(List<PlanLine> lines, TxnKind kind) {
      final out = <_Row>[];
      // Bills and income that repeat first, then every category.
      for (final l in lines.where((l) => l.key.startsWith('r:'))) {
        final c = s.category(l.categoryId);
        out.add((
          key: l.key,
          name: l.name,
          icon: c?.icon ?? 'other_out',
          color: c?.color ?? 0xFF9E9E9E,
          categoryId: null,
          parent: c?.id,
        ));
        _start[l.key] = l.expected;
        if (l.basis == 'يدوي') _manual.add(l.key);
      }
      final byKey = {for (final l in lines) l.key: l};
      for (final c in s.categoriesOf(kind)) {
        final key = 'c:${c.id}';
        out.add((key: key, name: c.name, icon: c.icon, color: c.color, categoryId: c.id, parent: null));
        // Bills paid through this category: already inside its amount.
        _within[key] = [
          for (final r in s.recurring)
            if (r.active && r.fromCategory && r.categoryId == c.id) r.note.isNotEmpty ? r.note : c.name,
        ];
        _start[key] = byKey[key]?.expected ?? 0;
        if (byKey[key]?.basis == 'يدوي') _manual.add(key);
        _hints[key] = s.suggestFor(c.id, kind);
      }
      return out;
    }

    _income = rows(p.income, TxnKind.income);
    _expense = rows(p.expenses, TxnKind.expense);
    for (final c in s.categoriesOf(TxnKind.expense)) {
      final v = s.standingLimit(c.id, widget.month) ?? 0;
      _limitStart[c.id] = v;
      _limits[c.id] = TextEditingController(text: v == 0 ? '' : formatMoney(v, withCurrency: false, mask: false));
    }
    for (final e in _start.entries) {
      _fields[e.key] = TextEditingController(
        text: e.value == 0 ? '' : formatMoney(e.value, withCurrency: false, mask: false),
      );
    }
  }

  @override
  void dispose() {
    for (final f in [..._fields.values, ..._limits.values]) {
      f.dispose();
    }
    super.dispose();
  }

  int _value(String id) => parseMoney(_fields[id]!.text) ?? 0;

  Iterable<String> get _changed => _fields.keys.where((k) => _value(k) != _start[k]);

  int _limit(String id) => parseMoney(_limits[id]!.text) ?? 0;

  Iterable<String> get _limitsChanged => _limits.keys.where((k) => _limit(k) != _limitStart[k]);

  int get _changeCount => _changed.length + _limitsChanged.length;

  int _total(List<_Row> l) => l.fold(0, (a, r) => a + _value(r.key));

  Future<void> _save() async {
    final s = context.read<AppState>();
    for (final c in _limitsChanged.toList()) {
      final old = s.budgetFor(c);
      final v = _limit(c);
      if (v <= 0) {
        if (old != null) await s.deleteBudget(old.id);
      } else {
        await s.saveBudget(Budget(id: old?.id ?? newId(), categoryId: c, amount: v));
      }
    }
    // After the limits: a new limit clears an amount written before it, not one written now.
    for (final k in _changed.toList()) {
      await s.setPlanFixed(k, _value(k), month: widget.month, onlyThis: _onlyThis);
    }
    if (mounted) Navigator.of(context).pop();
  }

  void _use(String id, int v) => setState(() {
    _fields[id]!.text = v == 0 ? '' : formatMoney(v, withCurrency: false, mask: false);
  });

  Widget _row(_Row r, {String? label, bool sub = false}) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    final hint = _hints[r.key];
    Widget pick(String label, int v) => InkWell(
      onTap: () => _use(r.key, v),
      child: Padding(
        padding: const EdgeInsets.only(top: 2, bottom: 2, left: 10),
        child: Text(
          '$label ${formatMoney(v, withCurrency: false)}',
          style: small?.copyWith(color: theme.colorScheme.primary, decoration: TextDecoration.underline),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          if (sub)
            Icon(r.parent != null ? Icons.repeat : Icons.more_horiz, size: 18, color: theme.colorScheme.outline)
          else
            CategoryAvatar(icon: r.icon, color: r.color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label ?? r.name),
                if (_within[r.key]?.isNotEmpty ?? false)
                  Text('يشمل فاتورة ${_within[r.key]!.join('، ')} (تُسدَّد منه)', style: small),
                Wrap(
                  children: [
                    if (hint != null) ...[pick('المتوسط', hint.$1), pick('الشهر السابق', hint.$2)],
                    if (hint == null) Text('متكرر', style: small),
                    if (_manual.contains(r.key)) Text('· كتبته بنفسك', style: small),
                  ],
                ),
              ],
            ),
          ),
          if (_limits[r.categoryId] case final lim?) ...[
            SizedBox(
              width: 84,
              child: TextField(
                controller: lim,
                onTap: () => cursorToEnd(lim),
                onChanged: (_) => setState(() {}),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(isDense: true, labelText: 'الحد', hintText: 'بلا حد'),
              ),
            ),
            const SizedBox(width: 6),
          ],
          SizedBox(
            width: 92,
            child: TextField(
              controller: _fields[r.key],
              onTap: () => cursorToEnd(_fields[r.key]!),
              onChanged: (_) => setState(() {}),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                isDense: true,
                hintText: '0',
                labelText: _limits.containsKey(r.categoryId) ? 'المتوقع' : null,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// A category with its bills that repeat under it, and the rest of it apart.
  Widget _group(_Row c, List<_Row> bills, {required bool kindIncome}) {
    final theme = Theme.of(context);
    final sum = _value(c.key) + bills.fold<int>(0, (a, b) => a + _value(b.key));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CategoryAvatar(icon: c.icon, color: c.color),
              const SizedBox(width: 10),
              Expanded(
                child: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              Text(formatMoney(sum), style: const TextStyle(fontWeight: FontWeight.w600)),
            ],
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 30),
            child: Column(
              children: [
                for (final b in bills) _row(b, sub: true),
                _row(c, sub: true, label: kindIncome ? 'دخل آخر غير المتكرر' : 'باقي المصروف غير المتكرر'),
              ],
            ),
          ),
          Divider(height: 8, color: theme.colorScheme.outlineVariant),
        ],
      ),
    );
  }

  Widget _section(String title, List<_Row> cats, Color color) => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
              Text(
                formatMoney(_total(cats)),
                style: TextStyle(color: color, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          for (final r in cats.where((r) => r.parent == null || !cats.any((c) => c.categoryId == r.parent)))
            if (r.categoryId == null)
              _row(r)
            else if (cats.where((b) => b.parent == r.categoryId).toList() case final bills when bills.isNotEmpty)
              _group(r, bills, kindIncome: color == incomeColor)
            else
              _row(r),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final dirty = _changeCount > 0;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (!dirty) {
          Navigator.of(context).pop();
          return;
        }
        final choice = await askUnsaved(context);
        if (!context.mounted) return;
        if (choice == UnsavedChoice.save) await _save();
        if (choice == UnsavedChoice.discard && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        appBar: AppBar(title: Text('المتوقع لشهر ${formatMonth(widget.month)}')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
          children: [
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: true, label: Text('${formatMonth(widget.month)} فقط')),
                const ButtonSegment(value: false, label: Text('وكل الأشهر القادمة')),
              ],
              selected: {_onlyThis},
              onSelectionChanged: (v) => setState(() => _onlyThis = v.first),
            ),
            const SizedBox(height: 8),
            Text(
              'اكتب المتوقع لكل بند بالريال، أو اضغط أحد المبلغين تحته ليُكتب: «المتوسط» منذ أول إدخال إلى اليوم، و«الشهر السابق». يُحفظ ما غيّرته فقط.\n«الحد» للمصروفات سقف ثابت لكل الأشهر (التنبيه عند 80% و100%)، واتركه فارغاً بلا حد. وإذا كتبت لتصنيف له حد مبلغاً متوقعاً صار هو حدّه، لهذا الشهر أو القادمة حسب اختيارك. و«المتوقع» لهذا الشهر أو القادمة حسب اختيارك أعلاه.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            _section('الدخل المتوقع', _income, incomeColor),
            const SizedBox(height: 8),
            _section('المصروفات المتوقعة', _expense, expenseColor),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: FilledButton(onPressed: dirty ? _save : null, child: Text(dirty ? 'حفظ ($_changeCount)' : 'حفظ')),
          ),
        ),
      ),
    );
  }
}
