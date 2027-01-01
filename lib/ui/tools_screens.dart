import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';

import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../state/insights.dart';
import '../state/month_close.dart';
import '../state/prefs.dart';
import '../state/statement.dart';
import '../services/statement_pdf.dart';
import '../util/bank_statement.dart';
import '../util/error_log.dart';
import '../util/format.dart';
import 'add_txn_screen.dart';
import 'debt_detail_screen.dart';
import 'feedback.dart';
import 'home_layout_screen.dart';
import 'month_lock.dart';
import 'widgets.dart';
import '../edition.dart';
import 'unsaved_guard.dart';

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
          tooltip: tr('نسخ الكل'),
          icon: const Icon(Icons.copy_all_outlined),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: ErrorLog.asText()));
            showMessage('نُسخ السجل. الصقه في المحادثة.');
          },
        ),
        IconButton(tooltip: tr('مسح'), icon: const Icon(Icons.delete_sweep_outlined), onPressed: ErrorLog.clear),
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
                    tooltip: tr('إلغاء التذكير'),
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

  /// Statement PDFs shared from the bank's app, read once the account is known.
  final List<String>? sharedPdfs;
  const ReconcileScreen({super.key, this.accountId, this.sharedPdfs});

  @override
  State<ReconcileScreen> createState() => _ReconcileScreenState();
}

class _ReconcileScreenState extends State<ReconcileScreen> {
  late String? _accountId = widget.accountId;
  DateTime _date = DateTime.now();
  final _actual = TextEditingController();

  /// The bank's balance at the end of the month being closed.
  final _closeBal = TextEditingController();
  final _checked = <String>{};

  /// Matched automatically with the statement but unticked by hand.
  final _rejected = <String>{};

  /// Operations the attached statement matched (worked out on each build).
  Set<String> _auto = const {};
  bool _reading = false;

  bool _isOn(String id) => _checked.contains(id) || (_auto.contains(id) && !_rejected.contains(id));

  void _setOn(Iterable<String> ids, bool on) {
    for (final id in ids) {
      if (_auto.contains(id)) {
        on ? _rejected.remove(id) : _rejected.add(id);
        _checked.remove(id);
      } else {
        on ? _checked.add(id) : _checked.remove(id);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
    _pending = widget.sharedPdfs;
    if (_pending != null && _accountId != null) WidgetsBinding.instance.addPostFrameCallback((_) => _readShared());
  }

  /// Shared PDFs waiting for the account to be chosen.
  List<String>? _pending;

  Future<void> _readShared() async {
    final paths = _pending;
    if (paths == null || _accountId == null) return;
    setState(() => _pending = null);
    try {
      await _read([for (final p in paths) (name: p.split('/').last, bytes: () => File(p).readAsBytes())]);
    } finally {
      // The copies leave the phone's cache once read: statements stay only in the app.
      for (final p in paths) {
        try {
          File(p).deleteSync();
        } catch (_) {}
      }
    }
  }

  // What was ticked and typed is kept per account, so leaving and coming back loses nothing.
  String get _key => 'recon_${_accountId ?? ''}';

  void _load() {
    final p = context.read<AppState>().prefs;
    _checked
      ..clear()
      ..addAll((p['${_key}_checked'] ?? '').split(',').where((e) => e.isNotEmpty));
    _rejected
      ..clear()
      ..addAll((p['${_key}_unauto'] ?? '').split(',').where((e) => e.isNotEmpty));
    _actual.text = p['${_key}_bank'] ?? '';
    _date = DateTime.tryParse(p['${_key}_date'] ?? '') ?? DateTime.now();
  }

  Future<void> _keep() async {
    final s = context.read<AppState>();
    if (_accountId == null) return;
    await s.setPref('${_key}_checked', _checked.isEmpty ? null : _checked.join(','));
    await s.setPref('${_key}_unauto', _rejected.isEmpty ? null : _rejected.join(','));
    await s.setPref('${_key}_bank', _actual.text.trim().isEmpty ? null : _actual.text.trim());
    await s.setPref('${_key}_date', dayString(_date));
  }

  void _toggle(String id) {
    setState(() => _setOn([id], !_isOn(id)));
    _keep();
  }

  /// Reads one or more statement PDFs of this account (on the phone).
  Future<void> _attach() async {
    final id = _accountId;
    if (id == null) return;
    final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf']);
    if (files.isEmpty || !mounted) return;
    await _read([for (final f in files) (name: f.name, bytes: f.readAsBytes)]);
  }

  /// Reads statement PDFs into the chosen account.
  Future<void> _read(List<({String name, Future<Uint8List> Function() bytes})> files) async {
    final s = context.read<AppState>();
    final id = _accountId;
    if (id == null || !mounted) return;
    setState(() => _reading = true);
    var added = 0, had = 0, skipped = 0;
    final blank = <String>[];
    final empty = <String>[];
    final unreadable = <String>[];
    final unsaved = <String>[];
    try {
      for (final f in files) {
        final Uint8List bytes;
        try {
          bytes = await f.bytes();
        } catch (_) {
          unreadable.add(f.name);
          continue;
        }
        String? password;
        List<StmtRow>? rows;
        for (var tries = 0; rows == null && tries < 3; tries++) {
          try {
            final pw = password;
            final read = await readStatementPdfInBackground(bytes, password: pw);
            rows = read.rows;
            skipped += read.skipped;
            if (read.blankPages.isNotEmpty) blank.add('${f.name}: ${read.blankPages.join('، ')}');
          } on StatementLocked {
            if (!mounted) return;
            password = await _askPassword(f.name);
            if (password == null) break;
          } catch (e, st) {
            // Kept in «سجل الأخطاء» (on the phone) to see why a statement was not read.
            logError('statement ${f.name}', e is StatementUnread ? e : 'PDF: $e', e is StatementUnread ? null : st);
            break;
          }
        }
        if (rows == null || rows.isEmpty) {
          empty.add(f.name);
          continue;
        }
        try {
          final (a, b) = await s.addStatement(id, rows);
          added += a;
          had += b;
        } on StatementStorageException {
          unsaved.add(f.name);
        }
      }
    } finally {
      if (mounted) setState(() => _reading = false);
    }
    if (!mounted) return;
    showMessage(
      [
        if (unreadable.isNotEmpty) 'تعذّر فتح ${unreadable.join('، ')}. اختر الملفات مجددًا.',
        if (unsaved.isNotEmpty) 'تعذّر حفظ ${unsaved.join('، ')} على الجوال. أعد المحاولة.',
        if (added + had > 0) 'قُرئت ${added + had} عملية: جديدة $added${had > 0 ? '، وموجودة من قبل $had' : ''}',
        if (blank.isNotEmpty) '⚠ صفحات جدولها صورة على الأغلب فلم أقرأها، والمطابقة ناقصة: ${blank.join(' · ')}',
        if (skipped > 0)
          '⚠ $skipped ${skipped == 1 ? 'سطر بتاريخ' : 'أسطر بتاريخ'} في الكشف لم أقرأ مبلغه، فقد تكون المطابقة ناقصة',
        if (empty.isNotEmpty)
          'لم أجد جدول عمليات في ${empty.join('، ')}. أرسل لي ما في «سجل الأخطاء» (بلا مبالغ) لأعرف السبب',
      ].join('\n'),
    );
  }

  Future<String?> _askPassword(String name) {
    final c = TextEditingController();
    return showFormDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('الكشف محمي بكلمة مرور'),
        content: TextField(
          controller: c,
          autofocus: true,
          obscureText: true,
          decoration: InputDecoration(labelText: 'كلمة مرور $name', helperText: 'تُستعمل لفتح الملف فقط ولا تُحفظ'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('افتح')),
        ],
      ),
    );
  }

  /// Accounts with a finished month not yet matched and closed; a tap opens
  /// that account here.
  List<Widget> _notReconciled(BuildContext context, AppState s, String? id) {
    final theme = Theme.of(context);
    final late = [
      for (final a in s.activeAccounts)
        if (s.nextToClose(a.id) case final m?) (a: a, m: m),
    ];
    if (late.isEmpty) return const [];
    return [
      const SizedBox(height: 8),
      Card(
        color: theme.colorScheme.errorContainer,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.warning_amber_rounded, color: theme.colorScheme.onErrorContainer),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      late.length == 1 ? 'حساب لم يُطابَق بعد انتهاء الشهر' : 'حسابات لم تُطابَق بعد انتهاء الشهر',
                      style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onErrorContainer),
                    ),
                  ),
                ],
              ),
              for (final x in late)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  selected: x.a.id == id,
                  title: Text(x.a.name),
                  subtitle: Text(
                    s.closedThrough(x.a.id) == null
                        ? 'لم يُقفل أي شهر بعد، أولها ${formatMonth(x.m)}'
                        : 'آخر مُقفل ${formatMonth(s.closedThrough(x.a.id)!)}، التالي ${formatMonth(x.m)}',
                  ),
                  trailing: x.a.id == id ? const Icon(Icons.check) : const Icon(Icons.chevron_left),
                  onTap: x.a.id == id
                      ? null
                      : () {
                          setState(() {
                            _accountId = x.a.id;
                            _closeBal.clear();
                            _load();
                          });
                          if (_pending != null) _readShared();
                        },
                ),
            ],
          ),
        ),
      ),
    ];
  }

  /// The attached statements against the app.
  Widget _statementCard(BuildContext context, AppState s, String id, StatementCheck? c) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    final attach = _reading
        ? const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator())
        : OutlinedButton.icon(
            onPressed: _attach,
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: Text(c == null ? 'أرفق كشف الحساب (PDF)' : 'أرفق كشفاً آخر'),
          );
    if (c == null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('المطابقة الآلية مع كشف البنك', style: theme.textTheme.titleSmall),
              Text(
                'أرفق كشف هذا الحساب (ملف أو أكثر) فيطابق التطبيق كل عملية باليوم والمبلغ، ويعلّمها لك، '
                'ويعرض الفروقات. يُقرأ الملف في جوالك فقط.',
                style: small,
              ),
              const SizedBox(height: 8),
              attach,
            ],
          ),
        ),
      );
    }
    // What is in closed months was settled when they were closed.
    final inApp = [
      for (final r in c.missingInApp)
        if (!s.isClosedOn(id, r.date)) r,
    ];
    final inStmt = [
      for (final g in c.missingInStatement)
        if (!s.isClosedOn(id, g.first.date)) g,
    ];
    final possible = [
      for (final p in c.possible)
        if (!s.isClosedOn(id, p.rows.first.date)) p,
    ];
    final compared = c.rows.length - c.beforeStart;
    final last = c.lastBalance;
    Widget diffRow(String title, Widget trailing, {VoidCallback? onTap, String? sub}) => ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: sub == null ? null : Text(sub),
      trailing: trailing,
      onTap: onTap,
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text('كشف البنك المرفق', style: theme.textTheme.titleSmall)),
                IconButton(
                  tooltip: tr('احذف الكشوفات المرفقة'),
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    try {
                      await s.clearStatements(id);
                      if (mounted) showMessage('حُذفت كشوفات هذا الحساب من الجوال');
                    } on StatementStorageException {
                      if (mounted) showMessage('تعذّر حذف الكشوفات من الجوال. أعد المحاولة.');
                    }
                  },
                ),
              ],
            ),
            Text(
              [
                '${c.rows.length} عملية من ${formatShortDate(c.rows.first.date)} إلى ${formatShortDate(c.rows.last.date)}',
                'طوبقت آلياً ${c.matched.length} من $compared',
                if (c.beforeStart > 0 && c.start != null)
                  'لم تُقارن ${c.beforeStart} قبل أول عملية لهذا الحساب في التطبيق (${formatShortDate(c.start!)})',
              ].join('\n'),
              style: small,
            ),
            if (last != null && _actual.text.trim().isEmpty)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () {
                    setState(() {
                      _actual.text = formatMoney(last.$2, withCurrency: false).replaceAll(',', '');
                      _date = last.$1;
                    });
                    _keep();
                  },
                  child: Text('استعمل رصيد الكشف: ${formatMoney(last.$2)} في ${formatShortDate(last.$1)}'),
                ),
              ),
            if (inApp.isEmpty && inStmt.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Icon(Icons.verified, color: theme.colorScheme.primary),
                    const SizedBox(width: 6),
                    const Expanded(child: Text('لا فروقات: كل عمليات الكشف موجودة في التطبيق')),
                  ],
                ),
              ),
            if (inApp.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                initiallyExpanded: true,
                title: Text('في الكشف وليست في التطبيق (${inApp.length})'),
                subtitle: const Text('اضغط عملية لتسجيلها'),
                children: [
                  for (final r in inApp)
                    diffRow(
                      formatShortDate(r.date),
                      AmountText(r.amount.abs(), kind: r.amount < 0 ? TxnKind.expense : TxnKind.income),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => AddTxnScreen(fromStatement: (accountId: id, date: r.date, amount: r.amount)),
                        ),
                      ),
                    ),
                ],
              ),
            if (inStmt.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                initiallyExpanded: true,
                title: Text('في التطبيق وليست في الكشف (${inStmt.length})'),
                subtitle: const Text('مكررة، أو بتاريخ أو مبلغ مختلف، أو لم تُنفّذ في البنك'),
                children: [
                  for (final g in inStmt)
                    () {
                      final amt = g.fold(0, (a, t) => a + signedFor(t, id));
                      return diffRow(
                        g.length > 1 ? 'العمل الحر (${g.length} عمليات)' : _name(s, g.first),
                        AmountText(amt.abs(), kind: amt < 0 ? TxnKind.expense : TxnKind.income),
                        sub: [formatShortDate(g.first.date), if (g.first.note.isNotEmpty) g.first.note].join(' · '),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => s.debt(g.first.debtId) != null
                                ? DebtDetailScreen(debtId: g.first.debtId!)
                                : AddTxnScreen(existing: g.first),
                          ),
                        ),
                      );
                    }(),
                ],
              ),
            if (possible.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                initiallyExpanded: true,
                title: Text('مطابقات محتملة، راجعها (${possible.length})'),
                subtitle: const Text('لم تُعلَّم آلياً لأنها غير مؤكدة: علّم العملية بيدك إن صحّت'),
                children: [
                  for (final p in possible)
                    diffRow(
                      p.why,
                      Text(
                        p.rows
                            .map(
                              (r) => '${r.amount < 0 ? '−' : '+'}${formatMoney(r.amount.abs(), withCurrency: false)}',
                            )
                            .join(' '),
                        textDirection: TextDirection.ltr,
                      ),
                      sub: [
                        formatShortDate(p.rows.first.date),
                        for (final g in p.ops)
                          '${g.length > 1 ? 'العمل الحر' : _name(s, g.first)} ${formatMoney(g.fold(0, (a, t) => a + signedFor(t, id)).abs())}',
                      ].join(' · '),
                    ),
                ],
              ),
            const SizedBox(height: 4),
            attach,
          ],
        ),
      ),
    );
  }

  /// «إقفال الشهر»: the month's end balance against the bank's, a settlement
  /// for a gap left, then the month is closed and archived.
  Widget _closeCard(BuildContext context, AppState s, String id, DateTime month, StatementCheck? c) {
    final theme = Theme.of(context);
    final last = DateTime(month.year, month.month + 1, 0);
    final mine = s.accountBalanceAt(id, last);
    // The statement's balance on the month's last day with one.
    (DateTime, int)? fromStmt;
    for (final r in c?.rows ?? const <StmtRow>[]) {
      if (r.balance == null || r.date.isAfter(last) || r.date.isBefore(month)) continue;
      if (fromStmt == null || !r.date.isBefore(fromStmt.$1)) fromStmt = (r.date, r.balance!);
    }
    final bank = _signed(_closeBal.text);
    final gap = bank == null ? null : bank - mine;
    final unticked = [
      for (final t in s.txns)
        if ((t.accountId == id || t.toAccountId == id) &&
            !t.date.isBefore(month) &&
            !t.date.isAfter(DateTime(last.year, last.month, last.day, 23, 59)) &&
            !_isOn(t.id))
          t,
    ].length;
    final name = formatMonth(month);
    final cash = _isCash(s);
    return Card(
      color: theme.colorScheme.tertiaryContainer.withValues(alpha: 0.5),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('إقفال $name', style: theme.textTheme.titleSmall),
            Text(
              cash
                  ? 'طابق الشهر مرة واحدة: اكتب رصيد الحساب في نهايته، وسجّل أي فرق تسوية، ثم أقفله. '
                        'بعد الإقفال تُؤرشف عملياته فلا ترجع لمطابقتها، ولا تُعدّل حتى تفتحه من «المزيد ← الأشهر المقفلة».'
                  : 'طابق الشهر مرة واحدة: اكتب رصيد البنك في نهايته، وسجّل أي فرق تسوية، ثم أقفله. '
                        'بعد الإقفال تُؤرشف عملياته فلا ترجع لمطابقتها، ولا تُعدّل حتى تفتحه من «المزيد ← الأشهر المقفلة».',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: Text('رصيد التطبيق في ${formatShortDate(last)}')),
                AmountText(mine),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _closeBal,
              keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
              decoration: InputDecoration(
                labelText: cash ? 'رصيد الحساب في ${formatShortDate(last)}' : 'رصيد البنك في ${formatShortDate(last)}',
                suffixText: 'ر.س',
              ),
              onChanged: (_) => setState(() {}),
            ),
            if (fromStmt != null && _closeBal.text.trim().isEmpty)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () => setState(
                    () => _closeBal.text = formatMoney(fromStmt!.$2, withCurrency: false).replaceAll(',', ''),
                  ),
                  child: Text('من الكشف: ${formatMoney(fromStmt.$2)} في ${formatShortDate(fromStmt.$1)}'),
                ),
              ),
            if (gap != null && gap != 0) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      cash
                          ? (gap > 0 ? 'في الحساب أكثر بـ' : 'في الحساب أقل بـ')
                          : (gap > 0 ? 'في البنك أكثر بـ' : 'في البنك أقل بـ'),
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  AmountText(gap.abs(), kind: gap > 0 ? TxnKind.income : TxnKind.expense),
                ],
              ),
              Text(
                'ابحث عن السبب في العمليات أدناه، أو سجّل الفرق تسوية بتاريخ آخر يوم في الشهر '
                '(تصنيف «تسوية رصيد»، خارج الميزانية والمتوسطات).',
                style: theme.textTheme.bodySmall,
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.balance_outlined),
                  label: const Text('سجّل الفرق تسوية'),
                  onPressed: () async {
                    await s.adjustBalance(id, bank!, DateTime(last.year, last.month, last.day, 23, 59), atDate: true);
                    showMessage('سُجّلت تسوية ${formatMoney(gap.abs())} في ${formatShortDate(last)}');
                  },
                ),
              ),
            ],
            if (gap == 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Icon(Icons.verified, color: theme.colorScheme.primary),
                    const SizedBox(width: 6),
                    Expanded(child: Text(cash ? '$name مطابق' : '$name مطابق للبنك')),
                  ],
                ),
              ),
            if (unticked > 0 && gap == 0)
              Text(
                '$unticked ${unticked == 1 ? 'عملية' : 'عمليات'} من الشهر لم تُعلَّم، والرصيد مطابق، فلا بأس بالإقفال.',
                style: theme.textTheme.bodySmall,
              ),
            const SizedBox(height: 8),
            FilledButton.icon(
              icon: const Icon(Icons.lock_outline),
              label: Text('أقفل $name'),
              onPressed: gap != 0
                  ? null
                  : () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (c) => AlertDialog(
                          title: Text('إقفال $name؟'),
                          content: Text(
                            'تُؤرشف عمليات $name لهذا الحساب، ولا يُضاف إليه أو يُعدّل فيه شيء حتى تفتحه من «المزيد ← الأشهر المقفلة».',
                          ),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
                            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('أقفل')),
                          ],
                        ),
                      );
                      if (ok != true) return;
                      await s.closeMonth(id, month);
                      _load();
                      setState(() => _closeBal.clear());
                      showMessage('أُقفل $name');
                    },
            ),
          ],
        ),
      ),
    );
  }

  /// «كل الحسابات مطابقة حتى الآن»: every account at once; one that does not
  /// match is unticked and stays as it was.
  Future<void> _matchAll() async {
    final s = context.read<AppState>();
    final now = DateTime.now();
    final accounts = s.activeAccounts;
    final chosen = {for (final a in accounts) a.id};
    final closes = accounts.any((a) => s.nextToClose(a.id) != null);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('كل الحسابات مطابقة حتى الآن؟'),
          contentPadding: const EdgeInsets.fromLTRB(8, 16, 8, 0),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: [
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Text('تأكد أن هذه أرصدتك الفعلية. ألغِ تحديد أي حساب لا يطابق.'),
                ),
                for (final a in accounts)
                  CheckboxListTile(
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: chosen.contains(a.id),
                    title: Text(a.name),
                    secondary: AmountText(s.accountBalanceAt(a.id, now)),
                    onChanged: (v) => set(() => v == true ? chosen.add(a.id) : chosen.remove(a.id)),
                  ),
                if (closes)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Text(
                      'تُقفل الأشهر المنتهية لهذه الحسابات فلا تُعدّل عملياتها، وتفتحها من «المزيد ← الأشهر المقفلة».',
                      style: Theme.of(c).textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
            FilledButton(
              onPressed: chosen.isEmpty ? null : () => Navigator.pop(c, true),
              child: const Text('نعم، مطابقة'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final undo = await s.matchAll(chosen, now: now);
    void reload() {
      if (!mounted) return;
      setState(() {
        _closeBal.clear();
        _load();
      });
    }

    reload();
    showUndo('سُجّلت مطابقة الحسابات حتى الآن', () async {
      await undo();
      reload();
    });
  }

  /// A cash account has no bank: its texts say «الحساب».
  bool _isCash(AppState s) => s.account(_accountId)?.type == AccountType.cash;

  Future<void> _clearAll() async {
    final s = context.read<AppState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('مسح كل التصحيحات؟'),
        content: const Text('تُزال كل العلامات والرصيد المكتوب لهذا الحساب، لتبدأ المطابقة من جديد.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('امسح')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() {
      _checked.clear();
      _rejected.clear();
      _actual.clear();
      _date = DateTime.now();
    });
    for (final k in ['checked', 'unauto', 'bank', 'date', 'ok']) {
      await s.setPref('${_key}_$k', null);
    }
  }

  /// This account's balance after each of its operations.
  static Map<String, int> _balances(AppState s, String id) {
    var bal = s.account(id)?.openingBalance ?? 0;
    final out = <String, int>{};
    for (final t in s.txns.reversed) {
      if (t.accountId != id && t.toAccountId != id) continue;
      bal += _effect(t, id) == TxnKind.income ? t.amount : -t.amount;
      out[t.id] = bal;
    }
    return out;
  }

  @override
  void dispose() {
    _actual.dispose();
    _closeBal.dispose();
    // Left without choosing the account: the shared copies are not kept.
    for (final p in _pending ?? const <String>[]) {
      try {
        File(p).deleteSync();
      } catch (_) {}
    }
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
    final cash = _isCash(s);
    final actual = _signed(_actual.text);
    final diff = mine == null || actual == null ? null : actual - mine;
    final check = id == null || s.statementOf(id).isEmpty ? null : s.checkStatement(id);
    _auto = check?.autoTicked ?? const {};
    var from = DateTime(_date.year, _date.month, _date.day - 31);
    // With a statement: from its first day compared, so what it matched shows ticked.
    if (check != null && check.start != null) {
      for (final r in check.rows) {
        if (!r.date.isBefore(check.start!) && r.date.isBefore(from)) from = r.date;
      }
    }
    // Closed months are archived: their operations are not reconciled again.
    if (id != null && s.firstOpenDay(id).isAfter(from)) from = s.firstOpenDay(id);
    final end = DateTime(_date.year, _date.month, _date.day + 1);
    final list = id == null
        ? <Txn>[]
        : s.txns
              .where(
                (t) => (t.accountId == id || t.toAccountId == id) && !t.date.isBefore(from) && t.date.isBefore(end),
              )
              .toList();
    final balances = id == null ? const <String, int>{} : _balances(s, id);
    final suspects = diff == null || diff == 0 ? <Txn>[] : list.where((t) => t.amount == diff.abs()).toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(cash ? 'مطابقة رصيد الحساب' : 'مطابقة كشف البنك'),
        actions: [
          if (_checked.isNotEmpty || _rejected.isNotEmpty || _actual.text.isNotEmpty)
            IconButton(tooltip: tr('مسح كل التصحيحات'), icon: const Icon(Icons.restart_alt), onPressed: _clearAll),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          DropdownButtonFormField<String>(
            // Rebuilt when an account is picked from the warning below.
            key: ValueKey(_accountId),
            initialValue: _accountId,
            decoration: const InputDecoration(labelText: 'الحساب'),
            items: [for (final a in s.activeAccounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
            onChanged: (v) {
              setState(() {
                _accountId = v;
                _closeBal.clear();
                _load();
              });
              if (_pending != null) _readShared();
            },
          ),
          if (_pending == null && s.activeAccounts.isNotEmpty) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _matchAll,
              icon: const Icon(Icons.done_all),
              label: const Text('كل الحسابات مطابقة حتى الآن'),
            ),
          ],
          if (id != null)
            if (s.matchedAt(id) case final m?)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'آخر تأكيد للمطابقة ${formatShortDate(m.at)} برصيد ${formatMoney(m.balance)}',
                  style: theme.textTheme.bodySmall,
                ),
              ),
          ..._notReconciled(context, s, id),
          if (_pending != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Card(
                color: theme.colorScheme.primaryContainer,
                child: ListTile(
                  leading: const Icon(Icons.picture_as_pdf_outlined),
                  title: Text(_pending!.map((p) => p.split('/').last).join('، ')),
                  subtitle: const Text('اختر حساب هذا الكشف أعلاه ليُقرأ.'),
                ),
              ),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _actual,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                  decoration: InputDecoration(
                    labelText: cash ? 'الرصيد في الحساب' : 'الرصيد في البنك',
                    suffixText: 'ر.س',
                  ),
                  onChanged: (_) {
                    setState(() {});
                    _keep();
                  },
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
                  if (d != null) {
                    setState(() => _date = d);
                    _keep();
                  }
                },
                icon: const Icon(Icons.event_outlined),
                label: Text(formatShortDate(_date)),
              ),
            ],
          ),
          // Cash has no bank statement to attach.
          if (id != null && !isLite && (!cash || check != null || _reading)) ...[
            const SizedBox(height: 12),
            _statementCard(context, s, id, check),
          ],
          if (id != null && s.nextToClose(id) != null) ...[
            const SizedBox(height: 12),
            _closeCard(context, s, id, s.nextToClose(id)!, check),
          ],
          if (id != null && s.closedMonths(id).isNotEmpty)
            Card(
              margin: const EdgeInsets.only(top: 12),
              child: ExpansionTile(
                leading: const Icon(Icons.inventory_2_outlined),
                title: const Text('أرشيف المطابقة'),
                subtitle: Text('${s.closedMonths(id).length} شهر مقفل'),
                children: [
                  for (final m in s.closedMonths(id))
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.lock_outline, size: 18),
                      title: Text(formatMonth(m)),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => _ClosedMonthScreen(accountId: id, month: m),
                        ),
                      ),
                    ),
                ],
              ),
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
                                  ? (cash
                                        ? 'في الحساب أكثر: دخل لم يُسجل أو مصروف زائد'
                                        : 'في البنك أكثر: دخل لم يُسجل أو مصروف زائد')
                                  : (cash
                                        ? 'في الحساب أقل: مصروف لم يُسجل أو دخل زائد'
                                        : 'في البنك أقل: مصروف لم يُسجل أو دخل زائد'),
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
            Text(
              cash
                  ? 'عمليات بنفس مبلغ الفرق (قد تكون مكررة أو لم تتم)'
                  : 'عمليات بنفس مبلغ الفرق (قد تكون مكررة أو غير منفذة في البنك)',
              style: theme.textTheme.titleSmall,
            ),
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
              '${check == null ? 'عمليات آخر شهر' : 'العمليات'} (${list.where((t) => _isOn(t.id)).length} من ${list.length} رُوجعت): ${cash ? 'علّم ما تأكدت منه' : 'علّم ما تجده في كشف البنك'}',
              style: theme.textTheme.titleSmall,
            ),
            Text(
              'اضغط المربع (أو ما حوله) لتعليم العملية، واضغط العملية نفسها لتعديلها. يُحفظ ما تعلّمه تلقائياً.',
              style: theme.textTheme.bodySmall,
            ),
            for (final g in groupedForBank(list))
              g.length == 1
                  ? _row(context, s, g.single, id!, balances[g.single.id])
                  : _groupRow(context, s, g, id!, balances),
          ],
        ],
      ),
    );
  }

  /// One operation: the box on the side ticks it, the rest opens it to edit.
  Widget _row(BuildContext context, AppState s, Txn t, String id, int? after) {
    final theme = Theme.of(context);
    final on = _isOn(t.id);
    final auto = on && _auto.contains(t.id);
    final debt = s.debt(t.debtId);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 3),
      color: on ? theme.colorScheme.primaryContainer.withValues(alpha: 0.35) : null,
      child: Row(
        children: [
          InkWell(
            onTap: () => _toggle(t.id),
            child: SizedBox(
              width: 56,
              height: 64,
              child: Center(
                child: Checkbox(value: on, onChanged: (_) => _toggle(t.id)),
              ),
            ),
          ),
          Expanded(
            child: InkWell(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => debt != null ? DebtDetailScreen(debtId: debt.id) : AddTxnScreen(existing: t),
                ),
              ),
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(0, 8, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_name(s, t), maxLines: 1, overflow: TextOverflow.ellipsis),
                          Text(
                            [formatShortDate(t.date), ?txnTime(t), if (t.note.isNotEmpty) t.note].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall,
                          ),
                          if (auto) _autoLabel(theme),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        AmountText(t.amount, kind: _effect(t, id)),
                        if (after != null)
                          Text(
                            'الرصيد ${formatMoney(after)}',
                            textDirection: TextDirection.rtl,
                            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// «طوبقت آلياً»: ticked by the statement, not by hand.
  static Widget _autoLabel(ThemeData theme) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.auto_awesome, size: 14, color: theme.colorScheme.primary),
      const SizedBox(width: 4),
      Text('طوبقت آلياً مع الكشف', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary)),
    ],
  );

  final _opened = <String>{};

  /// Several operations that are one amount in the bank: one box ticks them all,
  /// a tap shows them (each opens to edit).
  Widget _groupRow(BuildContext context, AppState s, List<Txn> g, String id, Map<String, int> balances) {
    final theme = Theme.of(context);
    final on = g.every((t) => _isOn(t.id));
    final auto = on && g.every((t) => _auto.contains(t.id));
    final net = g.fold(0, (a, t) => a + (_effect(t, id) == TxnKind.income ? t.amount : -t.amount));
    final first = g.first;
    final open = _opened.contains(first.id);
    final main = g.firstWhere((t) => t.id.startsWith('fl-'), orElse: () => first);
    void toggle() {
      setState(() => _setOn(g.map((t) => t.id), !on));
      _keep();
    }

    final after = balances[first.id];
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 3),
      color: on ? theme.colorScheme.primaryContainer.withValues(alpha: 0.35) : null,
      child: Column(
        children: [
          Row(
            children: [
              InkWell(
                onTap: toggle,
                child: SizedBox(
                  width: 56,
                  height: 64,
                  child: Center(
                    child: Checkbox(value: on, onChanged: (_) => toggle()),
                  ),
                ),
              ),
              Expanded(
                child: InkWell(
                  onTap: () => setState(() => open ? _opened.remove(first.id) : _opened.add(first.id)),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(0, 8, 12, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      main.note.isNotEmpty ? 'العمل الحر: ${main.note}' : 'العمل الحر',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Icon(open ? Icons.expand_less : Icons.expand_more, size: 20),
                                ],
                              ),
                              Text(
                                [formatShortDate(first.date), ?txnTime(first)].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall,
                              ),
                              Text(
                                'يشمل ${g.length} عمليات فرعية (اضغط لعرضها)',
                                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary),
                              ),
                              if (auto) _autoLabel(theme),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            AmountText(net.abs(), kind: net >= 0 ? TxnKind.income : TxnKind.expense),
                            if (after != null)
                              Text(
                                'الرصيد ${formatMoney(after)}',
                                textDirection: TextDirection.rtl,
                                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (open)
            for (final t in g)
              ListTile(
                dense: true,
                contentPadding: const EdgeInsetsDirectional.only(start: 56, end: 12),
                title: Text(_name(s, t)),
                subtitle: t.note.isEmpty ? null : Text(t.note),
                trailing: AmountText(t.amount, kind: _effect(t, id)),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        s.debt(t.debtId) != null ? DebtDetailScreen(debtId: t.debtId!) : AddTxnScreen(existing: t),
                  ),
                ),
              ),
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

/// One closed month of an account: its operations, as they were reconciled.
class _ClosedMonthScreen extends StatelessWidget {
  final String accountId;
  final DateTime month;
  const _ClosedMonthScreen({required this.accountId, required this.month});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final end = DateTime(month.year, month.month + 1);
    final list = [
      for (final t in s.txns)
        if ((t.accountId == accountId || t.toAccountId == accountId) && !t.date.isBefore(month) && t.date.isBefore(end))
          t,
    ];
    return Scaffold(
      appBar: AppBar(title: Text('${formatMonth(month)} · ${s.account(accountId)?.name ?? ''}')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          ListTile(
            leading: const Icon(Icons.lock_outline),
            title: Text(
              'مقفل · الرصيد في نهايته ${formatMoney(s.accountBalanceAt(accountId, DateTime(end.year, end.month, 0)))}',
            ),
            subtitle: const Text('للتعديل افتحه من «المزيد ← الأشهر المقفلة»'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ClosedMonthsScreen())),
          ),
          if (list.isEmpty) const EmptyHint(icon: Icons.inbox_outlined, text: 'لا عمليات في هذا الشهر'),
          for (final t in list) TxnTile(t),
        ],
      ),
    );
  }
}
