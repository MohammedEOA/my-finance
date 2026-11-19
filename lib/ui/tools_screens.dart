import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../state/insights.dart';
import '../state/prefs.dart';
import '../util/error_log.dart';
import '../util/format.dart';
import 'add_txn_screen.dart';
import 'debt_detail_screen.dart';
import 'feedback.dart';
import 'home_layout_screen.dart';
import 'widgets.dart';

/// Look of the app and what stays private on screen.
class AppearanceScreen extends StatelessWidget {
  const AppearanceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    void open(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    return Scaffold(
      appBar: AppBar(title: const Text('المظهر والخصوصية')),
      body: ListView(
        children: [
          const ListTile(dense: true, title: Text('المظهر')),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<ThemeMode>(
              segments: const [
                ButtonSegment(value: ThemeMode.system, label: Text('حسب الجوال'), icon: Icon(Icons.phone_android)),
                ButtonSegment(value: ThemeMode.light, label: Text('فاتح'), icon: Icon(Icons.light_mode_outlined)),
                ButtonSegment(value: ThemeMode.dark, label: Text('داكن'), icon: Icon(Icons.dark_mode_outlined)),
              ],
              selected: {s.themeMode},
              onSelectionChanged: (v) => s.setThemeMode(v.first),
            ),
          ),
          const SizedBox(height: 8),
          ListTile(
            leading: const Icon(Icons.view_week_outlined),
            title: const Text('تبويبات الشريط السفلي'),
            subtitle: Text(s.navTabs.map((t) => t.label).join(' · ')),
            trailing: const Icon(Icons.chevron_left),
            onTap: () => open(const TabsScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.dashboard_customize_outlined),
            title: const Text('ترتيب الصفحة الرئيسية'),
            subtitle: const Text('رتّب البطاقات وأخفِ ما لا تستخدمه'),
            trailing: const Icon(Icons.chevron_left),
            onTap: () => open(const HomeLayoutScreen()),
          ),
          const Divider(),
          SwitchListTile(
            secondary: const Icon(Icons.visibility_off_outlined),
            title: const Text('إخفاء المبالغ'),
            subtitle: const Text('تظهر نقاط بدل الأرقام. تجده أيضاً برمز العين أعلى الصفحة الرئيسية'),
            value: s.hideAmounts,
            onChanged: s.setHideAmounts,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.screenshot_monitor_outlined),
            title: const Text('منع تصوير الشاشة'),
            subtitle: const Text('يمنع لقطات الشاشة ويخفي محتوى التطبيق في قائمة التطبيقات الأخيرة'),
            value: s.secureScreen,
            onChanged: s.setSecureScreen,
          ),
        ],
      ),
    );
  }
}

/// Errors the app recovered from, to copy and send when something goes wrong.
class ErrorLogScreen extends StatelessWidget {
  const ErrorLogScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('سجل الأخطاء'),
      actions: [
        IconButton(
          tooltip: 'نسخ الكل',
          icon: const Icon(Icons.copy_all_outlined),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: ErrorLog.asText()));
            showMessage('نُسخ السجل. الصقه في المحادثة.');
          },
        ),
        IconButton(tooltip: 'مسح', icon: const Icon(Icons.delete_sweep_outlined), onPressed: ErrorLog.clear),
      ],
    ),
    body: ValueListenableBuilder<List<ErrorEntry>>(
      valueListenable: ErrorLog.entries,
      builder: (context, list, _) => list.isEmpty
          ? const Center(
              child: EmptyHint(
                icon: Icons.verified_outlined,
                text: 'لا أخطاء مسجلة.\nإن ظهرت مشكلة ستجد تفاصيلها هنا.',
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.only(bottom: 32),
              itemCount: list.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final e = list[i];
                return ListTile(
                  title: Text(e.message, maxLines: 4, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${formatShortDate(e.at)} · ${formatTime(e.at)} · ${e.where}'),
                  onTap: () async {
                    await Clipboard.setData(ClipboardData(text: e.toString()));
                    showMessage('نُسخ الخطأ');
                  },
                );
              },
            ),
    ),
  );
}

/// Records that do not add up, each opening where it can be fixed.
class IntegrityScreen extends StatelessWidget {
  const IntegrityScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final list = s.checkRecords();
    return Scaffold(
      appBar: AppBar(title: const Text('فحص سلامة الأرقام')),
      body: list.isEmpty
          ? Center(
              child: EmptyHint(
                icon: Icons.verified_outlined,
                text: 'كل شيء سليم.\nفُحصت ${s.txns.length} عملية و${s.debts.length} دين ولم أجد ما يحتاج مراجعة.',
              ),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text('${list.length} ملاحظة تحتاج مراجعة. اضغط على أي منها لفتحها وتصحيحها.'),
                ),
                for (final f in list)
                  ListTile(
                    leading: Icon(Icons.error_outline, color: Theme.of(context).colorScheme.error),
                    title: Text(f.title),
                    subtitle: Text(f.detail),
                    trailing: f.txn != null || f.debt != null ? const Icon(Icons.chevron_left) : null,
                    onTap: () {
                      final debtId = f.debt?.id ?? (s.debt(f.txn?.debtId) != null ? f.txn!.debtId : null);
                      if (debtId != null) {
                        Navigator.of(context).push(MaterialPageRoute(builder: (_) => DebtDetailScreen(debtId: debtId)));
                      } else if (f.txn != null) {
                        Navigator.of(context).push(MaterialPageRoute(builder: (_) => AddTxnScreen(existing: f.txn)));
                      }
                    },
                  ),
              ],
            ),
    );
  }
}

/// Zakat on money: 2.5% of what was held for a lunar year, above the nisab.
class ZakatScreen extends StatefulWidget {
  const ZakatScreen({super.key});

  @override
  State<ZakatScreen> createState() => _ZakatScreenState();
}

class _ZakatScreenState extends State<ZakatScreen> {
  final _other = TextEditingController();
  final _nisab = TextEditingController();
  bool _withOwed = true, _lessDebts = true;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final p = context.read<AppState>().prefs;
    _nisab.text = p['zakat_nisab'] ?? '';
    _other.text = p['zakat_other'] ?? '';
    _withOwed = p['zakat_owed'] != '0';
    _lessDebts = p['zakat_debts'] != '0';
  }

  @override
  void dispose() {
    _other.dispose();
    _nisab.dispose();
    super.dispose();
  }

  Future<void> _remember() async {
    final s = context.read<AppState>();
    await s.setPref('zakat_nisab', _nisab.text.trim().isEmpty ? null : _nisab.text.trim());
    await s.setPref('zakat_other', _other.text.trim().isEmpty ? null : _other.text.trim());
    await s.setPref('zakat_owed', _withOwed ? null : '0');
    await s.setPref('zakat_debts', _lessDebts ? null : '0');
  }

  Future<void> _pickDate() async {
    final s = context.read<AppState>();
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(s.prefs['zakat_date'] ?? '') ?? now,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 2),
      helpText: 'موعد إخراج الزكاة القادم',
    );
    if (d != null) await s.setPref('zakat_date', dayString(d));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final b = s.zakatBase();
    final other = parseMoney(_other.text) ?? 0;
    final nisab = parseMoney(_nisab.text);
    final base = b.money + other + (_withOwed ? b.owedToMe : 0) - (_lessDebts ? b.iOwe : 0);
    final due = nisab != null && base >= nisab;
    final zakat = base > 0 ? (base * 25 / 1000).round() : 0;
    final date = DateTime.tryParse(s.prefs['zakat_date'] ?? '');
    Widget row(String label, int v, {TxnKind? kind}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          AmountText(v, kind: kind),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('حاسبة الزكاة')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  row('أرصدة حساباتك الآن', b.money),
                  if (other > 0) row('أموال أخرى (ذهب، أسهم، بضاعة)', other),
                  if (_withOwed && b.owedToMe > 0) row('لك عند الناس', b.owedToMe, kind: TxnKind.income),
                  if (_lessDebts && b.iOwe > 0) row('عليك للناس', b.iOwe, kind: TxnKind.expense),
                  const Divider(),
                  row('وعاء الزكاة', base),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: Text('الزكاة (2.5٪)', style: theme.textTheme.titleMedium)),
                      AmountText(nisab != null && !due ? 0 : zakat, style: theme.textTheme.titleLarge),
                    ],
                  ),
                  if (nisab == null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'اكتب النصاب أدناه ليتأكد التطبيق أن مالك بلغه.',
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
                      ),
                    )
                  else if (!due)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text('مالك أقل من النصاب، فلا زكاة عليه.', style: theme.textTheme.bodySmall),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _nisab,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'النصاب اليوم',
              suffixText: 'ر.س',
              helperText: 'قيمة 85 غراماً من الذهب أو 595 غراماً من الفضة بسعر اليوم',
              helperMaxLines: 2,
            ),
            onChanged: (_) => setState(_remember),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _other,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'أموال أخرى خارج التطبيق (اختياري)', suffixText: 'ر.س'),
            onChanged: (_) => setState(_remember),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('أضف ما لي عند الناس'),
            subtitle: const Text('الديون المرجو سدادها'),
            value: _withOwed,
            onChanged: (v) => setState(() {
              _withOwed = v;
              _remember();
            }),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('اطرح ما عليّ للناس'),
            value: _lessDebts,
            onChanged: (v) => setState(() {
              _lessDebts = v;
              _remember();
            }),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event_outlined),
            title: const Text('ذكّرني بموعد الزكاة'),
            subtitle: Text(date == null ? 'لم يُحدد موعد' : formatShortDate(date)),
            trailing: date == null
                ? null
                : IconButton(
                    tooltip: 'إلغاء التذكير',
                    icon: const Icon(Icons.close),
                    onPressed: () => s.setPref('zakat_date', null),
                  ),
            onTap: _pickDate,
          ),
          const SizedBox(height: 8),
          Text(
            'الحساب تقريبي للمال النقدي الذي حال عليه الحول. في تفاصيل الديون والذهب والأسهم يختلف الحكم، فارجع فيها لأهل العلم.',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
          ),
        ],
      ),
    );
  }
}

/// Compares one account with the bank's statement and helps find what differs.
class ReconcileScreen extends StatefulWidget {
  final String? accountId;
  const ReconcileScreen({super.key, this.accountId});

  @override
  State<ReconcileScreen> createState() => _ReconcileScreenState();
}

class _ReconcileScreenState extends State<ReconcileScreen> {
  late String? _accountId = widget.accountId;
  DateTime _date = DateTime.now();
  final _actual = TextEditingController();
  final _checked = <String>{};

  @override
  void dispose() {
    _actual.dispose();
    super.dispose();
  }

  static int? _signed(String text) {
    final t = text.trim().replaceAll('−', '-');
    if (t.startsWith('-')) {
      final v = parseMoney(t.substring(1));
      return v == null ? null : -v;
    }
    if (t == '0') return 0;
    return parseMoney(t);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final id = _accountId;
    final mine = id == null ? null : s.accountBalanceAt(id, _date);
    final actual = _signed(_actual.text);
    final diff = mine == null || actual == null ? null : actual - mine;
    final from = DateTime(_date.year, _date.month, _date.day - 31);
    final end = DateTime(_date.year, _date.month, _date.day + 1);
    final list = id == null
        ? <Txn>[]
        : s.txns
              .where(
                (t) => (t.accountId == id || t.toAccountId == id) && !t.date.isBefore(from) && t.date.isBefore(end),
              )
              .toList();
    final suspects = diff == null || diff == 0 ? <Txn>[] : list.where((t) => t.amount == diff.abs()).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('مطابقة كشف البنك')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          DropdownButtonFormField<String>(
            initialValue: _accountId,
            decoration: const InputDecoration(labelText: 'الحساب'),
            items: [for (final a in s.activeAccounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
            onChanged: (v) => setState(() {
              _accountId = v;
              _checked.clear();
            }),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _actual,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                  decoration: const InputDecoration(labelText: 'الرصيد في البنك', suffixText: 'ر.س'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: _date,
                    firstDate: DateTime(2020),
                    lastDate: DateTime.now(),
                  );
                  if (d != null) setState(() => _date = d);
                },
                icon: const Icon(Icons.event_outlined),
                label: Text(formatShortDate(_date)),
              ),
            ],
          ),
          if (mine != null) ...[
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Row(
                      children: [
                        const Expanded(child: Text('الرصيد في التطبيق بذلك التاريخ')),
                        AmountText(mine),
                      ],
                    ),
                    if (diff != null) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              diff == 0
                                  ? 'مطابق تماماً'
                                  : diff > 0
                                  ? 'في البنك أكثر: دخل لم يُسجل أو مصروف زائد'
                                  : 'في البنك أقل: مصروف لم يُسجل أو دخل زائد',
                              style: theme.textTheme.titleSmall,
                            ),
                          ),
                          if (diff != 0)
                            AmountText(diff.abs(), kind: diff > 0 ? TxnKind.income : TxnKind.expense)
                          else
                            Icon(Icons.verified, color: theme.colorScheme.primary),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
          if (suspects.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('عمليات بنفس مبلغ الفرق (قد تكون مكررة أو غير منفذة في البنك)', style: theme.textTheme.titleSmall),
            Card(child: Column(children: [for (final t in suspects) TxnTile(t)])),
          ],
          if (diff != null && diff != 0) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () async {
                await s.adjustBalance(id!, s.balanceOf(id) + diff, _date);
                showMessage('سُجّل الفرق عملية «تسوية رصيد» ظاهرة في السجل');
              },
              icon: const Icon(Icons.balance_outlined),
              label: const Text('لم أجد السبب: سجّل الفرق كتسوية'),
            ),
          ],
          if (list.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              'عمليات آخر شهر (${_checked.length} من ${list.length} رُوجعت): علّم ما تجده في كشف البنك',
              style: theme.textTheme.titleSmall,
            ),
            for (final t in list)
              CheckboxListTile(
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                value: _checked.contains(t.id),
                onChanged: (v) => setState(() => v == true ? _checked.add(t.id) : _checked.remove(t.id)),
                title: Text(_name(s, t)),
                subtitle: Text([formatShortDate(t.date), if (t.note.isNotEmpty) t.note].join(' · ')),
                secondary: AmountText(t.amount, kind: _effect(t, id!)),
              ),
          ],
        ],
      ),
    );
  }

  static String _name(AppState s, Txn t) {
    final d = s.debt(t.debtId);
    if (d != null) return 'دين: ${d.person}';
    if (t.kind == TxnKind.transfer) return 'تحويل';
    return s.category(t.categoryId)?.name ?? 'غير مصنف';
  }

  /// How the transaction moved this account: in (income) or out (expense).
  static TxnKind _effect(Txn t, String id) => switch (t.kind) {
    TxnKind.income || TxnKind.debtIn => TxnKind.income,
    TxnKind.expense || TxnKind.debtOut => TxnKind.expense,
    TxnKind.transfer => t.toAccountId == id ? TxnKind.income : TxnKind.expense,
  };
}
