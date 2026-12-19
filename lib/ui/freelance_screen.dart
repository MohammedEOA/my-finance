import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:flutter/services.dart';

import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../mishwar/finance.dart';
import '../mishwar/device.dart' show copyText, openLink;
import '../mishwar/messages.dart' show weekAddMessage, whatsappUrl;
import '../mishwar/store.dart';
import '../mishwar/ui/history_screen.dart';
import '../mishwar/ui/lessons_screen.dart';
import '../mishwar/ui/lists_screen.dart';
import '../mishwar/ui/report_screen.dart';
import '../mishwar/ui/trip_screen.dart';
import '../mishwar/ui/widgets.dart' show confirm;
import '../state/app_state.dart';
import '../state/freelance.dart';
import '../util/format.dart';
import '../services/export.dart';
import '../services/bank_inbox.dart';
import '../util/error_log.dart';
import 'month_lock.dart';
import 'debt_detail_screen.dart';
import 'feedback.dart';
import 'space_switcher.dart';
import 'widgets.dart';
import 'unsaved_guard.dart';

/// Freelance work: amounts received and how they are split between me, a
/// first party paid once a week, and a second party paid right away.
class FreelanceScreen extends StatefulWidget {
  const FreelanceScreen({super.key});

  @override
  State<FreelanceScreen> createState() => _FreelanceScreenState();
}

class _FreelanceScreenState extends State<FreelanceScreen> {
  DateTime _week = freelanceWeekOf(freelanceWorkDay(DateTime.now()));

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final all = s.freelanceReceipts;
    final list = all.where((r) => freelanceWeekOf(r.date) == _week).toList();
    final weekly = s.freelanceWeekly;
    final weeks = s.freelanceWeeks();
    final current = freelanceWeekOf(freelanceWorkDay(DateTime.now()));
    final owed = weeks.fold(0, (a, w) => a + w.left);
    final arrears = weeks.where((w) => w.start.isBefore(current)).fold(0, (a, w) => a + w.left);
    final thisWeek = owed - arrears;
    final shown = weeks.where((w) => w.start == _week).firstOrNull;
    final weekCosts = s.freelanceWeekCosts(_week);
    // His share of what he received himself is counted as held and given
    // back in the settlement; shown here without that round trip.
    final hisOwn = list.where((r) => r.receivedByFirst).fold<int>(0, (a, r) => a + r.firstPart);
    final heldMine = (shown?.held ?? 0) - hisOwn;
    final owedByHim = (shown?.settled ?? 0) - hisOwn;
    int sum(int Function(FreelanceReceipt) f) => list.fold(0, (a, r) => a + f(r));
    final clients = s.clientTotals(list);
    MishwarStore? trips;
    try {
      trips = context.watch<MishwarStore>();
    } on ProviderNotFoundException {
      trips = null;
    }
    final account = trips == null ? null : s.weekAccount(trips, _week);
    // «l»: the «عمل حر» debt, with the weeks before this one not paid yet.
    final before =
        s.freelanceOtherDebt +
        weeks
            .where((w) => w.start.isBefore(_week))
            .fold<int>(0, (sum, w) => sum + w.left + (w.costCoverage[_week] ?? 0));

    // The week's record, newest first: trips (or receipts by hand), expenses and payments.
    final items = <(DateTime, Widget)>[
      for (final r in list)
        if (trips?.tripOfReceipt(r.id) case final t? when t.done)
          (t.doneAt ?? r.date, TripRow(trip: t))
        else
          (r.income?.createdAt ?? r.date, _receiptTile(context, s, r)),
      for (final c in s.freelanceWeekCostList(_week))
        (
          s.costTime(c),
          ListTile(
            leading: const Icon(Icons.remove_circle_outline),
            title: Text('منصرف: ${Freelance.costName(c)}'),
            subtitle: Text(
              '${formatShortDate(s.costTime(c))} ${TimeOfDay.fromDateTime(s.costTime(c)).format(context)} · ${s.account(c.accountId)?.name ?? ''}',
            ),
            trailing: AmountText(c.amount),
            onTap: () => freelanceCostSheet(context, trips, c),
          ),
        ),
      for (final p in s.freelanceWeekPayments(_week))
        (
          p.createdAt ?? p.date,
          ListTile(
            leading: const Icon(Icons.payments_outlined),
            title: Text(Freelance.isArrearsPayment(p) ? 'سداد متأخرات لـ$weekly' : 'سداد لـ$weekly'),
            subtitle: Text('${formatShortDate(p.date)} · ${s.account(p.accountId)?.name ?? ''}'),
            trailing: AmountText(p.amount),
            onTap: () => _paymentSheet(context, p),
          ),
        ),
    ]..sort((a, b) => b.$1.compareTo(a.$1));

    return Scaffold(
      appBar: AppBar(
        title: const Text('العمل الحر'),
        actions: [
          if (trips != null) ...[
            IconButton(
              tooltip: tr('سجل المشاوير'),
              icon: const Icon(Icons.history),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TripHistoryScreen())),
            ),
            IconButton(
              tooltip: tr('التقارير'),
              icon: const Icon(Icons.insights_outlined),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TripReportScreen())),
            ),
            IconButton(
              tooltip: tr('إعدادات العمل الحر'),
              icon: const Icon(Icons.tune),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TripListsScreen())),
            ),
          ],
          const SpaceSwitcher(),
          // Rarely needed now that trips record what they bring in.
          PopupMenuButton<String>(
            tooltip: tr('المزيد'),
            onSelected: (v) => switch (v) {
              'pdf' => _statement(context),
              'lessons' => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LessonsScreen())),
              'cost' => addFreelanceCostSheet(context, trips),
              _ => openFreelanceForm(context, null),
            },
            itemBuilder: (_) => [
              if (trips != null) const PopupMenuItem(value: 'lessons', child: Text('التصحيحات التلقائية')),
              const PopupMenuItem(value: 'add', child: Text('استلام مبلغ يدوي (بدون مشوار)')),
              if (weekly.isNotEmpty) const PopupMenuItem(value: 'cost', child: Text('منصرف للعمل الحر')),
              if (weekly.isNotEmpty) PopupMenuItem(value: 'pdf', child: Text('كشف حساب $weekly (PDF)')),
            ],
          ),
        ],
      ),
      floatingActionButton: trips == null
          ? FloatingActionButton.extended(
              heroTag: 'add-freelance',
              onPressed: () => openFreelanceForm(context, null),
              icon: const Icon(Icons.add),
              label: const Text('استلام مبلغ'),
            )
          : null,
      body: ListView(
        padding: const EdgeInsets.only(bottom: 120),
        children: [
          if (trips != null) _TripsCard(trips: trips),
          if (weekly.isNotEmpty)
            Card(
              margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              color: theme.colorScheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            owed >= 0 ? 'مستحق ${forName(weekly)} الآن' : 'لك عند $weekly الآن',
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: 4),
                          AmountText(
                            owed.abs(),
                            style: theme.textTheme.headlineSmall?.copyWith(color: owed < 0 ? incomeColor : null),
                          ),
                          if (arrears != 0 && thisWeek != 0) ...[
                            const SizedBox(height: 4),
                            _small(context, 'هذا الأسبوع', thisWeek),
                            _small(context, 'متأخرات قبله', arrears),
                          ] else if (arrears != 0)
                            Text('كلها متأخرات من أسابيع سابقة', style: theme.textTheme.bodySmall)
                          else
                            Text(
                              owed >= 0 ? 'من هذا الأسبوع' : 'يُخصم مما تحتفظ به له في المرات القادمة',
                              style: theme.textTheme.bodySmall,
                            ),
                        ],
                      ),
                    ),
                    Column(
                      children: [
                        FilledButton(
                          onPressed: weeks.any((w) => w.left > 0) ? () => _pay(context, weeks) : null,
                          child: const Text('سداد'),
                        ),
                        if (s.freelanceDebt() case final d?)
                          TextButton(
                            onPressed: () =>
                                Navigator.of(context)
                                    .push(MaterialPageRoute(builder: (_) => DebtDetailScreen(debtId: d.id))),
                            child: const Text('السجل'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: tr('الأسبوع السابق'),
                icon: const Icon(Icons.chevron_right),
                onPressed: () => setState(() => _week = _week.subtract(const Duration(days: 7))),
              ),
              Flexible(
                child: Column(
                  children: [
                    Text(weekLabel(_week), style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
                    if (_week == current)
                      Text(
                        'الأسبوع الحالي',
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: tr('الأسبوع التالي'),
                icon: const Icon(Icons.chevron_left),
                onPressed: _week.isBefore(current)
                    ? () => setState(() => _week = _week.add(const Duration(days: 7)))
                    : null,
              ),
            ],
          ),
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  // What came in and the shares are in the trips' report; here only the account.
                  if (trips == null) ...[
                    _line('المستلم هذا الأسبوع', sum((r) => r.total), bold: true),
                    _line('حصتي', sum((r) => r.mine), indent: true),
                    _line('حصة ${weekly.isEmpty ? 'الجهة الأولى' : weekly}', sum((r) => r.firstPart), indent: true),
                    if (sum((r) => r.secondPart) != 0)
                      _line('حصة الجهة الثانية', sum((r) => r.secondPart), indent: true),
                  ],
                  if (s.freelanceHeldOutsideRecords(_week) case final extra when extra > 0 && weekly.isNotEmpty)
                    _line('حصة $weekly من دخل سُجّل من شاشة العملية', extra),
                  if (trips != null && weekly.isNotEmpty)
                    _WeekAccountView(
                      account: account!,
                      weekly: weekly,
                      before: before,
                      text: weekTamam(
                        trips.weekTrips(_week),
                        before,
                        // Receipts typed by hand count like the trips (as in each trip's message);
                        // what was paid for this week came off at its time, like an expense.
                        costs: weekCosts + account.paid - s.manualWeeklyBefore(_week, DateTime(9999)),
                      ),
                    )
                  else if (shown != null && weekly.isNotEmpty) ...[
                    const Divider(height: 24),
                    Text('الحساب مع $weekly', style: theme.textTheme.titleSmall),
                    const SizedBox(height: 4),
                    // Money he received himself: he keeps his share and owes me the rest of it.
                    if (heldMine != 0) _line('حصته من المبالغ التي استلمتُها', heldMine),
                    if (owedByHim != 0) _line('حقي من المبالغ التي استلمها هو (يُخصم)', owedByHim),
                    if (heldMine != 0 && owedByHim != 0)
                      _line(shown.due >= 0 ? 'صافي حقه هذا الأسبوع' : 'صافي حقي عنده', shown.due.abs()),
                    if (weekCosts != 0) _line('منصرفات أخرى له', weekCosts),
                    _line('سددتُ له', shown.covered - shown.coveredByCost),
                    _line(shown.left >= 0 ? 'المتبقي له' : 'زيادة لي عنده', shown.left.abs(), bold: true),
                  ],
                ],
              ),
            ),
          ),
          if (clients.any((c) => c.client.isNotEmpty))
            Card(
              margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: ExpansionTile(
                shape: const Border(),
                leading: const Icon(Icons.groups_outlined),
                title: Text('العملاء هذا الأسبوع (${clients.where((c) => c.client.isNotEmpty).length})'),
                children: [
                  for (final c in clients)
                    ListTile(
                      dense: true,
                      title: Text(c.client.isEmpty ? 'بدون عميل' : c.client),
                      subtitle: Text('${c.count} استلام · حصتي ${formatMoney(c.mine)}'),
                      trailing: AmountText(c.total),
                    ),
                  ListTile(
                    dense: true,
                    title: const Text('كل الفترات'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ClientsScreen())),
                  ),
                ],
              ),
            ),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: EmptyHint(
                icon: Icons.laptop,
                text: 'لا يوجد استلام في هذا الأسبوع.\nسجّل ما وصلك ووزّعه بينك وبين الجهات.',
                action: trips == null ? 'استلام مبلغ' : null,
                onAction: trips == null ? () => openFreelanceForm(context, null) : null,
              ),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text('سجل الأسبوع', style: theme.textTheme.titleSmall),
            ),
            for (final (_, w) in items) w,
          ],
        ],
      ),
    );
  }

  /// A receipt recorded by hand (not from a trip): tap to change it.
  Widget _receiptTile(BuildContext context, AppState s, FreelanceReceipt r) => ListTile(
    leading: const Icon(Icons.call_received),
    title: Row(
      children: [
        Expanded(child: Text('استلام · ${formatShortDate(r.date)}')),
        AmountText(r.total),
      ],
    ),
    subtitle: Text(
      [
        'حصتي ${formatMoney(r.mine)}',
        if (r.receivedByFirst) 'استلمه ${s.debt(r.firstDebtId)?.person ?? 'الجهة الأولى'}',
        if (r.firstPart > 0) '${s.debt(r.first!.debtId)?.person ?? 'الأولى'} ${formatMoney(r.firstPart)}',
        if (r.secondPart > 0)
          '${r.secondName.isEmpty ? 'الثانية' : r.secondName} ${formatMoney(r.secondPart)}'
              ' من ${s.account(r.secondAccountId)?.name ?? ''}',
        if (r.note.isNotEmpty) r.note,
      ].join(' · '),
    ),
    onTap: () => openFreelanceForm(context, r),
  );

  /// A payment to the weekly party: delete it (it goes back to what is owed).
  /// One payment: copy its message, count it for another week, or delete it.
  Future<void> _paymentSheet(BuildContext context, Txn p) async {
    final s = context.read<AppState>();
    MishwarStore? trips;
    try {
      trips = context.read<MishwarStore>();
    } on ProviderNotFoundException {
      trips = null;
    }
    final arrears = Freelance.isArrearsPayment(p);
    final week = Freelance.paymentWeek(p);
    final thisWeek = freelanceWeekOf(freelanceWorkDay(s.costTime(p)));
    final other = week == thisWeek ? thisWeek.subtract(const Duration(days: 7)) : thisWeek;
    final text = arrears ? '' : freelancePayMessage(s, trips, p);
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (b) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Text(arrears ? 'سداد متأخرات' : 'سداد أسبوع ${weekLabel(week)}', style: Theme.of(b).textTheme.titleMedium),
              Text('${formatMoney(p.amount)} · ${s.account(p.accountId)?.name ?? ''} · ${formatShortDate(p.date)}'),
              if (!arrears) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(b).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SelectableText(text, style: Theme.of(b).textTheme.bodyLarge),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => Navigator.pop(b, 'copy'),
                  icon: const Icon(Icons.copy, size: 18),
                  label: const Text('نسخ الرسالة'),
                ),
                OutlinedButton.icon(
                  onPressed: () => Navigator.pop(b, 'move'),
                  icon: const Icon(Icons.swap_horiz, size: 18),
                  label: Text(
                    other.isBefore(week) ? 'احسبه على الأسبوع الماضي (${weekLabel(other)})' : 'احسبه على هذا الأسبوع',
                  ),
                ),
              ],
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: Theme.of(b).colorScheme.error),
                onPressed: () => Navigator.pop(b, 'delete'),
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('حذف'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!context.mounted || choice == null) return;
    switch (choice) {
      case 'copy':
        await Clipboard.setData(ClipboardData(text: text));
        showMessage('نُسخت الرسالة');
      case 'move':
        if (!await mayTouch(context, p) || !context.mounted) return;
        await s.movePaymentToWeek(p, other);
        showMessage('صار السداد على أسبوع ${weekLabel(other)}');
      case 'delete':
        if (!await mayTouch(context, p) || !context.mounted) return;
        if (await confirm(
          context,
          'حذف هذا السداد؟',
          '${formatMoney(p.amount)} بتاريخ ${formatShortDate(p.date)}: يُحذف ويرجع المبلغ إلى المستحق وإلى رصيد الحساب.',
          yes: 'حذف',
          danger: true,
        )) {
          await s.deleteTxn(p.id);
          showMessage('حُذف السداد');
        }
    }
  }

  Widget _small(BuildContext context, String label, int v) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text('$label: ', style: Theme.of(context).textTheme.bodySmall),
      AmountText(v.abs(), style: Theme.of(context).textTheme.bodySmall),
      if (v < 0) Text(' (لك)', style: Theme.of(context).textTheme.bodySmall),
    ],
  );

  /// A PDF of what was held for and paid to the first party in a period.
  Future<void> _statement(BuildContext context) async {
    final s = context.read<AppState>();
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: now,
      initialDateRange: DateTimeRange(start: now.subtract(const Duration(days: 6)), end: now),
      helpText: 'فترة الكشف',
      saveText: 'إنشاء',
    );
    if (range == null) return;
    try {
      await Exporter(s).shareFreelanceStatement(range.start, range.end);
    } catch (e, st) {
      logError('statement', e, st);
      showMessage('تعذّر إنشاء الكشف: $e');
    }
  }

  Widget _line(String label, int v, {TxnKind? kind, bool bold = false, bool indent = false, int? count}) => Padding(
    padding: EdgeInsetsDirectional.only(top: 2, bottom: 2, start: indent ? 16 : 0),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: bold ? const TextStyle(fontWeight: FontWeight.bold) : null),
        ),
        count != null ? Text('$count', style: const TextStyle(fontWeight: FontWeight.w600)) : AmountText(v, kind: kind),
      ],
    ),
  );

  /// Pays the weekly party: the latest week (chosen by default), the weeks
  /// before it, or an amount that goes to the latest week first.
  Future<void> _pay(BuildContext context, List<FreelanceWeek> weeks) async {
    final s = context.read<AppState>();
    final open = weeks.where((w) => w.left > 0).toList();
    final latest = open.last;
    final arrears = open.where((w) => w.start.isBefore(latest.start)).fold(0, (a, w) => a + w.left);
    final amount = TextEditingController();
    var choice = 'week';
    String? account;
    String? error;
    final debtId = s.freelanceWeeklyDebt?.id;
    var fee = debtId != null && s.feeByDefault(debtId);
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text('سداد ${s.freelanceWeekly}'),
          content: SingleChildScrollView(
            child: RadioGroup<String>(
              groupValue: choice,
              onChanged: (v) => set(() {
                choice = v ?? 'week';
                error = null;
              }),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RadioListTile<String>(
                    contentPadding: EdgeInsets.zero,
                    value: 'week',
                    title: Text('أسبوع ${weekLabel(latest.start)}'),
                    subtitle: Text(formatMoney(latest.left)),
                  ),
                  if (arrears > 0)
                    RadioListTile<String>(
                      contentPadding: EdgeInsets.zero,
                      value: 'arrears',
                      title: Text('المتأخرات قبله (${open.length - 1} ${open.length - 1 == 1 ? 'أسبوع' : 'أسابيع'})'),
                      subtitle: Text(formatMoney(arrears)),
                    ),
                  RadioListTile<String>(
                    contentPadding: EdgeInsets.zero,
                    value: 'amount',
                    title: const Text('مبلغ آخر'),
                    subtitle: const Text('يُخصم من آخر أسبوع أولاً ثم ما قبله'),
                  ),
                  if (choice == 'amount')
                    TextField(
                      controller: amount,
                      autofocus: true,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'المبلغ', suffixText: 'ر.س'),
                      onChanged: (_) => set(() {}),
                    ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: account,
                    decoration: const InputDecoration(labelText: 'من حساب'),
                    items: [for (final a in s.activeAccounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
                    onChanged: (v) => set(() => account = v),
                  ),
                  if (s.sendFeeFor(account, 1) != null) ...[
                    const SizedBox(height: 8),
                    FeeChip(
                      fee: s.sendFeeFor(account, switch (choice) {
                        'arrears' => arrears,
                        'amount' => parseMoney(amount.text) ?? 0,
                        _ => latest.left,
                      }),
                      selected: fee,
                      onChanged: (v) => set(() => fee = v),
                    ),
                  ],
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(error!, style: TextStyle(color: Theme.of(d).colorScheme.error)),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                if (choice == 'amount' && parseMoney(amount.text) == null) {
                  return set(() => error = 'اكتب مبلغاً صحيحاً');
                }
                if (account == null) return set(() => error = 'اختر الحساب');
                Navigator.pop(d, true);
              },
              child: const Text('سداد'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final now = freelanceWorkDay(DateTime.now());
    final withFee = fee && s.sendFeeFor(account, 1) != null;
    final String? id;
    switch (choice) {
      case 'arrears':
        id = await s.payFreelanceWeek(arrears, account!, now, arrearsBefore: latest.start, fee: withFee);
      case 'amount':
        id = await s.payFreelanceWeek(parseMoney(amount.text)!, account!, now, week: latest.start, fee: withFee);
      default:
        id = await s.payFreelanceWeek(latest.left, account!, now, week: latest.start, fee: withFee);
    }
    // Like an expense: its message is copied (the week's total less the payment).
    final paid = id == null ? null : s.txns.where((t) => t.id == id).firstOrNull;
    if (paid != null && choice != 'arrears' && context.mounted) {
      MishwarStore? trips;
      try {
        trips = context.read<MishwarStore>();
      } on ProviderNotFoundException {
        trips = null;
      }
      await Clipboard.setData(ClipboardData(text: freelancePayMessage(s, trips, paid)));
      showMessage('سُجّل السداد ونُسخت رسالته');
    }
    hapticOk();
  }
}

/// «السبت 14 – الجمعة 20 نوفمبر».
String weekLabel(DateTime start) {
  final end = DateTime(start.year, start.month, start.day + 6);
  final sameMonth = start.month == end.month;
  return 'السبت ${start.day}${sameMonth ? '' : ' ${DateFormat('MMMM', uiLocale).format(start)}'}'
      ' – الجمعة ${end.day} ${DateFormat('MMMM', uiLocale).format(end)}';
}

Future<void> openFreelanceForm(BuildContext context, FreelanceReceipt? r) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => FreelanceForm(existing: r)));

class FreelanceForm extends StatefulWidget {
  final FreelanceReceipt? existing;

  /// Filled in from the add screen when the freelance category is picked there.
  final int? amount;
  final String? accountId;
  final DateTime? date;
  final String? note;

  /// The bank message this receipt comes from (removed from the inbox once saved).
  final String? bankMessageId;
  const FreelanceForm({
    super.key,
    this.existing,
    this.amount,
    this.accountId,
    this.date,
    this.note,
    this.bankMessageId,
  });

  @override
  State<FreelanceForm> createState() => _FreelanceFormState();
}

class _FreelanceFormState extends State<FreelanceForm> {
  final _total = TextEditingController();
  final _first = TextEditingController();
  final _firstName = TextEditingController();
  final _second = TextEditingController();
  final _secondName = TextEditingController();
  final _note = TextEditingController();
  String? _account, _secondAccount, _incomeCat;
  bool _withFirst = false; // the first party received the money, not me
  late DateTime _date;
  String? _error;

  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>();
    final r = widget.existing;
    _date = r?.when ?? freelanceWorkDay(DateTime.now());
    _incomeCat = r?.income?.categoryId ?? s.freelanceIncomeCategory;
    _firstName.text = s.debt(r?.firstDebtId)?.person ?? s.freelanceWeekly;
    _withFirst = r?.receivedByFirst ?? false;
    if (r == null) {
      if (widget.amount != null) _total.text = formatMoney(widget.amount!, withCurrency: false);
      _account = widget.accountId;
      if (widget.date != null) _date = widget.date!;
      _note.text = widget.note ?? '';
    }
    if (r != null) {
      _total.text = formatMoney(r.total, withCurrency: false);
      _account = r.accountId;
      _note.text = r.note;
      if (r.firstPart > 0) _first.text = formatMoney(r.firstPart, withCurrency: false);
      if (r.secondPart > 0) {
        _second.text = formatMoney(r.secondPart, withCurrency: false);
        _secondName.text = r.secondName;
        _secondAccount = r.secondAccountId;
      }
    }
    _initial; // the form as it opened
  }

  String get _snapshot => [
    _total.text,
    _first.text,
    _firstName.text,
    _second.text,
    _secondName.text,
    _note.text,
    _account,
    _secondAccount,
    _incomeCat,
    _withFirst,
    _date.toIso8601String(),
  ].join('|');
  late final String _initial = _snapshot;

  /// Something typed or changed; a receipt brought from the add screen counts as typed.
  bool get _dirty => _snapshot != _initial || (widget.existing == null && widget.amount != null);

  @override
  void dispose() {
    for (final c in [_total, _first, _firstName, _second, _secondName, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  static int? _orZero(TextEditingController c) {
    final t = c.text.trim();
    if (t.isEmpty || RegExp(r'^[0٠.,٫]+$').hasMatch(t)) return 0;
    return parseMoney(t);
  }

  Future<void> _save() async {
    final s = context.read<AppState>();
    final total = parseMoney(_total.text);
    final first = _orZero(_first), second = _orZero(_second);
    String? error;
    if (total == null) {
      error = 'اكتب المبلغ المستلم';
    } else if (!_withFirst && _account == null) {
      error = 'اختر الحساب الذي وصل إليه المبلغ';
    } else if (_withFirst && _firstName.text.trim().isEmpty) {
      error = 'اكتب اسم الجهة الأولى';
    } else if (_withFirst && (first ?? 0) == 0 && s.personDebt(_firstName.text.trim()) == null) {
      error = 'لا يوجد حساب سابق مع «${_firstName.text.trim()}». اكتب مبلغها أولاً.';
    } else if (_incomeCat == null) {
      error = 'اختر تصنيف الدخل';
    } else if (first == null || second == null) {
      error = 'اكتب مبالغ صحيحة للجهتين';
    } else if (first + second > total) {
      error = 'مجموع الجهتين أكبر من المبلغ المستلم';
    } else if (first > 0 && _firstName.text.trim().isEmpty) {
      error = 'اكتب اسم الجهة الأولى';
    } else if (second > 0 && _secondAccount == null) {
      error = 'اختر الحساب الذي صُرف منه للجهة الثانية';
    } else if (second > 0 && _secondName.text.trim().isEmpty) {
      error = 'اكتب اسم الجهة الثانية';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    // Nothing reaches my accounts when the first party has the money: the
    // records settle against their debt in one account and net to zero.
    final through = _withFirst
        ? (_secondAccount ??
              s.activeAccounts.where((a) => a.type == AccountType.cash).firstOrNull?.id ??
              s.activeAccounts.first.id)
        : _account!;
    final key = await s.saveFreelance(
      id: widget.existing?.id,
      total: total!,
      accountId: through,
      receivedByFirst: _withFirst,
      incomeCategoryId: _incomeCat!,
      date: _date,
      note: _note.text.trim(),
      first: first!,
      firstName: _firstName.text,
      second: second!,
      secondName: _secondName.text,
      secondAccountId: _secondAccount,
    );
    if (widget.bankMessageId != null) await BankInbox.remove(widget.bankMessageId!);
    // The weekly party's running total with this amount, to copy to the group.
    MishwarStore? trips;
    try {
      trips = mounted ? context.read<MishwarStore>() : null;
    } on ProviderNotFoundException {
      trips = null;
    }
    final saved = s.freelanceReceipts.where((r) => r.id == key).firstOrNull;
    final part = saved == null ? 0 : s.weeklyPartOf(saved);
    if (trips != null && part != 0 && mounted) {
      final text = weekAddMessage(s.weekRunningBefore(trips, saved!.when, except: saved.id), part);
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('رسالة المجموع'),
          content: SelectableText(text),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('إغلاق')),
            FilledButton.icon(
              onPressed: () async {
                await copyText(text);
                if (c.mounted) Navigator.pop(c);
              },
              icon: const Icon(Icons.copy),
              label: const Text('انسخ'),
            ),
          ],
        ),
      );
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('حذف هذا الاستلام؟'),
        content: const Text('يُحذف الدخل وما سُجّل للجهتين معه.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await context.read<AppState>().deleteFreelance(widget.existing!.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final accounts = s.accounts.where((a) => !a.archived || a.id == _account || a.id == _secondAccount).toList();
    final total = parseMoney(_total.text);
    final first = _orZero(_first), second = _orZero(_second);
    final mine = total == null || first == null || second == null ? null : total - first - second;
    final names = s.freelanceSecondNames.take(8).toList();
    Widget money(TextEditingController c, String label, {String? helper}) => TextField(
      controller: c,
      onTap: () => cursorToEnd(c),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: label, helperText: helper, suffixText: 'ر.س'),
      onChanged: (_) => setState(() {}),
    );

    return PopScope(
      // Asks before leaving with something typed (decided when leaving, so every edit counts).
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (!_dirty) {
          Navigator.of(context).pop();
          return;
        }
        final choice = await askUnsaved(context);
        if (!context.mounted) return;
        if (choice == UnsavedChoice.save) await _save();
        if (choice == UnsavedChoice.discard && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.existing == null ? 'استلام مبلغ' : 'تعديل الاستلام'),
          actions: [
            if (widget.existing != null) IconButton(onPressed: _delete, icon: const Icon(Icons.delete_outline)),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            TextField(
              controller: _total,
              onTap: () => cursorToEnd(_total),
              autofocus: widget.existing == null,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: theme.textTheme.headlineMedium,
              decoration: const InputDecoration(labelText: 'المبلغ المستلم', suffixText: 'ر.س'),
              onChanged: (_) => setState(() {}),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('استلمه الجهة الأولى (لم يصلني شيء)'),
              subtitle: Text(
                _withFirst
                    ? 'حصتك وما تدفعه للجهة الثانية يُخصمان مما عليك لـ«${_firstName.text.trim()}»، وقد يصبح لك عندها'
                    : 'وصل المبلغ إلى حسابك',
              ),
              value: _withFirst,
              onChanged: (v) => setState(() => _withFirst = v),
            ),
            if (!_withFirst)
              DropdownButtonFormField<String>(
                initialValue: _account,
                decoration: const InputDecoration(labelText: 'وصل إلى حساب'),
                items: [for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
                onChanged: (v) => setState(() => _account = v),
              ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _incomeCat,
              decoration: const InputDecoration(labelText: 'تصنيف الدخل'),
              items: [
                for (final c in s.categoriesOf(TxnKind.income)) DropdownMenuItem(value: c.id, child: Text(c.name)),
              ],
              onChanged: (v) => setState(() => _incomeCat = v),
            ),
            const SizedBox(height: 20),
            Text('الجهة الأولى (تُسدَّد أسبوعياً)', style: theme.textTheme.titleSmall),
            TextField(
              controller: _firstName,
              decoration: const InputDecoration(labelText: 'الاسم'),
            ),
            money(
              _first,
              'مبلغها',
              helper: _withFirst ? 'أخذته من المبلغ مباشرة' : 'يبقى معك ويُضاف لما هو مستحق لها حتى السداد',
            ),
            const SizedBox(height: 20),
            Text('الجهة الثانية (تأخذ مباشرة)', style: theme.textTheme.titleSmall),
            TextField(
              controller: _secondName,
              decoration: const InputDecoration(labelText: 'الاسم'),
              onChanged: (_) => setState(() {}),
            ),
            if (names.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final n in names)
                      ChoiceChip(
                        label: Text(n),
                        selected: _secondName.text.trim() == n,
                        onSelected: (_) => setState(() => _secondName.text = n),
                      ),
                  ],
                ),
              ),
            money(_second, 'مبلغها'),
            if ((second ?? 0) > 0) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _secondAccount,
                decoration: const InputDecoration(labelText: 'صُرف لها من حساب'),
                items: [for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
                onChanged: (v) => setState(() => _secondAccount = v),
              ),
            ],
            if (mine != null) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(child: Text('حصتي', style: theme.textTheme.titleMedium)),
                  AmountText(
                    mine,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: mine < 0 ? theme.colorScheme.error : incomeColor,
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event),
              title: Text(formatShortDate(_date)),
              subtitle: const Text('التاريخ'),
              onTap: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: _date,
                  firstDate: DateTime(2000),
                  lastDate: DateTime.now().add(const Duration(days: 365)),
                );
                if (d != null) setState(() => _date = withTimeOf(d, _date));
              },
            ),
            TimeTile(value: _date, onChanged: (v) => setState(() => _date = v)),
            TextField(
              controller: _note,
              decoration: const InputDecoration(
                labelText: 'العميل أو ملاحظة (اختياري)',
                helperText: 'اكتب اسم العميل ليُجمع ما استلمته منه في «العملاء»',
              ),
            ),
            if (context.read<AppState>().freelanceClients.isNotEmpty)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    for (final c in context.read<AppState>().freelanceClients.take(8))
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: ActionChip(label: Text(c), onPressed: () => setState(() => _note.text = c)),
                      ),
                  ],
                ),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              ),
            const SizedBox(height: 20),
            FilledButton(onPressed: _save, child: const Text('حفظ')),
          ],
        ),
      ),
    );
  }
}

/// What each client brought in, over all time or one year.
class ClientsScreen extends StatelessWidget {
  const ClientsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final all = s.freelanceReceipts;
    final year = DateTime.now().year;
    final totals = s.clientTotals(all);
    final thisYear = {for (final c in s.clientTotals(all.where((r) => r.date.year == year))) foldAr(c.client): c};
    return Scaffold(
      appBar: AppBar(title: const Text('عملاء العمل الحر')),
      body: totals.isEmpty
          ? const Center(
              child: EmptyHint(icon: Icons.groups_outlined, text: 'اكتب اسم العميل عند تسجيل الاستلام ليظهر هنا.'),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                for (final c in totals)
                  ListTile(
                    leading: CircleAvatar(child: Text(c.client.isEmpty ? '؟' : c.client.characters.first)),
                    title: Text(c.client.isEmpty ? 'بدون عميل' : c.client),
                    subtitle: Text(
                      [
                        '${c.count} استلام',
                        'حصتي ${formatMoney(c.mine)}',
                        if (thisYear[foldAr(c.client)] case final y?) 'في $year: ${formatMoney(y.total)}',
                      ].join(' · '),
                    ),
                    trailing: AmountText(c.total),
                  ),
              ],
            ),
    );
  }
}

/// Two lines: the week's total after expenses, less the fixed extras,
/// then the amount including the outstanding balance from before this week.
/// [costs] holds the expenses and what was paid for the week (each came off at its time).
String weekTamam(({int sessions, int total, int bonus, int withBonus}) w, int before, {int costs = 0}) {
  String n(int h) => (h / 100).toStringAsFixed(h % 100 == 0 ? 0 : 2);
  final total = w.total - costs;
  final afterBonus = total - w.bonus * w.withBonus;
  return [
    'تمام الاسبوع: ${n(total)}-(${n(w.bonus)}×${w.withBonus})= ${n(afterBonus)}',
    '${n(afterBonus)}+${n(before)}=${n(afterBonus + before)}',
  ].join('\n');
}

/// «لـسعد» but «للمكتب».
String forName(String n) => n.startsWith('ال') ? 'لل${n.substring(2)}' : 'لـ$n';

/// The trips: «إضافة مشوار» for one new trip (or a draft), «المشاوير المفتوحة»,
/// and the sessions still going.
class _TripsCard extends StatelessWidget {
  final MishwarStore trips;
  const _TripsCard({required this.trips});

  @override
  Widget build(BuildContext context) {
    void go(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    final open = trips.openTrips.length + trips.finished.where((x) => x.inSession).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
            onPressed: () {
              trips.startNewTrip();
              go(const TripScreen(add: true));
            },
            icon: const Icon(Icons.add_road),
            label: Text(
              trips.drafts.isEmpty ? 'إضافة مشوار' : 'إضافة مشوار (${trips.drafts.length} مسودة)',
              style: const TextStyle(fontSize: 17),
            ),
          ),
          if (open > 0)
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              onPressed: () => go(const TripScreen()),
              icon: const Icon(Icons.directions_car_outlined),
              label: Text('المشاوير المفتوحة ($open)', style: const TextStyle(fontSize: 16)),
            ),
          for (final x in trips.finished.where((x) => x.inSession)) SessionCard(trip: x),
        ],
      ),
    );
  }
}

/// «منصرف للعمل الحر»: an expense of the week not tied to a session (its name,
/// amount and account). It comes off the week's total, and the message to
/// copy says so in numbers: «name 50 / 900 / -50 / = 850».
/// The message of a freelance expense: the item and amount, the week's total
/// before it (the sessions of the trips before [at] less the expenses before it), and after it.
String freelanceCostMessage(AppState s, MishwarStore? trips, String name, int v, DateTime week, DateTime at) {
  final sessions = trips == null
      ? 0
      : trips.trips
            .where(
              (t) =>
                  t.done &&
                  TripMoney.weekOfMoment(t.doneAt ?? t.createdAt) == week &&
                  (t.doneAt ?? t.createdAt).isBefore(at),
            )
            .fold(0, (a, t) => a + t.remaining);
  final before = trips == null
      ? sessions - s.freelanceWeekCosts(week, before: at)
      : s.weekRunningBefore(trips, at);
  String n(int h) => (h / 100).toStringAsFixed(h % 100 == 0 ? 0 : 2);
  return '$name ${n(v)}\n${n(before)}\n-${n(v)}\n= ${n(before - v)}';
}

/// The message of a payment to the weekly party: the week's total before it,
/// less the payment (like an expense's).
/// A payment made after its week ended counts at that week's end.
String freelancePayMessage(AppState s, MishwarStore? trips, Txn p) {
  final week = Freelance.paymentWeek(p);
  final at = s.costTime(p);
  final weekEnd = week.add(const Duration(days: 7, hours: 4)).subtract(const Duration(seconds: 1));
  final end = at.isAfter(weekEnd) ? weekEnd : at;
  final earlierPaid = s
      .freelanceWeekPaidList(week)
      .where((x) => x.id != p.id && s.costTime(x).isBefore(at))
      .fold(0, (a, x) => a + x.amount);
  final before = trips == null
      ? 0
      : trips.weekTotalBefore(end, TripMoney.weekOfMoment) -
            s.freelanceWeekCosts(week, before: end) -
            earlierPaid +
            s.manualWeeklyBefore(week, end);
  String n(int h) => (h / 100).toStringAsFixed(h % 100 == 0 ? 0 : 2);
  return 'سداد ${s.freelanceWeekly} ${n(p.amount)}\n${n(before)}\n-${n(p.amount)}\n= ${n(before - p.amount)}';
}

/// One expense of the week: copy its message, edit it, or delete it.
Future<void> freelanceCostSheet(BuildContext context, MishwarStore? trips, Txn c) async {
  final s = context.read<AppState>();
  final name = Freelance.costName(c);
  final text = freelanceCostMessage(s, trips, name, c.amount, Freelance.costWeek(c), s.costTime(c));
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (b) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Text('منصرف: $name', style: Theme.of(b).textTheme.titleMedium),
            Text('${formatMoney(c.amount)} · ${s.account(c.accountId)?.name ?? ''} · ${formatShortDate(c.date)}'),
            // The message as it will be copied, to look at first.
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(b).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SelectableText(text, style: Theme.of(b).textTheme.bodyLarge),
            ),
            FilledButton.tonalIcon(
              onPressed: () => Navigator.pop(b, 'copy'),
              icon: const Icon(Icons.copy, size: 18),
              label: const Text('نسخ الرسالة'),
            ),
            OutlinedButton.icon(
              onPressed: () => Navigator.pop(b, 'edit'),
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('تعديل'),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: Theme.of(b).colorScheme.error),
              onPressed: () => Navigator.pop(b, 'delete'),
              icon: const Icon(Icons.delete_outline, size: 18),
              label: const Text('حذف'),
            ),
          ],
        ),
      ),
    ),
  );
  if (!context.mounted) return;
  switch (choice) {
    case 'copy':
      await Clipboard.setData(ClipboardData(text: text));
      showMessage('نُسخت الرسالة');
    case 'edit':
      await addFreelanceCostSheet(context, trips, existing: c);
    case 'delete':
      if (!await mayTouch(context, c) || !context.mounted) return;
      if (await confirm(
        context,
        'حذف المنصرف؟',
        '«$name» ${formatMoney(c.amount)} يُحذف ويرجع المبلغ إلى مستحق الأسبوع وإلى رصيد الحساب.',
        yes: 'حذف',
        danger: true,
      )) {
        await s.deleteTxn(c.id);
        showMessage('حُذف المنصرف');
      }
  }
}

Future<void> addFreelanceCostSheet(BuildContext context, MishwarStore? trips, {Txn? existing}) async {
  final s = context.read<AppState>();
  final name = TextEditingController(text: existing == null ? '' : Freelance.costName(existing));
  final amount = TextEditingController(
    text: existing == null ? '' : formatMoney(existing.amount, withCurrency: false, mask: false),
  );
  String? account = existing?.accountId;
  String? error;
  // When it was: it places it among the week's trips (and so its message).
  var at = existing == null ? DateTime.now() : s.costTime(existing);
  // A new one goes to the week of the time picked (an earlier week too); an
  // edited one stays in its week.
  var week = existing == null ? TripMoney.weekOfMoment(at) : Freelance.costWeek(existing);
  final ok = await showFormSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(c).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Text(
              existing == null ? 'منصرف للعمل الحر' : 'تعديل المنصرف',
              style: Theme.of(c).textTheme.titleMedium,
            ),
            TextField(
              controller: name,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'البند'),
            ),
            TextField(
              controller: amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'المبلغ'),
            ),
            DropdownButtonFormField<String>(
              initialValue: account,
              decoration: const InputDecoration(labelText: 'من حساب'),
              items: [for (final a in s.activeAccounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
              onChanged: (v) => set(() => account = v),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule),
              title: const Text('الوقت'),
              subtitle: Text(
                existing == null
                    ? 'يُحسب في أسبوع ${weekLabel(week)}، ومكانه بين مشاويره في الرسالة'
                    : 'يحدد مكانه بين المشاوير في رسالته',
              ),
              trailing: Text(
                '${formatShortDate(at)} ${TimeOfDay.fromDateTime(at).format(c)}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              onTap: () async {
                final today = DateTime.now();
                final last = week.add(const Duration(days: 7));
                final day = await showDatePicker(
                  context: c,
                  initialDate: at,
                  firstDate: existing == null ? DateTime(today.year, today.month - 3, today.day) : week,
                  lastDate: existing == null || last.isAfter(today) ? today : last,
                );
                if (day == null || !c.mounted) return;
                final hm = await showTimePicker(context: c, initialTime: TimeOfDay.fromDateTime(at));
                if (hm == null) return;
                final v = DateTime(day.year, day.month, day.day, hm.hour, hm.minute);
                set(() {
                  if (existing == null) {
                    at = v;
                    week = TripMoney.weekOfMoment(v);
                    error = null;
                  } else if (TripMoney.weekOfMoment(v) != week) {
                    error = 'الوقت خارج أسبوع المنصرف (السبت 4 فجراً إلى السبت التالي 4 فجراً)';
                  } else {
                    at = v;
                    error = null;
                  }
                });
              },
            ),
            if (error != null) Text(error!, style: TextStyle(color: Theme.of(c).colorScheme.error)),
            FilledButton(
              onPressed: () {
                final v = parseMoney(amount.text);
                if (name.text.trim().isEmpty || v == null || v <= 0 || account == null) {
                  set(() => error = 'اكتب البند والمبلغ واختر الحساب');
                  return;
                }
                Navigator.pop(c, true);
              },
              child: Text(existing == null ? 'حفظ ونسخ الرسالة' : 'حفظ'),
            ),
          ],
        ),
      ),
    ),
  );
  if (ok != true) return;
  final v = parseMoney(amount.text)!;
  if (existing != null) {
    await s.editFreelanceCost(existing, name.text.trim(), v, account!, at: at);
    showMessage('عُدّل المنصرف');
    return;
  }
  final text = freelanceCostMessage(s, trips, name.text.trim(), v, week, at);
  await s.addFreelanceCost(name.text.trim(), v, account!, at);
  await Clipboard.setData(ClipboardData(text: text));
  showMessage('سُجّل ونُسخت الرسالة');
}

/// The week's account with the weekly party in the order he reads it, from
/// the same numbers as «تمام الأسبوع», with that text under a fold.
class _WeekAccountView extends StatelessWidget {
  final WeekAccount account;
  final String weekly;
  final String text;
  final int before;
  const _WeekAccountView({required this.account, required this.weekly, required this.text, required this.before});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final a = account;
    Widget line(String label, int v, {bool bold = false, bool count = false, Color? color}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontWeight: bold ? FontWeight.bold : null, color: color),
            ),
          ),
          Text(
            count ? '$v' : formatMoney(v),
            style: TextStyle(fontWeight: bold ? FontWeight.bold : FontWeight.w600, color: color),
          ),
        ],
      ),
    );
    Widget head(String t) => Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 2),
      child: Text(t, style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 24),
        Row(
          children: [
            Expanded(child: Text('الحساب مع $weekly', style: theme.textTheme.titleSmall)),
            IconButton(
              tooltip: tr('شارك «تمام الأسبوع» في واتساب'),
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.share, size: 20),
              onPressed: () => openLink(whatsappUrl('', text)),
            ),
            IconButton(
              tooltip: tr('انسخ «تمام الأسبوع»'),
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.copy, size: 20),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: text));
                showMessage('نُسخ «تمام الأسبوع»');
              },
            ),
          ],
        ),
        head('الاستلامات (${formatMoney(a.received)})'),
        line('من المشاوير', a.fromTrips),
        line('من غير المشاوير', a.fromOthers),
        line('استلمتُها أنا', a.byMe),
        line('استلمها $weekly', a.byHim),
        head('توزيعها'),
        line('حقي', a.mine),
        line('حق $weekly', a.his),
        line('حق المختصين (كاش أو بتحويل)', a.specialists),
        line('منصرفات للعمل الحر', a.costs),
        head('الجلسات'),
        line('عدد الجلسات', a.sessions, count: true),
        line('جلسات فيها مبلغ إضافي (${formatMoney(a.bonus)})', a.withBonus, count: true),
        head('الحساب'),
        line('حق $weekly هذا الأسبوع', a.due, bold: true),
        line('سددتُ له هذا الأسبوع', a.paid),
        if (a.paidArrears != 0) line('وسددتُ من متأخرات قبله', a.paidArrears),
        line(
          a.left >= 0 ? 'المتبقي له هذا الأسبوع' : 'زيادة لي عنده هذا الأسبوع',
          a.left.abs(),
          bold: true,
          color: a.left < 0 ? incomeColor : null,
        ),
        if (before != 0) ...[
          line('متأخرات قبله', before),
          line(
            a.left + before >= 0 ? 'الإجمالي المتبقي له' : 'الإجمالي: زيادة لي عنده',
            (a.left + before).abs(),
            bold: true,
          ),
        ],
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          shape: const Border(),
          title: const Text('النص الذي يُنسخ («تمام الأسبوع»)'),
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: SelectableText(text),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: () => openLink(whatsappUrl('', text)),
                  icon: const Icon(Icons.share, size: 18),
                  label: const Text('واتساب'),
                ),
                TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: text));
                    showMessage('نُسخ «تمام الأسبوع»');
                  },
                  icon: const Icon(Icons.copy, size: 18),
                  label: const Text('نسخ'),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
