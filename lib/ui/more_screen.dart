import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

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
import 'reports_screen.dart';
import 'debts_screen.dart';
import 'freelance_screen.dart';
import 'purchases_screen.dart';
import 'tools_screens.dart';
import 'txns_screen.dart';
import 'update_screen.dart';

const appVersion = '0.9.3';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<SyncService>();
    final s = context.watch<AppState>();
    void open(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    final findings = s.checkRecords().length;
    return Scaffold(
      appBar: AppBar(title: const Text('المزيد')),
      body: ListView(
        children: [
          // Screens that are not in the bottom bar are reached from here.
          for (final t in NavTab.values.where((t) => !s.navTabs.contains(t)))
            ListTile(
              leading: Icon(switch (t) {
                NavTab.txns => Icons.list_alt_outlined,
                NavTab.debts => Icons.handshake_outlined,
                NavTab.purchases => Icons.shopping_basket_outlined,
                NavTab.freelance => Icons.laptop_outlined,
                NavTab.reports => Icons.bar_chart,
              }),
              title: Text(t.label),
              subtitle: t == NavTab.reports ? const Text('الدخل والمصروف والديون ورسوم الشهور') : null,
              onTap: () => open(switch (t) {
                NavTab.txns => const TxnsScreen(),
                NavTab.debts => const DebtsScreen(),
                NavTab.purchases => const PurchasesScreen(),
                NavTab.freelance => const FreelanceScreen(),
                NavTab.reports => const ReportsScreen(),
              }),
            ),
          ListTile(
            leading: const Icon(Icons.account_balance_wallet_outlined),
            title: const Text('الحسابات'),
            subtitle: const Text('النقدي والبنوك والبطاقات وأرصدتها'),
            onTap: () => open(const AccountsScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.category_outlined),
            title: const Text('التصنيفات'),
            subtitle: const Text('ترتيب التصنيفات والتسوق والمقتنيات والسيارة'),
            onTap: () => open(const CategoriesScreen()),
          ),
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
              if (ok == true) await s.setSimpleMode(true);
            },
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
          ListTile(
            leading: const Icon(Icons.history),
            title: const Text('سجل التعديلات والحذف'),
            subtitle: const Text('كل عملية عُدّلت أو حُذفت ومتى'),
            onTap: () => open(const ChangeLogScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.pie_chart_outline),
            title: const Text('الميزانيات'),
            subtitle: const Text('حد شهري لكل تصنيف مع تنبيه عند الاقتراب'),
            onTap: () => open(const BudgetsScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.savings_outlined),
            title: const Text('أهداف الادخار'),
            subtitle: const Text('حدّد هدفاً وتابع تقدّمك'),
            onTap: () => open(const GoalsScreen()),
          ),
          const BankSmsTile(),
          ListTile(
            leading: const Icon(Icons.fact_check_outlined),
            title: const Text('مطابقة كشف البنك'),
            subtitle: const Text('قارن رصيد حساب بالبنك واعثر على العملية الناقصة'),
            onTap: () => open(const ReconcileScreen()),
          ),
          ListTile(
            leading: Badge(isLabelVisible: findings > 0, label: Text('$findings'), child: const Icon(Icons.rule)),
            title: const Text('فحص سلامة الأرقام'),
            subtitle: Text(findings == 0 ? 'كل السجلات سليمة' : '$findings ملاحظة تحتاج مراجعة'),
            onTap: () => open(const IntegrityScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.volunteer_activism_outlined),
            title: const Text('حاسبة الزكاة'),
            subtitle: const Text('من أرصدتك وديونك، مع تذكير بالموعد'),
            onTap: () => open(const ZakatScreen()),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.palette_outlined),
            title: const Text('المظهر والخصوصية'),
            subtitle: const Text('فاتح أو داكن، التبويبات، ترتيب الرئيسية، إخفاء المبالغ'),
            onTap: () => open(const AppearanceScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.table_chart_outlined),
            title: const Text('استيراد وتصدير Excel'),
            subtitle: const Text('العمليات، ومنتجات التسوق والمقتنيات (تصدير واستيراد)'),
            onTap: () => _exportExcel(context),
          ),
          ListTile(
            leading: const Icon(Icons.picture_as_pdf_outlined),
            title: const Text('تقرير شهري PDF'),
            onTap: () async {
              final m = await pickMonth(context);
              if (m != null && context.mounted) {
                await _run(context, () => Exporter(context.read<AppState>()).sharePdf(m));
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.backup_outlined),
            title: const Text('نسخة احتياطية'),
            subtitle: const Text('نسخة تلقائية يومية في مجلد «مالي» داخل Documents، ويمكنك حفظ نسخة أو استعادتها'),
            onTap: () => _backup(context),
          ),
          const Divider(),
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
            leading: const Icon(Icons.cloud_sync_outlined),
            title: const Text('الحساب والمزامنة'),
            subtitle: Text(sync.signedIn ? 'مسجّل باسم ${sync.username}' : 'احفظ بياناتك في السحابة'),
            onTap: () => open(const AccountScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.family_restroom),
            title: const Text('المساحة العائلية'),
            subtitle: const Text('حسابات ومصروفات مشتركة مع العائلة'),
            onTap: () => open(const FamilyScreen()),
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
          const AboutListTile(
            icon: Icon(Icons.info_outline),
            applicationName: 'مالي',
            applicationVersion: appVersion,
            child: Text('عن التطبيق'),
          ),
        ],
      ),
    );
  }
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
