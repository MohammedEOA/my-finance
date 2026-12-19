import 'package:package_info_plus/package_info_plus.dart';
import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'language_screen.dart';
import 'package:provider/provider.dart';

import '../edition.dart';
import '../services/purchases_excel.dart';

import '../services/bank_inbox.dart';
import '../services/export.dart';
import '../services/sync.dart';
import '../services/updater.dart';
import '../state/app_state.dart';
import '../state/insights.dart';
import '../state/prefs.dart';
import '../util/error_log.dart';
import '../util/format.dart';
import 'account_screen.dart';
import 'accounts_screen.dart';
import 'budgets_screen.dart';
import 'categories_screen.dart';
import 'change_log_screen.dart';
import 'family_screen.dart';
import 'goals_screen.dart';
import 'lock_gate.dart';
import 'month_lock.dart';
import 'reports_screen.dart';
import 'debts_screen.dart';
import 'freelance_screen.dart';
import 'purchases_screen.dart';
import 'tools_screens.dart';
import 'txns_screen.dart';
import 'update_screen.dart';

/// The installed version, from the app's package (set at start by [loadAppVersion]).
/// It was a constant left at 0.9.6, so the history and «ما الجديد» showed the wrong one.
String appVersion = '';

Future<void> loadAppVersion() async {
  try {
    appVersion = (await PackageInfo.fromPlatform()).version;
  } catch (_) {}
}

/// One thing the «المزيد» page leads to; also what the search looks through.
class _Entry {
  final IconData icon;
  final String title;
  final String sub;
  final String words; // extra words people may search with
  final String? group; // where it lives (null: on the page itself)
  final void Function(BuildContext) open;
  const _Entry(this.icon, this.title, this.sub, this.open, {this.words = '', this.group});
}

void _push(BuildContext context, Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));

const _customize = 'تخصيص التطبيق', _security = 'الأمان والنسخ', _help = 'المساعدة والسجلات';

Widget _tabScreen(NavTab t) => switch (t) {
  NavTab.txns => const TxnsScreen(),
  NavTab.debts => const DebtsScreen(),
  NavTab.purchases => const PurchasesScreen(),
  NavTab.freelance => const FreelanceScreen(),
  NavTab.reports => const ReportsScreen(),
};

IconData _tabIcon(NavTab t) => switch (t) {
  NavTab.txns => Icons.list_alt_outlined,
  NavTab.debts => Icons.handshake_outlined,
  NavTab.purchases => Icons.shopping_basket_outlined,
  NavTab.freelance => Icons.laptop_outlined,
  NavTab.reports => Icons.bar_chart,
};

/// «أدواتي»: the screens not in the bottom bar, then the money tools.
List<_Entry> _tools(AppState s) => [
  for (final t in s.allowedTabs.where((t) => !s.navTabs.contains(t)))
    _Entry(_tabIcon(t), t.label, '', (c) => _push(c, _tabScreen(t))),
  _Entry(
    Icons.account_balance_wallet_outlined,
    'الحسابات',
    'الأرصدة، ومطابقة كشف البنك، وتسوية الرصيد',
    (c) => _push(c, const AccountsScreen()),
    words: 'بنك كشف مطابقة رصيد تسوية بطاقة نقدي',
  ),
  _Entry(
    Icons.pie_chart_outline,
    'الميزانية',
    'الموازنة المتوقعة للأشهر القادمة، ومؤشرات، وحد لكل تصنيف',
    (c) => _push(c, const BudgetsScreen()),
    words: 'حد ميزانية موازنة توقع مؤشرات',
  ),
  _Entry(
    Icons.flag_outlined,
    'أهداف الادخار',
    'حدّد هدفاً وتابع تقدّمك',
    (c) => _push(c, const GoalsScreen()),
    words: 'ادخار توفير هدف',
  ),
  _Entry(
    Icons.volunteer_activism_outlined,
    'الزكاة',
    'من أرصدتك وديونك، مع تذكير بالموعد',
    (c) => _push(c, const ZakatScreen()),
    words: 'زكاة حاسبة',
  ),
  _Entry(
    Icons.category_outlined,
    'التصنيفات',
    'ترتيب التصنيفات والتسوق والمقتنيات والسيارة',
    (c) => _push(c, const CategoriesScreen()),
    words: 'تصنيف',
  ),
];

/// Everything inside the three groups, for the search.
List<_Entry> _inGroups() => [
  _Entry(
    Icons.palette_outlined,
    'المظهر والخصوصية',
    'فاتح أو داكن، التبويبات، ترتيب الرئيسية، إخفاء المبالغ',
    (c) => _push(c, const AppearanceScreen()),
    words: 'داكن ليلي ثيم شريط تبويبات ترتيب اخفاء مبالغ',
    group: _customize,
  ),
  _Entry(
    Icons.translate,
    'اللغة · Language',
    'العربية أو الإنجليزية، وتصحيح الترجمات',
    (c) => _push(c, const LanguageScreen()),
    words: 'لغة انجليزي ترجمة english language',
    group: _customize,
  ),
  if (!isLite)
    _Entry(
      Icons.sms_outlined,
      'رسائل البنك تلقائياً',
      'والمرسلون المتجاهلون',
      (c) => _push(c, const _Group(_customize)),
      words: 'رسائل sms بنك مرسل تجاهل',
      group: _customize,
    ),
  _Entry(
    Icons.shopping_basket_outlined,
    'وضع التسوق',
    'إخفاء كل شيء ما عدا قائمة التسوق',
    (c) => _push(c, const _Group(_customize)),
    words: 'تسوق بسيط',
    group: _customize,
  ),
  _Entry(
    Icons.fingerprint,
    'قفل التطبيق بالبصمة',
    'ومدة الغياب قبل طلبها',
    (c) => _push(c, const _Group(_security)),
    words: 'بصمة قفل امان',
    group: _security,
  ),
  _Entry(
    Icons.backup_outlined,
    'نسخة احتياطية',
    'حفظ نسخة أو استعادتها',
    (c) => _backup(c),
    words: 'نسخ استعادة احتياطي',
    group: _security,
  ),
  _Entry(
    Icons.table_chart_outlined,
    'استيراد وتصدير Excel',
    'العمليات ومنتجات التسوق والمقتنيات',
    (c) => _exportExcel(c),
    words: 'اكسل excel تصدير استيراد',
    group: _security,
  ),
  _Entry(
    Icons.lock_clock_outlined,
    'الأشهر المقفلة',
    'فتح آخر شهر مقفل لحساب',
    (c) => _push(c, const ClosedMonthsScreen()),
    words: 'اقفال مقفل شهر فتح مطابقة ارشيف',
    group: _security,
  ),
  _Entry(
    Icons.picture_as_pdf_outlined,
    'تقرير شهري PDF وتصدير Excel',
    'زر التصدير أعلى صفحة التقارير',
    (c) => showReportExport(c),
    words: 'pdf بي دي اف تقرير تصدير اكسل excel',
    group: 'التقارير',
  ),
  _Entry(
    Icons.history,
    'سجل التعديلات والحذف',
    'كل عملية عُدّلت أو حُذفت ومتى',
    (c) => _push(c, const ChangeLogScreen()),
    words: 'تعديل حذف سجل',
    group: _help,
  ),
  _Entry(
    Icons.rule,
    'فحص سلامة الأرقام',
    'أخطاء تجعل الأرصدة غير صحيحة',
    (c) => _push(c, const IntegrityScreen()),
    words: 'فحص سلامة ارقام',
    group: _help,
  ),
  _Entry(
    Icons.bug_report_outlined,
    'سجل الأخطاء',
    'انسخه وأرسله عند المشكلة',
    (c) => _push(c, const ErrorLogScreen()),
    words: 'خطا اخطاء',
    group: _help,
  ),
  _Entry(
    Icons.system_update_outlined,
    'تحديث التطبيق',
    'النسخة $appVersion وسجل النسخ',
    (c) => _push(c, const UpdateScreen()),
    words: 'تحديث نسخة اصدار',
    group: _help,
  ),
  _Entry(
    Icons.cloud_sync_outlined,
    'الحساب والمزامنة',
    'حفظ بياناتك في السحابة',
    (c) => _push(c, const AccountScreen()),
    words: 'سحابة مزامنة دخول كلمة مرور حساب',
  ),
  _Entry(
    Icons.family_restroom,
    'المساحة العائلية',
    'حسابات ومصروفات مشتركة مع العائلة',
    (c) => _push(c, const FamilyScreen()),
    words: 'عائلة مساحة دعوة',
  ),
];

class MoreScreen extends StatefulWidget {
  const MoreScreen({super.key});

  @override
  State<MoreScreen> createState() => _MoreScreenState();
}

class _MoreScreenState extends State<MoreScreen> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<SyncService>();
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final findings = s.checkRecords().length;
    final tools = _tools(s);
    final q = _q.text.trim();
    final family = s.listSpaces.map((x) => x.name).join('، ');
    return Scaffold(
      appBar: AppBar(title: const Text('المزيد')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          SearchBar(
            controller: _q,
            hintText: 'ابحث: بصمة، نسخة، زكاة…',
            leading: const Icon(Icons.search),
            elevation: const WidgetStatePropertyAll(0),
            trailing: [
              if (q.isNotEmpty)
                IconButton(tooltip: tr('مسح'), icon: const Icon(Icons.close), onPressed: () => setState(_q.clear)),
            ],
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          if (q.isNotEmpty)
            ..._results(context, [...tools, ..._inGroups()], q)
          else ...[
            Card(
              margin: EdgeInsets.zero,
              color: theme.colorScheme.primaryContainer,
              child: Column(
                children: [
                  ListTile(
                    leading: CircleAvatar(
                      child: Icon(sync.signedIn ? Icons.cloud_done_outlined : Icons.cloud_off_outlined),
                    ),
                    title: Text(sync.signedIn ? (sync.username ?? 'حسابك') : 'الحساب والمزامنة'),
                    subtitle: Text(
                      !sync.signedIn
                          ? 'غير مسجّل: احفظ بياناتك في السحابة'
                          : sync.error != null
                          ? 'تعذّرت آخر مزامنة، اضغط للتفاصيل'
                          : 'محفوظ في السحابة ✓',
                    ),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => _push(context, const AccountScreen()),
                  ),
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.family_restroom),
                    title: Text(family.isEmpty ? 'المساحة العائلية' : 'العائلة: $family'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => _push(context, const FamilyScreen()),
                  ),
                ],
              ),
            ),
            ValueListenableBuilder<UpdateInfo?>(
              valueListenable: Updater.available,
              builder: (context, u, _) => u == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Card(
                        margin: EdgeInsets.zero,
                        color: theme.colorScheme.tertiaryContainer,
                        child: ListTile(
                          leading: const Icon(Icons.system_update),
                          title: Text('نسخة جديدة ${u.version.isEmpty ? u.build : u.version} جاهزة'),
                          trailing: const Text('تحديث'),
                          onTap: () => _push(context, const UpdateScreen()),
                        ),
                      ),
                    ),
            ),
            const SizedBox(height: 16),
            Text('أدواتي', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 1.35,
              children: [for (final e in tools) _ToolCard(e)],
            ),
            const SizedBox(height: 16),
            Card(
              margin: EdgeInsets.zero,
              child: Column(
                children: [
                  _groupTile(
                    context,
                    Icons.tune,
                    _customize,
                    isLite ? 'المظهر · اللغة · وضع التسوق' : 'المظهر · اللغة · رسائل البنك · وضع التسوق',
                  ),
                  const Divider(height: 1),
                  _groupTile(context, Icons.shield_outlined, _security, 'قفل البصمة · النسخة الاحتياطية · Excel'),
                  const Divider(height: 1),
                  _groupTile(
                    context,
                    Icons.help_outline,
                    _help,
                    'سجل التعديلات · فحص الأرقام · الأخطاء · التحديث',
                    badge: findings,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _groupTile(BuildContext context, IconData icon, String title, String sub, {int badge = 0}) => ListTile(
    leading: Icon(icon),
    title: Text(title),
    subtitle: Text(sub),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (badge > 0) Badge(label: Text('$badge')),
        const SizedBox(width: 6),
        const Icon(Icons.chevron_left),
      ],
    ),
    onTap: () => _push(context, _Group(title)),
  );

  /// Matches in titles, descriptions and extra words; Arabic letters folded.
  List<Widget> _results(BuildContext context, List<_Entry> all, String q) {
    final hits = all.where((e) => matchesAr('${e.title} ${e.sub} ${e.words} ${e.group ?? ''}', q)).toList();
    if (hits.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.all(24),
          child: Text('لا يوجد «$q» في الإعدادات والأدوات', textAlign: TextAlign.center),
        ),
      ];
    }
    return [
      for (final e in hits)
        ListTile(
          leading: Icon(e.icon),
          title: Text(e.title),
          subtitle: Text(e.group == null ? e.sub : 'في: ${e.group}'),
          onTap: () => e.open(context),
        ),
    ];
  }
}

class _ToolCard extends StatelessWidget {
  final _Entry e;
  const _ToolCard(this.e);

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => e.open(context),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(e.icon, size: 28),
          const SizedBox(height: 6),
          Text(e.title, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
      ),
    ),
  );
}

/// One of the three groups of «المزيد», opened.
class _Group extends StatelessWidget {
  final String title;
  const _Group(this.title);

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final findings = s.checkRecords().length;
    void open(Widget w) => _push(context, w);
    final children = switch (title) {
      _customize => <Widget>[
        ListTile(
          leading: const Icon(Icons.palette_outlined),
          title: const Text('المظهر والخصوصية'),
          subtitle: const Text('فاتح أو داكن، التبويبات، ترتيب الرئيسية، إخفاء المبالغ'),
          onTap: () => open(const AppearanceScreen()),
        ),
        const LanguageTile(),
        if (!isLite) const BankSmsTile(),
        ListTile(
          leading: const Icon(Icons.shopping_basket_outlined),
          title: const Text('وضع التسوق'),
          subtitle: const Text('إخفاء كل شيء ما عدا قائمة التسوق (مناسب لأفراد العائلة)'),
          onTap: () async {
            final ok = await showDialog<bool>(
              context: context,
              builder: (d) => AlertDialog(
                title: const Text('التحويل إلى وضع التسوق؟'),
                content: const Text(
                  'تظهر قائمة التسوق فقط. بياناتك لا تُحذف، وترجع لكل الخصائص من القائمة ⋮ أعلى الشاشة.',
                ),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
                  FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('تحويل')),
                ],
              ),
            );
            if (ok == true) {
              await s.setSimpleMode(true);
              if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
            }
          },
        ),
      ],
      _security => <Widget>[
        SwitchListTile(
          secondary: const Icon(Icons.fingerprint),
          title: const Text('قفل التطبيق بالبصمة'),
          subtitle: Text('يُطلب عند فتح التطبيق، أو عند رجوعك بعد غياب أكثر من ${minutesLabel(s.lockMinutes)}'),
          value: s.lockEnabled,
          onChanged: (v) async {
            final messenger = ScaffoldMessenger.of(context);
            if (v) {
              final err = await verifyLockAvailable();
              if (err != null) {
                messenger.showSnackBar(SnackBar(content: Text(err)));
                return;
              }
            }
            await s.setLock(v);
          },
        ),
        if (s.lockEnabled)
          ListTile(
            leading: const SizedBox(width: 24),
            title: const Text('اطلب البصمة بعد غياب'),
            trailing: DropdownButton<int>(
              value: s.lockMinutes,
              underline: const SizedBox(),
              items: const [
                DropdownMenuItem(value: 1, child: Text('دقيقة')),
                DropdownMenuItem(value: 5, child: Text('5 دقائق')),
                DropdownMenuItem(value: 15, child: Text('15 دقيقة')),
                DropdownMenuItem(value: 30, child: Text('30 دقيقة')),
                DropdownMenuItem(value: 60, child: Text('ساعة')),
              ],
              onChanged: (v) => s.setLockMinutes(v ?? 5),
            ),
          ),
        ListTile(
          leading: const Icon(Icons.backup_outlined),
          title: const Text('نسخة احتياطية'),
          subtitle: const Text('نسخة تلقائية يومية في مجلد «مالي» داخل Documents، ويمكنك حفظ نسخة أو استعادتها'),
          onTap: () => _backup(context),
        ),
        ListTile(
          leading: const Icon(Icons.table_chart_outlined),
          title: const Text('استيراد وتصدير Excel'),
          subtitle: const Text('العمليات، ومنتجات التسوق والمقتنيات (تصدير واستيراد)'),
          onTap: () => _exportExcel(context),
        ),
        ListTile(
          leading: const Icon(Icons.lock_clock_outlined),
          title: const Text('الأشهر المقفلة'),
          subtitle: const Text('الأشهر المطابقة مع البنك، وفتح آخر شهر مقفل لتصحيحه'),
          onTap: () => open(const ClosedMonthsScreen()),
        ),
      ],
      _ => <Widget>[
        ListTile(
          leading: const Icon(Icons.history),
          title: const Text('سجل التعديلات والحذف'),
          subtitle: const Text('كل عملية عُدّلت أو حُذفت ومتى'),
          onTap: () => open(const ChangeLogScreen()),
        ),
        ListTile(
          leading: Badge(isLabelVisible: findings > 0, label: Text('$findings'), child: const Icon(Icons.rule)),
          title: const Text('فحص سلامة الأرقام'),
          subtitle: Text(findings == 0 ? 'كل السجلات سليمة' : '$findings ملاحظة تحتاج مراجعة'),
          onTap: () => open(const IntegrityScreen()),
        ),
        ValueListenableBuilder<List<ErrorEntry>>(
          valueListenable: ErrorLog.entries,
          builder: (context, list, _) => ListTile(
            leading: const Icon(Icons.bug_report_outlined),
            title: const Text('سجل الأخطاء'),
            subtitle: Text(list.isEmpty ? 'لا أخطاء مسجلة' : '${list.length} خطأ مسجل، انسخه وأرسله عند المشكلة'),
            onTap: () => open(const ErrorLogScreen()),
          ),
        ),
        ValueListenableBuilder<UpdateInfo?>(
          valueListenable: Updater.available,
          builder: (context, u, _) => ListTile(
            leading: Badge(isLabelVisible: u != null, child: const Icon(Icons.system_update_outlined)),
            title: const Text('تحديث التطبيق'),
            subtitle: Text(
              u == null ? 'النسخة $appVersion · تحقق من وجود نسخة جديدة' : 'نسخة جديدة متاحة، اضغط للتحديث',
            ),
            onTap: () => open(const UpdateScreen()),
          ),
        ),
        AboutListTile(
          icon: const Icon(Icons.info_outline),
          applicationName: 'مالي',
          applicationVersion: appVersion,
          child: const Text('عن التطبيق'),
        ),
      ],
    };
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(children: children),
    );
  }
}

/// Reports' export button: the monthly PDF, or transactions to Excel.
Future<void> showReportExport(BuildContext context) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ListTile(dense: true, title: Text('تصدير')),
          ListTile(
            leading: const Icon(Icons.picture_as_pdf_outlined),
            title: const Text('تقرير شهري PDF'),
            onTap: () => Navigator.pop(c, 'pdf'),
          ),
          ListTile(
            leading: const Icon(Icons.table_chart_outlined),
            title: const Text('عمليات شهر إلى Excel'),
            onTap: () => Navigator.pop(c, 'month'),
          ),
          ListTile(
            leading: const Icon(Icons.table_chart_outlined),
            title: const Text('كل العمليات إلى Excel'),
            onTap: () => Navigator.pop(c, 'all'),
          ),
        ],
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  final ex = Exporter(context.read<AppState>());
  if (choice == 'all') return _run(context, () => ex.shareExcel());
  final m = await pickMonth(context);
  if (m == null || !context.mounted) return;
  await _run(context, () => choice == 'pdf' ? ex.sharePdf(m) : ex.shareExcel(month: m));
}

Future<void> _run(BuildContext context, Future<void> Function() job) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await job();
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('تعذّر التصدير: $e')));
  }
}

Future<void> _exportExcel(BuildContext context) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(dense: true, title: Text('العمليات')),
            ListTile(title: const Text('كل العمليات'), onTap: () => Navigator.pop(c, 'all')),
            ListTile(title: const Text('شهر محدد'), onTap: () => Navigator.pop(c, 'month')),
            const Divider(),
            const ListTile(
              dense: true,
              title: Text('منتجات المشتريات'),
              subtitle: Text(
                'عدّل الملف في Excel ثم استورده؛ الصفوف تُطابق بالمعرّف أو الاسم، وترتيبها يصبح ترتيب التطبيق',
              ),
            ),
            ListTile(title: const Text('تصدير التسوق (الأصناف والماركات)'), onTap: () => Navigator.pop(c, 'shop')),
            ListTile(title: const Text('تصدير المقتنيات'), onTap: () => Navigator.pop(c, 'wish')),
            ListTile(title: const Text('تصدير التسوق والمقتنيات'), onTap: () => Navigator.pop(c, 'both')),
            ListTile(
              leading: const Icon(Icons.file_download_outlined),
              title: const Text('استيراد من ملف Excel'),
              onTap: () => Navigator.pop(c, 'import'),
            ),
          ],
        ),
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  final s = context.read<AppState>();
  if (choice == 'shop' || choice == 'wish' || choice == 'both') {
    await _run(context, () => PurchasesExcel(s).share(shop: choice != 'wish', wish: choice != 'shop'));
    return;
  }
  if (choice == 'import') {
    final messenger = ScaffoldMessenger.of(context);
    final msg = await PurchasesExcel(s).pickAndImport();
    messenger.showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 6)));
    return;
  }
  DateTime? month;
  if (choice == 'month') {
    month = await pickMonth(context);
    if (month == null) return;
  }
  if (!context.mounted) return;
  await _run(context, () => Exporter(context.read<AppState>()).shareExcel(month: month));
}

Future<void> _backup(BuildContext context) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.upload_file),
            title: const Text('حفظ نسخة احتياطية'),
            subtitle: const Text('أرسلها لنفسك أو احفظها في Drive'),
            onTap: () => Navigator.pop(c, 'save'),
          ),
          ListTile(
            leading: const Icon(Icons.restore),
            title: const Text('استعادة من ملف'),
            subtitle: const Text('يدمج الملف مع بياناتك الحالية دون حذف شيء'),
            onTap: () => Navigator.pop(c, 'restore'),
          ),
        ],
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  final exporter = Exporter(context.read<AppState>());
  final messenger = ScaffoldMessenger.of(context);
  if (choice == 'save') {
    await _run(context, exporter.shareBackup);
  } else {
    final msg = await exporter.restoreBackup();
    messenger.showSnackBar(SnackBar(content: Text(msg)));
  }
}

/// Simple month picker: the last 24 months.
Future<DateTime?> pickMonth(BuildContext context) {
  final now = DateTime.now();
  final months = [for (var i = 0; i < 24; i++) DateTime(now.year, now.month - i)];
  return showModalBottomSheet<DateTime>(
    context: context,
    builder: (c) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [for (final m in months) ListTile(title: Text(formatMonth(m)), onTap: () => Navigator.pop(c, m))],
      ),
    ),
  );
}

String minutesLabel(int m) => switch (m) {
  1 => 'دقيقة',
  60 => 'ساعة',
  _ when m <= 10 => '$m دقائق',
  _ => '$m دقيقة',
};

/// Turns on reading bank messages as they arrive.
class BankSmsTile extends StatefulWidget {
  const BankSmsTile({super.key});

  @override
  State<BankSmsTile> createState() => _BankSmsTileState();
}

class _BankSmsTileState extends State<BankSmsTile> with WidgetsBindingObserver {
  bool _granted = false;
  bool _asked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the permission prompt or the phone's settings.
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    final g = await BankInbox.granted();
    if (!mounted) return;
    setState(() => _granted = g);
    if (_asked && g && !BankInbox.enabled.value) await BankInbox.setEnabled(true);
  }

  Future<void> _turnOn() async {
    if (await BankInbox.granted()) return BankInbox.setEnabled(true);
    _asked = true;
    await BankInbox.request();
    await Future<void>.delayed(const Duration(milliseconds: 800));
    if (await BankInbox.granted() || !mounted) return _load();
    // Android may block SMS for apps installed from a file until allowed by hand.
    await showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('اسمح بقراءة الرسائل'),
        content: const Text(
          'إن لم تظهر نافذة الإذن أو ظهر أن الإعداد مقيد:\n'
          '1. افتح معلومات التطبيق من الزر أدناه.\n'
          '2. اضغط ⋮ أعلى الشاشة ثم «السماح بالإعدادات المقيدة».\n'
          '3. ادخل «الأذونات» ثم «الرسائل القصيرة SMS» واختر «السماح».\n'
          'ثم ارجع للتطبيق وسيعمل تلقائياً.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('لاحقاً')),
          FilledButton(
            onPressed: () {
              Navigator.pop(d);
              BankInbox.openSettings();
            },
            child: const Text('معلومات التطبيق'),
          ),
        ],
      ),
    );
  }

  Future<void> _ignored() async {
    final list = await BankInbox.ignoredSenders();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              const ListTile(
                title: Text('المرسلون المتجاهلون'),
                subtitle: Text('لا تُقرأ رسائلهم. أضف مرسلاً من زر × على رسالته في الرئيسية.'),
              ),
              if (list.isEmpty) const ListTile(title: Text('لا يوجد')),
              for (final x in list)
                ListTile(
                  leading: const Icon(Icons.block),
                  title: Text(x),
                  trailing: TextButton(
                    onPressed: () async {
                      await BankInbox.unignoreSender(x);
                      set(() => list.remove(x));
                    },
                    child: const Text('إلغاء التجاهل'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: BankInbox.enabled,
    builder: (context, on, _) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _switch(on),
        if (on && _granted)
          ListTile(leading: const Icon(Icons.block), title: const Text('المرسلون المتجاهلون'), onTap: _ignored),
      ],
    ),
  );

  Widget _switch(bool on) => SwitchListTile(
    secondary: const Icon(Icons.sms_outlined),
    title: const Text('رسائل البنك تلقائياً'),
    subtitle: Text(
      on && _granted
          ? 'كل رسالة شراء أو سحب أو حوالة تصلك كإشعار، وتظهر في الرئيسية لتسجيلها بضغطة'
          : on
          ? 'مفعّل لكن إذن الرسائل غير ممنوح بعد. اضغط لإكماله'
          : 'يقرأ رسائل البنك عند وصولها ويجهز العملية للتسجيل. لا يرسل شيئاً خارج جوالك',
    ),
    value: on && _granted,
    onChanged: (v) => v ? _turnOn() : BankInbox.setEnabled(false),
  );
}
