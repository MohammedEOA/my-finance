import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/purchases.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'purchases_common.dart';
import 'widgets.dart';

const _stateColors = {
  PartState.due: expenseColor,
  PartState.near: Color(0xFFEF6C00),
  PartState.unknown: Color(0xFF9E9E9E),
  PartState.ok: incomeColor,
};

String partStatusText(PartStatus st) {
  switch (st.state) {
    case PartState.unknown:
      return 'لم يُسجّل آخر تغيير. اضغط لتسجيله';
    case PartState.due:
      if (st.kmLeft != null && st.kmLeft! <= 0) return 'متأخر ${formatKm(-st.kmLeft!)}';
      return 'حان موعده${st.nextDate != null ? ' (${formatShortDate(st.nextDate!)})' : ''}';
    case PartState.near:
    case PartState.ok:
      final parts = [
        if (st.kmLeft != null) 'باقي ${formatKm(st.kmLeft!)}',
        if (st.nextDate != null) 'قبل ${formatShortDate(st.nextDate!)}',
        if (st.kmLeft == null && st.nextKm != null) 'عند ${formatKm(st.nextKm!)}',
      ];
      return parts.isEmpty ? 'سليم' : parts.join(' · ');
  }
}

/// Car: odometer, maintenance schedule by kilometres, and the repair log.
class CarTab extends StatelessWidget {
  const CarTab({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final km = s.currentKm;
    final lastReading = s.carLogs.where((l) => l.km != null).firstOrNull;
    final statuses = s.partsByUrgency;
    final history = s.carLogs.where((l) => l.kind != CarLogKind.km).take(30).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
      children: [
        Card(
          child: ListTile(
            leading: const Icon(Icons.speed, size: 36),
            title: Text(km == null ? 'سجّل قراءة العداد' : formatKm(km), style: theme.textTheme.titleLarge),
            subtitle: Text(
              lastReading == null ? 'لحساب موعد كل صيانة' : 'آخر تحديث ${formatShortDate(lastReading.date)}',
            ),
            trailing: FilledButton.tonal(onPressed: () => askKm(context), child: const Text('تحديث')),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          child: Row(
            children: [
              Expanded(child: Text('جدول الصيانة', style: theme.textTheme.titleMedium)),
              TextButton.icon(
                onPressed: () => openCarOrganizer(context),
                icon: const Icon(Icons.swap_vert),
                label: const Text('ترتيب وتعديل'),
              ),
              TextButton.icon(
                onPressed: () => editPart(context, null),
                icon: const Icon(Icons.add),
                label: const Text('قطعة'),
              ),
            ],
          ),
        ),
        if (s.carParts.isEmpty) const Text('أضف القطع التي تُغيَّر دورياً (زيت، فلاتر...) ومسافة تغييرها.'),
        if (statuses.isNotEmpty)
          Card(
            child: Column(
              children: [
                for (final st in statuses)
                  ListTile(
                    leading: CircleAvatar(radius: 8, backgroundColor: _stateColors[st.state]),
                    title: Text(st.part.name),
                    subtitle: Text(
                      partStatusText(st),
                      style: TextStyle(color: st.state == PartState.ok ? null : _stateColors[st.state]),
                    ),
                    trailing: Text(
                      [
                        if (st.part.intervalKm != null) 'كل ${formatKm(st.part.intervalKm!)}',
                        if (st.part.intervalMonths != null) 'كل ${st.part.intervalMonths} شهر',
                      ].join('\n'),
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodySmall,
                    ),
                    onTap: () => openPart(context, st.part),
                  ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 4),
          child: Text('السجل', style: theme.textTheme.titleMedium),
        ),
        if (history.isEmpty) const Text('لا يوجد سجل بعد. استخدم زر + لتسجيل صيانة أو إصلاح.'),
        if (history.isNotEmpty) Card(child: Column(children: [for (final l in history) CarLogTile(l)])),
      ],
    );
  }
}

class CarLogTile extends StatelessWidget {
  final CarLog l;
  const CarLogTile(this.l, {super.key});

  @override
  Widget build(BuildContext context) {
    final sub = [formatShortDate(l.date), if (l.km != null) formatKm(l.km!), if (l.note.isNotEmpty) l.note].join(' · ');
    return ListTile(
      leading: Icon(l.kind == CarLogKind.repair ? Icons.car_crash_outlined : Icons.build_outlined),
      title: Text(l.kind == CarLogKind.repair ? 'إصلاح: ${l.title}' : l.title),
      subtitle: Text(sub),
      trailing: l.cost == null ? null : Text(formatMoney(l.cost!)),
      onLongPress: () => _delete(context),
    );
  }

  Future<void> _delete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('حذف من السجل؟'),
        content: Text(l.txnId != null ? 'يُحذف معه المصروف المسجّل له.' : 'لن يُحذف أي مصروف.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok == true && context.mounted) await context.read<AppState>().deleteCarLog(l);
  }
}

/// The + button on the car tab.
Future<void> carAddMenu(BuildContext context) async {
  final choice = await showModalBottomSheet<int>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.build_outlined),
            title: const Text('تسجيل صيانة دورية'),
            onTap: () => Navigator.pop(c, 0),
          ),
          ListTile(
            leading: const Icon(Icons.car_crash_outlined),
            title: const Text('تسجيل إصلاح طارئ'),
            onTap: () => Navigator.pop(c, 1),
          ),
          ListTile(
            leading: const Icon(Icons.speed),
            title: const Text('تحديث قراءة العداد'),
            onTap: () => Navigator.pop(c, 2),
          ),
          ListTile(
            leading: const Icon(Icons.add_circle_outline),
            title: const Text('إضافة قطعة لجدول الصيانة'),
            onTap: () => Navigator.pop(c, 3),
          ),
        ],
      ),
    ),
  );
  if (!context.mounted) return;
  switch (choice) {
    case 0:
      await serviceForm(context, const []);
    case 1:
      await repairForm(context);
    case 2:
      await askKm(context);
    case 3:
      await editPart(context, null);
  }
}

Future<void> askKm(BuildContext context) async {
  final s = context.read<AppState>();
  final c = TextEditingController(text: s.currentKm?.toString() ?? '');
  final v = await showDialog<int>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('قراءة العداد الآن'),
      content: TextField(
        controller: c,
        autofocus: true,
        onTap: () => cursorToEnd(c),
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(suffixText: 'كم'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () => Navigator.pop(d, int.tryParse(c.text.replaceAll(',', '').trim())),
          child: const Text('حفظ'),
        ),
      ],
    ),
  );
  if (v != null && v > 0) await s.addKmReading(v, DateTime.now());
}

// ---------------- part details ----------------

void openPart(BuildContext context, CarPart p) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => _PartScreen(p.id)));

class _PartScreen extends StatelessWidget {
  final String partId;
  const _PartScreen(this.partId);

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final p = s.carPart(partId);
    if (p == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('حُذفت هذه القطعة')),
      );
    }
    final st = s.statusOf(p);
    final logs = s.carLogs.where((l) => l.partId == p.id).toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(p.name),
        actions: [
          IconButton(icon: const Icon(Icons.edit_outlined), tooltip: 'تعديل', onPressed: () => editPart(context, p)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    partStatusText(st),
                    style: TextStyle(color: _stateColors[st.state], fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  if (st.last != null)
                    Text(
                      'آخر تغيير: ${formatShortDate(st.last!.date)}'
                      '${st.last!.km != null ? ' عند ${formatKm(st.last!.km!)}' : ''}',
                    ),
                  if (st.nextKm != null) Text('التغيير القادم عند ${formatKm(st.nextKm!)}'),
                  if (p.intervalKm != null) Text('يُغيَّر كل ${formatKm(p.intervalKm!)}'),
                  if (p.intervalMonths != null) Text('أو كل ${p.intervalMonths} شهر، أيهما أقرب'),
                  if (p.price != null) Text('التكلفة المعتادة ${formatMoney(p.price!)}'),
                  if (p.note.isNotEmpty) Text(p.note),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: () => serviceForm(context, [p]),
            icon: const Icon(Icons.build),
            label: Text(st.last == null ? 'سجّل آخر تغيير' : 'تمّت الصيانة'),
          ),
          const SizedBox(height: 16),
          if (logs.isNotEmpty) ...[
            Text('السجل', style: Theme.of(context).textTheme.titleMedium),
            Card(child: Column(children: [for (final l in logs) CarLogTile(l)])),
            Text('للحذف اضغط مطولاً على السطر', style: Theme.of(context).textTheme.bodySmall),
          ],
        ],
      ),
    );
  }
}

Future<void> editPart(BuildContext context, CarPart? p) =>
    showModalBottomSheet(context: context, isScrollControlled: true, builder: (_) => _PartForm(p));

class _PartForm extends StatefulWidget {
  final CarPart? p;
  const _PartForm(this.p);

  @override
  State<_PartForm> createState() => _PartFormState();
}

class _PartFormState extends State<_PartForm> {
  late final _name = TextEditingController(text: widget.p?.name);
  late final _km = TextEditingController(text: widget.p?.intervalKm?.toString() ?? '');
  late final _months = TextEditingController(text: widget.p?.intervalMonths?.toString() ?? '');
  late final _price = TextEditingController(
    text: widget.p?.price == null ? '' : formatMoney(widget.p!.price!, withCurrency: false),
  );
  late final _note = TextEditingController(text: widget.p?.note);
  String? _error;

  Future<void> _save() async {
    final km = int.tryParse(_km.text.replaceAll(',', '').trim());
    final months = int.tryParse(_months.text.trim());
    final pt = _price.text.trim();
    final price = pt.isEmpty ? null : parseMoney(pt);
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'اكتب اسم القطعة');
      return;
    }
    if (km == null && months == null) {
      setState(() => _error = 'اكتب كل كم كيلو (أو كل كم شهر) تُغيَّر');
      return;
    }
    await context.read<AppState>().saveCarPart(
      CarPart(
        id: widget.p?.id ?? newId(),
        name: _name.text.trim(),
        intervalKm: km,
        intervalMonths: months,
        price: price,
        note: _note.text.trim(),
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.p == null ? 'قطعة جديدة' : 'تعديل القطعة',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                if (widget.p != null)
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'حذف',
                    onPressed: () async {
                      final s = context.read<AppState>();
                      Navigator.of(context).pop();
                      await s.deleteCarPart(widget.p!.id);
                    },
                  ),
              ],
            ),
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'القطعة (مثلاً: زيت مكينة)'),
            ),
            TextField(
              controller: _km,
              onTap: () => cursorToEnd(_km),
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'تُغيَّر كل', suffixText: 'كم'),
            ),
            TextField(
              controller: _months,
              onTap: () => cursorToEnd(_months),
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'أو كل (اختياري)', suffixText: 'شهر'),
            ),
            TextField(
              controller: _price,
              onTap: () => cursorToEnd(_price),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'التكلفة المعتادة (اختياري)', suffixText: 'ر.س'),
            ),
            TextField(
              controller: _note,
              decoration: const InputDecoration(labelText: 'ملاحظة (مثلاً: نوع الزيت)'),
            ),
            if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 16),
            FilledButton(onPressed: _save, child: const Text('حفظ')),
          ],
        ),
      ),
    );
  }
}

// ---------------- service & repair ----------------

Future<void> serviceForm(BuildContext context, List<CarPart> preselected) =>
    showModalBottomSheet(context: context, isScrollControlled: true, builder: (_) => _ServiceForm(preselected));

Future<void> repairForm(BuildContext context) =>
    showModalBottomSheet(context: context, isScrollControlled: true, builder: (_) => const _ServiceForm(null));

/// [preselected] null = emergency repair form.
class _ServiceForm extends StatefulWidget {
  final List<CarPart>? preselected;
  const _ServiceForm(this.preselected);

  @override
  State<_ServiceForm> createState() => _ServiceFormState();
}

class _ServiceFormState extends State<_ServiceForm> {
  bool get _repair => widget.preselected == null;
  late final Set<String> _parts = {...?widget.preselected?.map((p) => p.id)};
  late final _title = TextEditingController();
  late final _km = TextEditingController(text: context.read<AppState>().currentKm?.toString() ?? '');
  late final _cost = TextEditingController();
  late final _note = TextEditingController();
  String? _accountId;
  DateTime _date = DateTime.now();
  String? _error;

  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>();
    if (!_repair && _parts.isEmpty) {
      _parts.addAll(s.carAlerts.where((a) => a.state == PartState.due).map((a) => a.part.id));
    }
    final usual = s.carParts.where((p) => _parts.contains(p.id)).fold(0, (sum, p) => sum + (p.price ?? 0));
    if (usual > 0) _cost.text = formatMoney(usual, withCurrency: false);
  }

  Future<void> _save() async {
    final s = context.read<AppState>();
    final km = int.tryParse(_km.text.replaceAll(',', '').trim());
    final ct = _cost.text.trim();
    final cost = ct.isEmpty ? null : parseMoney(ct);
    if (ct.isNotEmpty && cost == null) {
      setState(() => _error = 'المبلغ غير صحيح');
      return;
    }
    if (cost != null && cost > 0 && _accountId == null) {
      setState(() => _error = 'اختر الحساب الذي دفعت منه');
      return;
    }
    if (_repair) {
      if (_title.text.trim().isEmpty) {
        setState(() => _error = 'اكتب ما الذي أُصلح');
        return;
      }
      await s.recordRepair(
        title: _title.text.trim(),
        km: km,
        date: _date,
        cost: cost,
        accountId: _accountId,
        note: _note.text.trim(),
      );
    } else {
      if (_parts.isEmpty) {
        setState(() => _error = 'اختر قطعة واحدة على الأقل');
        return;
      }
      if (km == null) {
        setState(() => _error = 'اكتب قراءة العداد وقت الصيانة');
        return;
      }
      await s.recordService(
        parts: s.carParts.where((p) => _parts.contains(p.id)).toList(),
        km: km,
        date: _date,
        cost: cost,
        accountId: _accountId,
        note: _note.text.trim(),
      );
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_repair ? 'إصلاح طارئ' : 'صيانة دورية', style: Theme.of(context).textTheme.titleLarge),
            if (!_repair) ...[
              const SizedBox(height: 8),
              const Text('ما الذي تغيّر؟'),
              Wrap(
                spacing: 6,
                children: [
                  for (final p in s.carParts)
                    FilterChip(
                      label: Text(p.name),
                      selected: _parts.contains(p.id),
                      onSelected: (v) => setState(() => v ? _parts.add(p.id) : _parts.remove(p.id)),
                    ),
                ],
              ),
            ],
            if (_repair)
              TextField(
                controller: _title,
                decoration: const InputDecoration(labelText: 'ما الذي أُصلح؟ (مثلاً: بطارية، كفر)'),
              ),
            TextField(
              controller: _km,
              onTap: () => cursorToEnd(_km),
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: _repair ? 'العداد (اختياري)' : 'العداد وقت الصيانة',
                suffixText: 'كم',
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event),
              title: Text(formatShortDate(_date)),
              onTap: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: _date,
                  firstDate: DateTime(2000),
                  lastDate: DateTime.now(),
                );
                if (d != null) setState(() => _date = d);
              },
            ),
            TextField(
              controller: _cost,
              onTap: () => cursorToEnd(_cost),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'التكلفة (اتركها فارغة إن لم تُرد تسجيلها مصروفاً)',
                suffixText: 'ر.س',
              ),
            ),
            DropdownButtonFormField<String>(
              initialValue: _accountId,
              decoration: const InputDecoration(labelText: 'من حساب'),
              items: [for (final a in s.activeAccounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
              onChanged: (v) => setState(() => _accountId = v),
            ),
            TextField(
              controller: _note,
              decoration: const InputDecoration(labelText: 'ملاحظة (مثلاً: الورشة، نوع الزيت)'),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _save, child: const Text('حفظ')),
          ],
        ),
      ),
    );
  }
}

// ---------------- organizing parts ----------------

void openCarOrganizer(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const _PartsOrderScreen()));

class _PartsOrderScreen extends StatelessWidget {
  const _PartsOrderScreen();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final parts = s.carParts;
    return Scaffold(
      appBar: AppBar(title: const Text('ترتيب قطع الصيانة')),
      floatingActionButton: FloatingActionButton(
        heroTag: 'add-part',
        tooltip: 'قطعة جديدة',
        onPressed: () => editPart(context, null),
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              'اسحب القطعة من المقبض ⠿ لترتيبها، واضغط عليها لتعديل اسمها ومسافتها. '
              'المتأخرة والقريبة تبقى في أعلى الجدول دائماً.',
            ),
          ),
          Expanded(
            child: ReorderableListView(
              buildDefaultDragHandles: false,
              padding: const EdgeInsets.only(bottom: 80),
              onReorderItem: (from, to) {
                final ids = [for (final p in parts) p.id];
                ids.insert(to, ids.removeAt(from));
                s.reorderCarParts(ids);
              },
              children: [
                for (var k = 0; k < parts.length; k++)
                  ListTile(
                    key: ValueKey(parts[k].id),
                    leading: ReorderableDragStartListener(index: k, child: const Icon(Icons.drag_indicator)),
                    title: Text(parts[k].name),
                    subtitle: parts[k].intervalKm == null ? null : Text('كل ${formatKm(parts[k].intervalKm!)}'),
                    onTap: () => editPart(context, parts[k]),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: 'حذف',
                      onPressed: () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (d) => AlertDialog(
                            title: Text('حذف «${parts[k].name}»؟'),
                            content: const Text('يبقى سجل صيانتها السابق.'),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
                              FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('حذف')),
                            ],
                          ),
                        );
                        if (ok == true) await s.deleteCarPart(parts[k].id);
                      },
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
