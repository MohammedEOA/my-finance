import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../../i18n/widgets.dart';
import 'package:provider/provider.dart';

import '../../util/format.dart';
import '../device.dart';
import '../geo.dart';
import '../messages.dart';
import '../english.dart';
import '../models.dart';
import '../parser.dart' show norm, sameNationality;
import '../smart.dart';
import '../store.dart';
import '../text.dart';
import '../../ui/search_box.dart';
import '../../util/error_log.dart';
import 'report_screen.dart' show TimingView;
import 'widgets.dart';
import '../../edition.dart';
import '../../ui/unsaved_guard.dart';

void _push(BuildContext c, Widget w) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => w));

/// The lists the trips read messages with, and the message templates.
class TripListsScreen extends StatelessWidget {
  const TripListsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    return Scaffold(
      appBar: AppBar(title: const Text('إعدادات العمل الحر')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.people_outline),
            title: const Text('المختصون'),
            subtitle: Text('${s.specialists.length} · الاسم والموقع والمبلغ'),
            onTap: () => _push(context, const SpecialistsScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.map_outlined),
            title: const Text('الأحياء'),
            subtitle: Text('${s.districts.length} · سعر التوصيل وحدود الحي'),
            onTap: () => _push(context, const DistrictsScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.spa_outlined),
            title: const Text('الخدمات'),
            subtitle: Text('${s.services.length}'),
            onTap: () => _push(context, const ServicesScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.price_change_outlined),
            title: const Text('أسعار الفئات'),
            subtitle: const Text('مبلغ المختص والمختصة، على الراتب والحر، في كل خدمة'),
            onTap: () => _push(context, const CategoryPricesScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.chat_outlined),
            title: const Text('قوالب الرسائل'),
            subtitle: const Text('رسالة الموعد ورسالة «وصلت» للعميل'),
            onTap: () => _push(context, const TemplatesScreen()),
          ),
          const _PlacesCard(),
          _RatesCard(rates: s.rates),
          const _FeesCard(),
          const _ExcusesCard(),
          const MapsKeyCard(),
          if (!isLite) const SmartCard(),
          Section(
            title: 'رسالة «اقتربت» للمختص',
            children: [
              ...[
                FieldText(
                  key: ValueKey('ap${s.approachTemplate == defaultApproachTemplate}'),
                  value: s.approachTemplate,
                  label: 'نص الرسالة',
                  minLines: 2,
                  maxLines: 5,
                  onChanged: (v) => s.setApproach(template: v),
                ),
                Text(
                  'يفتح زر «رسالة الوصول» في بطاقة المختص واتساب والرسالة جاهزة. المتغير: {الاسم}.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (s.approachTemplate != defaultApproachTemplate)
                  TextButton(
                    onPressed: () => s.setApproach(template: defaultApproachTemplate),
                    child: const Text('استرجاع النص الأصلي'),
                  ),
              ],
            ],
          ),
          Section(
            title: 'تنبيه «تحرّك الآن»',
            children: [
              FieldText(
                value: '${s.alertLead}',
                label: 'قبل وقت الانطلاق بـ (دقيقة)',
                keyboard: TextInputType.number,
                onChanged: (v) => s.setAlertLead(int.tryParse(westernDigits(v)) ?? 10),
              ),
              Text(
                'يصلك إشعار قبل وقت انطلاقك (وقت المرور على أول مختص ناقص مدة الطريق من موقع الانطلاق)، وإشعار عند انتهاء وقت الجلسة.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'هذه البيانات على جوالك فقط، ولا تصل لأحد من العائلة. وهي ضمن النسخة الاحتياطية اليومية لمالي.',
            ),
          ),
        ],
      ),
    );
  }
}

/// A page listing one kind of record, with an add button.
class _ListPage extends StatelessWidget {
  final String title;
  final String addLabel;
  final String empty;
  final VoidCallback onAdd;
  final List<Widget> items;
  final Widget? intro;
  const _ListPage({
    required this.title,
    required this.addLabel,
    required this.empty,
    required this.onAdd,
    required this.items,
    this.intro,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: onAdd,
      icon: const Icon(Icons.add),
      label: Text(addLabel),
    ),
    body: ListView(
      padding: const EdgeInsets.only(top: 6, bottom: 96),
      children: [
        if (intro != null) Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), child: intro),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(empty, textAlign: TextAlign.center),
          ),
        ...items,
      ],
    ),
  );
}

Widget _deleteButton(BuildContext context, String what, Future<void> Function() delete) => Align(
  alignment: AlignmentDirectional.centerEnd,
  child: TextButton.icon(
    style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
    onPressed: () async {
      if (await confirm(context, 'حذف $what؟', 'لا يمكن التراجع عن الحذف.', yes: 'حذف', danger: true)) await delete();
    },
    icon: const Icon(Icons.delete_outline, size: 18),
    label: const Text('حذف'),
  ),
);

/// The specialists as a small table: name, nationality, woman/man, salaried
/// (the centre's own, paid later) or free (paid on the spot), and an edit button.
class SpecialistsScreen extends StatefulWidget {
  const SpecialistsScreen({super.key});

  @override
  State<SpecialistsScreen> createState() => _SpecialistsScreenState();
}

class _SpecialistsScreenState extends State<SpecialistsScreen> {
  /// The column sorted by (null = his usual order) and its direction.
  int? _col;
  bool _asc = true;
  String _q = '';

  /// Which to list: null all, true those available, false those not.
  bool? _avail = true;

  /// Filters: who gives this service, men or women, of this nationality (null = any).
  String? _service;
  bool? _male;
  String? _nat;

  static String _key(Specialist x, int col) => switch (col) {
    0 => x.name,
    1 => x.nationality.trim(),
    2 => x.male ? 'مختص' : 'مختصة',
    _ => x.later ? 'راتب' : 'حر',
  };

  /// A tap on a title: A→Z, then Z→A, then back to the usual order.
  void _tapHead(int col) => setState(() {
    if (_col != col) {
      _col = col;
      _asc = true;
    } else if (_asc) {
      _asc = false;
    } else {
      _col = null;
    }
  });

  Widget _head(String text, int col, int flex, TextStyle? style) => Expanded(
    flex: flex,
    child: InkWell(
      onTap: () => _tapHead(col),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Flexible(
              child: Text(text, style: style?.copyWith(fontWeight: _col == col ? FontWeight.w800 : null)),
            ),
            if (_col == col) Icon(_asc ? Icons.arrow_downward : Icons.arrow_upward, size: 14),
          ],
        ),
      ),
    ),
  );

  Future<void> _natOrder(MishwarStore s) async {
    final list = s.natList;
    final keys = [...s.sortKeys];
    var free = s.freeFirst, men = s.menFirst;
    const names = {'pay': 'الدفع', 'gender': 'الجنس', 'nat': 'الجنسية', 'name': 'الاسم'};
    final add = TextEditingController();
    await showFormSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(c).viewInsets.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('ترتيب المختصين', style: Theme.of(c).textTheme.titleMedium),
              Text('اسحب الأعمدة: الأعلى يُرتَّب به أولاً، ثم الذي بعده.', style: Theme.of(c).textTheme.bodySmall),
              ReorderableListView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                onReorderItem: (a, b) => set(() => keys.insert(b, keys.removeAt(a))),
                children: [
                  for (var i = 0; i < keys.length; i++)
                    ListTile(
                      key: ValueKey('k-${keys[i]}'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle)),
                      title: Text('${i + 1}. ${names[keys[i]]}'),
                      trailing: switch (keys[i]) {
                        'pay' => TextButton(
                          onPressed: () => set(() => free = !free),
                          child: Text(free ? 'الحر أولاً' : 'الراتب أولاً'),
                        ),
                        'gender' => TextButton(
                          onPressed: () => set(() => men = !men),
                          child: Text(men ? 'المختصون أولاً' : 'المختصات أولاً'),
                        ),
                        'nat' => const Text('بالترتيب أدناه'),
                        _ => const Text('أبجدياً'),
                      },
                    ),
                ],
              ),
              const Divider(),
              Text('ترتيب الجنسيات', style: Theme.of(c).textTheme.titleSmall),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.45),
                child: ReorderableListView(
                  shrinkWrap: true,
                  buildDefaultDragHandles: false,
                  onReorderItem: (a, b) => set(() => list.insert(b, list.removeAt(a))),
                  children: [
                    for (var i = 0; i < list.length; i++)
                      ListTile(
                        key: ValueKey(list[i]),
                        contentPadding: EdgeInsets.zero,
                        leading: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle)),
                        title: Text('${i + 1}. ${list[i]}'),
                        trailing: IconButton(
                          tooltip: tr('احذف ${list[i]}'),
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => set(() => list.removeAt(i)),
                        ),
                      ),
                  ],
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: add,
                      decoration: const InputDecoration(labelText: 'جنسية أخرى', isDense: true),
                    ),
                  ),
                  TextButton(
                    onPressed: () => set(() {
                      final n = add.text.trim();
                      if (n.isNotEmpty && !list.any((x) => sameNationality(x, n))) list.add(n);
                      add.clear();
                    }),
                    child: const Text('أضف'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: () {
                  s.setNatOrder(list, keys: keys, free: free, men: men);
                  Navigator.pop(c);
                },
                child: const Text('حفظ الترتيب'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    final theme = Theme.of(context);
    final head = theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.outline);
    final q = norm(_q.trim());
    final rows = [
      for (final x in s.specialistsInOrder)
        if ((_avail == null || x.available == _avail) &&
            (_service == null || x.prices.containsKey(_service)) &&
            (_male == null || x.male == _male) &&
            (_nat == null || sameNationality(x.nationality, _nat!)) &&
            (q.isEmpty || [...x.names, x.nationality, x.note].any((n) => norm(n).contains(q))))
          x,
    ];
    final nats = <String>[];
    for (final x in s.specialists) {
      final n = x.nationality.trim();
      if (n.isNotEmpty && !nats.any((y) => sameNationality(y, n))) nats.add(n);
    }
    final filtered = _service != null || _male != null || _nat != null;
    if (_col != null) {
      rows.sort((a, b) => (_asc ? 1 : -1) * _key(a, _col!).compareTo(_key(b, _col!)));
    }
    return Scaffold(
      appBar: AppBar(
        title: Text('المختصون (${s.specialists.length})'),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: FilledButton.icon(
              onPressed: () => _push(context, SpecialistEditScreen(sp: Specialist(id: newId()), isNew: true)),
              icon: const Icon(Icons.person_add_alt, size: 18),
              label: const Text('مختص جديد'),
            ),
          ),
        ],
      ),
      body: s.specialists.isEmpty
          ? const Padding(
              padding: EdgeInsets.all(24),
              child: Text('أضف المختصين مع موقع استلام كل واحد من زر «مختص جديد».', textAlign: TextAlign.center),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: SearchBox(
                    hint: 'ابحث بالاسم أو الجنسية أو الملاحظة',
                    onChanged: (v) => setState(() => _q = v),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: SegmentedButton<int>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                        value: 1,
                        label: Text('متاحون (${s.specialists.where((x) => x.available).length})'),
                      ),
                      ButtonSegment(
                        value: 0,
                        label: Text('غير متاحين (${s.specialists.where((x) => !x.available).length})'),
                      ),
                      const ButtonSegment(value: 2, label: Text('الكل')),
                    ],
                    selected: {_avail == null ? 2 : (_avail! ? 1 : 0)},
                    onSelectionChanged: (v) => setState(() => _avail = v.first == 2 ? null : v.first == 1),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _FilterChipMenu<String>(
                        label: 'الخدمة',
                        value: _service,
                        text: (v) => s.services.where((x) => x.id == v).firstOrNull?.name ?? '',
                        options: [for (final v in s.services) v.id],
                        onChanged: (v) => setState(() => _service = v),
                      ),
                      _FilterChipMenu<bool>(
                        label: 'الجنس',
                        value: _male,
                        text: (v) => v ? 'مختص' : 'مختصة',
                        options: const [true, false],
                        onChanged: (v) => setState(() => _male = v),
                      ),
                      _FilterChipMenu<String>(
                        label: 'الجنسية',
                        value: _nat,
                        text: (v) => v,
                        options: nats,
                        onChanged: (v) => setState(() => _nat = v),
                      ),
                      if (filtered)
                        TextButton(
                          onPressed: () => setState(() => _service = _male = _nat = null),
                          child: Text('مسح التصفية (${rows.length})'),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 8, 6),
                  child: Row(
                    children: [
                      _head('الاسم', 0, 4, head),
                      _head('الجنسية', 1, 3, head),
                      _head('النوع', 2, 3, head),
                      _head('الدفع', 3, 2, head),
                      const SizedBox(width: 40),
                    ],
                  ),
                ),
                const Divider(height: 1),
                for (final x in rows) ...[
                  InkWell(
                    onTap: () => _push(context, SpecialistEditScreen(sp: x)),
                    child: Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 0, 4),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 4,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  x.name.isEmpty ? 'بدون اسم' : x.name,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: x.available ? null : theme.colorScheme.outline,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (!x.available) Text('غير متاح', style: theme.textTheme.labelSmall),
                              ],
                            ),
                          ),
                          Expanded(
                            flex: 3,
                            child: Text(
                              x.nationality.trim().isEmpty ? '—' : x.nationality.trim(),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Expanded(flex: 3, child: Text(x.male ? 'مختص' : 'مختصة')),
                          Expanded(
                            flex: 2,
                            child: Text(
                              x.later ? 'راتب' : 'حر',
                              style: TextStyle(
                                color: x.later ? theme.colorScheme.outline : const Color(0xFF0B7A5F),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: tr('تعديل ${x.name}'),
                            onPressed: () => _push(context, SpecialistEditScreen(sp: x)),
                            icon: const Icon(Icons.edit_outlined, size: 20),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                ],
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'راتب: تبع المركز ويُحاسَب لاحقاً. حر: يستلم مبلغه مباشرة. '
                    'اضغط عنوان أي عمود لترتيبه أبجدياً، ومرة ثانية عكسياً، وثالثة للترتيب المعتاد.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: OutlinedButton.icon(
                    onPressed: () => _natOrder(s),
                    icon: const Icon(Icons.swap_vert, size: 18),
                    label: const Text('ترتيب المختصين'),
                  ),
                ),
              ],
            ),
    );
  }
}

/// One specialist's details on their own page; «حفظ» closes it (and adds a new one).
class SpecialistEditScreen extends StatelessWidget {
  final Specialist sp;
  final bool isNew;
  const SpecialistEditScreen({super.key, required this.sp, this.isNew = false});

  @override
  Widget build(BuildContext context) {
    final s = context.read<MishwarStore>();
    return UnsavedGuard(
      child: Scaffold(
      appBar: AppBar(title: Text(isNew ? 'مختص جديد' : 'تعديل المختص')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          _SpecialistCard(sp: sp, isNew: isNew),
          if (!isNew)
            Section(
              title: 'الالتزام بمدة الجلسة',
              children: [
                TimingView(
                  sessionTiming(s.finished, sid: sp.id),
                  empty: 'لا جلسات منتهية بزر «انتهت الجلسة» بعد.',
                  excusable: false,
                ),
              ],
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: () {
              if (sp.name.trim().isEmpty) return toast(context, 'اكتب اسم المختص');
              if (isNew && !s.specialists.contains(sp)) s.specialists.insert(0, sp);
              s.save(now: true);
              Navigator.pop(context);
            },
            icon: const Icon(Icons.check),
            label: const Text('حفظ'),
          ),
        ),
      ),
    ),
    );
  }
}

class _SpecialistCard extends StatefulWidget {
  final Specialist sp;
  final bool isNew;
  const _SpecialistCard({required this.sp, this.isNew = false});

  @override
  State<_SpecialistCard> createState() => _SpecialistCardState();
}

class _SpecialistCardState extends State<_SpecialistCard> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final s = context.read<MishwarStore>();
    final x = widget.sp;
    void save() => s.save();
    return Section(
      title: x.name.isEmpty ? 'مختص جديد' : x.name,
      trailing: Wrap(
        spacing: 6,
        children: [
          genderPill(x.male),
          if (x.nationality.trim().isNotEmpty) Pill(x.nationality.trim(), const Color(0xFF5B6B7A)),
        ],
      ),
      children: [
        FieldText(
          value: x.name,
          label: 'الاسم',
          onChanged: (v) {
            x.name = v.trim();
            save();
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('متاح للعمل'),
          subtitle: Text(
            [
              if (!x.available) 'لا يُقترح في الطلبات حتى تعيده متاحاً',
              switch (s.lastWorked(x)) {
                final d? => 'آخر عمل معك: ${formatShortDate(d)}',
                null => 'لم يعمل معك بعد',
              },
            ].join(' · '),
          ),
          value: x.available,
          onChanged: (v) {
            setState(() => x.available = v);
            save();
          },
        ),
        FieldText(
          value: x.note,
          label: 'ملاحظة',
          maxLines: 3,
          clearable: true,
          onChanged: (v) {
            x.note = v;
            save();
          },
        ),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('امرأة')),
            ButtonSegment(value: true, label: Text('رجل')),
          ],
          selected: {x.male},
          onSelectionChanged: (v) {
            x.male = v.first;
            save();
            setState(() {});
          },
        ),
        FieldText(
          value: x.phone,
          label: 'جوال المختص (واتساب)',
          ltr: true,
          keyboard: TextInputType.phone,
          onChanged: (v) {
            x.phone = v.trim();
            save();
          },
        ),
        FieldText(
          value: x.callPhone,
          label: 'رقم الاتصال (إن كان غير الواتساب)',
          ltr: true,
          keyboard: TextInputType.phone,
          onChanged: (v) {
            x.callPhone = v.trim();
            save();
          },
        ),
        PickField(
          label: 'الجنسية',
          value: x.nationality.isEmpty ? 'اختر الجنسية' : x.nationality,
          onTap: () async {
            final v = await pickFrom(
              context,
              title: 'الجنسية',
              items: [for (final n in s.natList) (n, n, '')],
              free: true,
            );
            if (v == null) return;
            setState(() => x.nationality = v.startsWith('+') ? v.substring(1) : v);
            save();
          },
        ),
        Row(
          children: [
            Expanded(
              child: FieldText(
                value: x.aliases,
                label: 'أسماء أخرى (افصل بفاصلة)',
                onChanged: (v) {
                  x.aliases = v;
                  save();
                },
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 120,
              child: MoneyField(
                halalas: x.fee,
                label: 'المبلغ المعتاد',
                onChanged: (v) {
                  x.fee = v;
                  save();
                },
              ),
            ),
          ],
        ),
        // Their usual way of being paid; can still be changed on each trip.
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('حر: يستلم الآن')),
            ButtonSegment(value: true, label: Text('راتب: على الحساب')),
          ],
          selected: {x.later},
          onSelectionChanged: (v) {
            x.later = v.first;
            save();
            setState(() {});
          },
        ),
        _ServicePrices(sp: x, onChanged: save),
        Row(
          children: [
            const Text('موقع الاستلام  '),
            locPill(x.loc, x.locRaw, busy: _busy),
          ],
        ),
        FieldText(
          value: x.locRaw,
          label: 'رابط قوقل ماب أو إحداثيات',
          ltr: true,
          onChanged: (v) async {
            x.locRaw = v.trim();
            x.loc = parseLoc(x.locRaw);
            save();
            setState(() {});
            if (x.loc == null && isShortLink(x.locRaw)) {
              setState(() => _busy = true);
              final r = await resolveShort(x.locRaw);
              if (!mounted) return;
              x.loc = r;
              save();
              setState(() => _busy = false);
            }
          },
        ),
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: () async {
                toast(context, 'جاري تحديد موقعك…');
                final here = await currentLocation();
                if (!context.mounted) return;
                if (here == null) return toast(context, 'تعذّر تحديد موقعك. الصق رابط الموقع بدلاً من ذلك.');
                x.loc = here;
                x.locRaw = here.text;
                save();
                setState(() {});
              },
              icon: const Icon(Icons.my_location, size: 18),
              label: const Text('موقعي الحالي'),
            ),
            const Spacer(),
            if (s.specialists.length > 1)
              IconButton(
                tooltip: tr('انسخ أسعاره أو خدماته وأسعاره لمختصين آخرين'),
                onPressed: () => _copyTo(context, s, x),
                icon: const Icon(Icons.copy_all_outlined),
              ),
            if (!widget.isNew)
              _deleteButton(context, 'المختص', () async {
                await s.removeSpecialist(x);
                if (context.mounted) Navigator.pop(context);
              }),
          ],
        ),
      ],
    );
  }
}

class DistrictsScreen extends StatefulWidget {
  const DistrictsScreen({super.key});

  @override
  State<DistrictsScreen> createState() => _DistrictsScreenState();
}

class _DistrictsScreenState extends State<DistrictsScreen> {
  String _q = '';

  Future<void> _importJeddah(MishwarStore s) async {
    final n = s.importDistricts(await jeddahDistricts());
    if (mounted) toast(context, n == 0 ? 'أحياء جدة موجودة كلها' : 'أُضيف $n حياً من جدة بحدودها');
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    final q = norm(_q.trim());
    final shown = [
      for (final x in s.districts)
        if (q.isEmpty || x.names.any((n) => norm(n).contains(q))) x,
    ];
    final unset = s.districts.where((x) => !x.sorted).length;
    return _ListPage(
      title: 'الأحياء (${s.districts.length})',
      addLabel: 'إضافة حي',
      empty: 'لا توجد أحياء بعد.',
      intro: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          const Text(
            'اختر بُعد كل حي، وسعره من «أسعار المندوب». يُعرف الحي من اسمه في الرسالة، وإن لم يُذكر فمن موقع العميل داخل حدوده.',
          ),
          FilledButton.icon(
            onPressed: () => _push(context, const DistrictSortScreen()),
            icon: const Icon(Icons.checklist, size: 18),
            label: Text(unset > 0 ? 'صنّف الأحياء ($unset غير مصنّف)' : 'صنّف الأحياء'),
          ),
          OutlinedButton.icon(
            onPressed: () => _importJeddah(s),
            icon: const Icon(Icons.download_outlined, size: 18),
            label: const Text('أضف أحياء جدة الجاهزة بحدودها'),
          ),
          SearchBox(hint: 'ابحث عن حي', onChanged: (v) => setState(() => _q = v)),
        ],
      ),
      onAdd: () => s.addDistrict(),
      items: [for (final x in shown) _DistrictCard(key: ValueKey(x.id), d: x)],
    );
  }
}

class _DistrictCard extends StatefulWidget {
  final District d;
  const _DistrictCard({super.key, required this.d});

  @override
  State<_DistrictCard> createState() => _DistrictCardState();
}

class _DistrictCardState extends State<_DistrictCard> {
  @override
  Widget build(BuildContext context) {
    final s = context.read<MishwarStore>();
    final x = widget.d;
    final n = x.polygon.length;
    void save() {
      s.save();
      setState(() {});
    }

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    x.name.isEmpty ? 'حي جديد' : x.name,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                  ),
                ),
                if (!x.sorted) const Pill('غير مصنّف', Color(0xFF9A5F06)),
                const SizedBox(width: 6),
                Pill(n >= 3 ? 'له حدود' : 'بلا حدود', n >= 3 ? const Color(0xFF0B7A5F) : const Color(0xFF9A5F06)),
              ],
            ),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (var i = 0; i < districtTiers.length; i++)
                  ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    label: Text('${districtTiers[i]} · ${formatMoney(s.tierPrices[i])}'),
                    selected: x.tier == i,
                    onSelected: (_) {
                      x.tier = i;
                      save();
                    },
                  ),
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(!x.special || x.price == 0 ? 'سعر خاص' : 'سعر خاص · ${formatMoney(x.price)}'),
                  selected: x.special,
                  onSelected: (_) {
                    x.tier = specialTier;
                    save();
                  },
                ),
              ],
            ),
            if (x.special)
              MoneyField(
                halalas: x.price,
                label: 'السعر الخاص لهذا الحي',
                onChanged: (v) {
                  x.price = v;
                  s.save();
                },
              ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 8),
              shape: const Border(),
              collapsedShape: const Border(),
              dense: true,
              title: const Text('الاسم والحدود'),
              children: [
                FieldText(
                  value: x.name,
                  label: 'اسم الحي',
                  onChanged: (v) {
                    x.name = v.trim();
                    save();
                  },
                ),
                const SizedBox(height: 8),
                FieldText(
                  value: x.aliases,
                  label: 'أسماء أخرى',
                  onChanged: (v) {
                    x.aliases = v;
                    save();
                  },
                ),
                const SizedBox(height: 8),
                FieldText(
                  value: s.districtEn(x),
                  label: 'الاسم بالإنجليزي (لرسالة العميل)',
                  ltr: true,
                  onChanged: (v) {
                    x.en = v.trim();
                    save();
                  },
                ),
                const SizedBox(height: 8),
                FieldText(
                  value: x.polyText,
                  label: 'حدود الحي ($n نقطة، سطر لكل نقطة)',
                  ltr: true,
                  minLines: 3,
                  maxLines: 6,
                  hint: '21.5433, 39.1728',
                  onChanged: (v) {
                    x.polyText = v;
                    save();
                  },
                ),
                _deleteButton(context, 'الحي', () => s.removeDistrict(x)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The services as titles grouped by section; a tap opens one, a drag moves it.
class ServicesScreen extends StatefulWidget {
  const ServicesScreen({super.key});

  @override
  State<ServicesScreen> createState() => _ServicesScreenState();
}

class _ServicesScreenState extends State<ServicesScreen> {
  String? _open;

  List<String> _categories(MishwarStore s) => {
    for (final x in s.services)
      if (x.category.trim().isNotEmpty) x.category.trim(),
  }.toList();

  Future<void> _pickCategory(MishwarStore s, Service x) async {
    final add = TextEditingController();
    final v = await showFormSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(c).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('قسم «${x.name}»', style: Theme.of(c).textTheme.titleMedium),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('بدون قسم'),
              trailing: x.category.isEmpty ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(c, ''),
            ),
            for (final k in _categories(s))
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(k),
                trailing: x.category.trim() == k ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(c, k),
              ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: add,
                    decoration: const InputDecoration(labelText: 'قسم جديد', isDense: true),
                  ),
                ),
                TextButton(onPressed: () => Navigator.pop(c, add.text.trim()), child: const Text('أضف')),
              ],
            ),
          ],
        ),
      ),
    );
    if (v == null) return;
    x.category = v;
    // A service keeps the others of its section next to it.
    final rest = s.services.where((o) => o != x).toList();
    final at = rest.lastIndexWhere((o) => o.category.trim() == v && v.isNotEmpty);
    rest.insert(at < 0 ? rest.length : at + 1, x);
    s.services
      ..clear()
      ..addAll(rest);
    s.save(now: true);
    setState(() {});
  }

  /// Rename the sections and put them in order; the services follow their section.
  Future<void> _sections(MishwarStore s) async {
    final names = _categories(s);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: Text('الأقسام', style: Theme.of(c).textTheme.titleMedium),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text('اسحب من النقاط بجانب القسم لترتيبه، واضغط القلم لتغيير اسمه.'),
              ),
              Flexible(
                child: ReorderableListView.builder(
                  shrinkWrap: true,
                  buildDefaultDragHandles: false,
                  itemCount: names.length,
                  onReorderItem: (a, b) {
                    set(() => names.insert(b, names.removeAt(a)));
                    s.orderSections(names);
                    setState(() {});
                  },
                  itemBuilder: (_, i) => ListTile(
                    key: ValueKey('sec-${names[i]}'),
                    leading: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_indicator)),
                    title: Text(names[i]),
                    subtitle: Text('${s.services.where((x) => x.category.trim() == names[i]).length} خدمة'),
                    trailing: IconButton(
                      tooltip: tr('تغيير الاسم'),
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () async {
                        final v = await askText(c, 'اسم القسم', names[i]);
                        if (v == null || v.trim().isEmpty || v.trim() == names[i]) return;
                        s.renameSection(names[i], v.trim());
                        set(() {
                          names
                            ..clear()
                            ..addAll(_categories(s));
                        });
                        setState(() {});
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _details(MishwarStore s, Service x) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        FieldText(
          value: x.name,
          label: 'الخدمة',
          onChanged: (v) {
            x.name = v.trim();
            s.save();
          },
        ),
        OutlinedButton.icon(
          onPressed: () => _pickCategory(s, x),
          icon: const Icon(Icons.folder_outlined, size: 18),
          label: Text(x.category.isEmpty ? 'اختر القسم' : 'القسم: ${x.category}'),
        ),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('تُحسب بالساعة')),
            ButtonSegment(value: true, label: Text('تُحسب بالشخص')),
          ],
          selected: {x.perPerson},
          onSelectionChanged: (v) {
            x.perPerson = v.first;
            s.save(now: true);
          },
        ),
        FieldText(
          value: x.aliases,
          label: 'كلمات بديلة (افصل بفاصلة)',
          onChanged: (v) {
            x.aliases = v;
            s.save();
          },
        ),
        FieldText(
          key: ValueKey('en-${x.id}'),
          value: serviceEn(x),
          label: 'بالإنجليزي (لرسالة المختص)',
          ltr: true,
          helper: x.en.isEmpty ? 'ترجمة تلقائية، صحّحها إن لزم' : null,
          onChanged: (v) {
            x.en = v.trim();
            s.save();
          },
        ),
        _deleteButton(context, 'الخدمة', () => s.removeService(x)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    final theme = Theme.of(context);
    final list = s.services;
    return Scaffold(
      appBar: AppBar(
        title: Text('الخدمات (${list.length})'),
        actions: [
          if (_categories(s).isNotEmpty)
            IconButton(
              tooltip: tr('الأقسام: تعديل وترتيب'),
              icon: const Icon(Icons.folder_copy_outlined),
              onPressed: () => _sections(s),
            ),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: FilledButton.icon(
              onPressed: () => setState(() => _open = s.addService().id),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('إضافة خدمة'),
            ),
          ),
        ],
      ),
      body: list.isEmpty
          ? const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'لا توجد خدمات بعد. التطبيق يتعرّف أيضاً على كلمات مثل مساج وبدكير.',
                textAlign: TextAlign.center,
              ),
            )
          : ReorderableListView.builder(
              padding: const EdgeInsets.only(bottom: 32),
              buildDefaultDragHandles: false,
              itemCount: list.length,
              onReorderItem: (a, b) {
                final x = list.removeAt(a);
                list.insert(b, x);
                // Dropped among another section's services: it joins that section.
                final near = [if (b > 0) list[b - 1], if (b + 1 < list.length) list[b + 1]];
                if (near.isNotEmpty && near.every((o) => o.category != x.category)) x.category = near.first.category;
                s.save(now: true);
                setState(() {});
              },
              itemBuilder: (_, i) {
                final x = list[i];
                final head = i == 0 || list[i - 1].category.trim() != x.category.trim();
                final open = _open == x.id;
                return Column(
                  key: ValueKey(x.id),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (head)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                        child: Text(
                          x.category.trim().isEmpty ? 'بدون قسم' : x.category.trim(),
                          style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary),
                        ),
                      ),
                    Card(
                      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ListTile(
                            leading: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_indicator)),
                            title: Text(
                              x.name.isEmpty ? 'خدمة جديدة' : x.name,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            subtitle: Text(serviceEn(x), textDirection: TextDirection.ltr, textAlign: TextAlign.right),
                            trailing: Icon(open ? Icons.expand_less : Icons.expand_more),
                            onTap: () => setState(() => _open = open ? null : x.id),
                          ),
                          if (open) _details(s, x),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
    );
  }
}

class TemplatesScreen extends StatelessWidget {
  const TemplatesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    return Scaffold(
      appBar: AppBar(title: const Text('قوالب الرسائل')),
      body: ListView(
        padding: const EdgeInsets.only(top: 6, bottom: 32),
        children: [
          Section(
            title: 'رسالة الموعد للعميل',
            children: [
              const Text('المتغيرات: {الخدمة} {الوقت} {الحي} {المبلغ}'),
              FieldText(
                key: ValueKey('c${s.customerTemplate.hashCode == defaultCustomerTemplate.hashCode}'),
                value: s.customerTemplate,
                label: 'النص',
                minLines: 8,
                maxLines: 14,
                onChanged: (v) => s.setTemplates(customer: v),
              ),
            ],
          ),
          Section(
            title: 'رسالة الموعد بالإنجليزي',
            children: [
              const Text('المتغيرات: {service} {time} {district} {amount}'),
              FieldText(
                key: ValueKey('e${s.customerTemplateEn.hashCode == defaultCustomerTemplateEn.hashCode}'),
                value: s.customerTemplateEn,
                label: 'النص',
                ltr: true,
                minLines: 8,
                maxLines: 14,
                onChanged: (v) => s.setTemplates(customerEn: v),
              ),
            ],
          ),
          Section(
            title: 'رسالة «وصلت» للعميل',
            children: [
              FieldText(
                key: ValueKey('a${s.arrivedTemplate.hashCode == defaultArrivedTemplate.hashCode}'),
                value: s.arrivedTemplate,
                label: 'النص',
                minLines: 3,
                maxLines: 8,
                onChanged: (v) => s.setTemplates(arrived: v),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: OutlinedButton(
              onPressed: () async {
                if (await confirm(context, 'استرجاع القوالب الأصلية؟', 'سيُستبدل النص الحالي بالقالب الأصلي.')) {
                  s.setTemplates(
                    customer: defaultCustomerTemplate,
                    arrived: defaultArrivedTemplate,
                    customerEn: defaultCustomerTemplateEn,
                  );
                }
              },
              child: const Text('استرجاع القوالب الأصلية'),
            ),
          ),
        ],
      ),
    );
  }
}

/// The services a specialist gives, with what they get for each.
class _ServicePrices extends StatefulWidget {
  final Specialist sp;
  final VoidCallback onChanged;
  const _ServicePrices({required this.sp, required this.onChanged});

  @override
  State<_ServicePrices> createState() => _ServicePricesState();
}

class _ServicePricesState extends State<_ServicePrices> {
  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    final all = s.services.where((x) => x.name.isNotEmpty).toList();
    final x = widget.sp;
    final theme = Theme.of(context);
    final byCat = s.pricesOf(x);
    if (all.isEmpty) {
      return Text('أضف الخدمات من «الخدمات» لتحدد ما يقدمه المختص وسعر كل خدمة له.', style: theme.textTheme.bodySmall);
    }
    void changed(VoidCallback f) {
      setState(f);
      widget.onChanged();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('الخدمات التي يقدمها ومبلغه في كل خدمة', style: theme.textTheme.titleSmall),
        Text(
          'الفئة: ${specCategories[x.category]}. المبلغ من «أسعار الفئات» إلا ما جعلته استثناءً له.',
          style: theme.textTheme.bodySmall,
        ),
        for (final v in all)
          Row(
            children: [
              Expanded(
                child: CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: x.prices.containsKey(v.id),
                  title: Text(v.name),
                  onChanged: (on) => changed(() {
                    if (on == true) {
                      x.prices[v.id] = x.prices[v.id] ?? byCat[v.id] ?? x.fee;
                    } else {
                      x.prices.remove(v.id);
                      x.own.remove(v.id);
                    }
                  }),
                ),
              ),
              if (x.prices.containsKey(v.id))
                if (x.own.contains(v.id) || byCat[v.id] == null) ...[
                  SizedBox(
                    width: 110,
                    child: MoneyField(
                      key: ValueKey('price-${x.id}-${v.id}'),
                      halalas: x.prices[v.id] ?? 0,
                      label: x.own.contains(v.id) ? 'استثناء' : 'مبلغه',
                      onChanged: (h) {
                        x.prices[v.id] = h;
                        widget.onChanged();
                      },
                    ),
                  ),
                  if (byCat[v.id] != null)
                    IconButton(
                      tooltip: tr('ارجع لسعر الفئة'),
                      icon: const Icon(Icons.undo, size: 20),
                      onPressed: () => changed(() => x.own.remove(v.id)),
                    ),
                ] else
                  TextButton.icon(
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                    onPressed: () => changed(() {
                      x.own.add(v.id);
                      x.prices[v.id] = byCat[v.id]!;
                    }),
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: Text(formatMoney(byCat[v.id]!, withCurrency: false, mask: false)),
                  ),
            ],
          ),
        if (x.later && x.prices.isNotEmpty) ...[
          const Divider(),
          Text('جزء يُدفع كاش رغم أنه على الراتب', style: theme.textTheme.titleSmall),
          Text(
            'لخدمات معينة فقط: اكتب ما يستلمه كاش في الجلسة (بنفس طريقة السعر)، والباقي يبقى على الحساب. اتركه فارغاً لغيرها.',
            style: theme.textTheme.bodySmall,
          ),
          for (final v in all)
            if (x.prices.containsKey(v.id))
              Row(
                children: [
                  Expanded(child: Text(v.name)),
                  SizedBox(
                    width: 110,
                    child: MoneyField(
                      key: ValueKey('cash-${x.id}-${v.id}'),
                      halalas: x.cashParts[v.id] ?? 0,
                      label: 'كاش',
                      onChanged: (h) {
                        h > 0 ? x.cashParts[v.id] = h : x.cashParts.remove(v.id);
                        widget.onChanged();
                      },
                    ),
                  ),
                ],
              ),
        ],
      ],
    );
  }
}

/// What each of the four categories of specialists gets for each service.
class CategoryPricesScreen extends StatelessWidget {
  const CategoryPricesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    final all = s.services.where((x) => x.name.isNotEmpty).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('أسعار الفئات')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(
              'كل مختص يأخذ أسعار فئته حسب جنسه وطريقة دفعه (راتب أو حر). '
              'للاستثناء في خدمة معينة افتح صفحة المختص واضغط على السعر.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          for (final c in specCategories.entries)
            Section(
              title: c.value,
              trailing: Text('${s.specialists.where((x) => x.category == c.key).length} مختص'),
              children: [
                if (all.isEmpty) const Text('أضف الخدمات أولاً من «الخدمات».'),
                for (final v in all)
                  Row(
                    children: [
                      Expanded(child: Text(v.name)),
                      SizedBox(
                        width: 120,
                        child: MoneyField(
                          key: ValueKey('cat-${c.key}-${v.id}'),
                          halalas: s.categoryPrices[c.key]?[v.id] ?? 0,
                          label: 'المبلغ',
                          onChanged: (h) => s.setCategoryPrice(c.key, v.id, h),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Picks the specialists who take [from]'s prices and way of payment.
Future<void> _copyTo(BuildContext context, MishwarStore s, Specialist from) async {
  final picked = <String>{};
  var pricesOnly = false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        final others = s.specialists.where((x) => x.id != from.id).toList();
        return AlertDialog(
          title: Text('النسخ من ${from.name.isEmpty ? 'هذا المختص' : from.name}'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: [
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: false, label: Text('الخدمات والأسعار')),
                    ButtonSegment(value: true, label: Text('الأسعار فقط')),
                  ],
                  selected: {pricesOnly},
                  onSelectionChanged: (v) => set(() => pricesOnly = v.first),
                ),
                const SizedBox(height: 6),
                Text(
                  pricesOnly
                      ? 'تتغيّر أسعار الخدمات التي يقدّمها كل مختص فقط، ولا تُضاف له خدمات جديدة.'
                      : 'تُنسخ الخدمات بأسعارها، والمبلغ المعتاد، و«يستلم الآن/على الحساب».',
                  style: Theme.of(c).textTheme.bodySmall,
                ),
                for (final sex in [false, true])
                  if (others.any((x) => x.male == sex))
                    CheckboxListTile(
                      dense: true,
                      title: Text(sex ? 'كل الرجال' : 'كل النساء', style: const TextStyle(fontWeight: FontWeight.w600)),
                      value: others.where((x) => x.male == sex).every((x) => picked.contains(x.id)),
                      onChanged: (v) => set(() {
                        for (final x in others.where((x) => x.male == sex)) {
                          v == true ? picked.add(x.id) : picked.remove(x.id);
                        }
                      }),
                    ),
                const Divider(),
                for (final x in others)
                  CheckboxListTile(
                    dense: true,
                    title: Text(x.name.isEmpty ? 'بدون اسم' : x.name),
                    secondary: genderPill(x.male),
                    value: picked.contains(x.id),
                    onChanged: (v) => set(() => v == true ? picked.add(x.id) : picked.remove(x.id)),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
            FilledButton(
              onPressed: picked.isEmpty ? null : () => Navigator.pop(c, true),
              child: Text('انسخ (${picked.length})'),
            ),
          ],
        );
      },
    ),
  );
  if (ok != true) return;
  s.copyPrices(from, s.specialists.where((x) => picked.contains(x.id)), pricesOnly: pricesOnly);
  if (context.mounted) {
    toast(context, '${pricesOnly ? 'نُسخت الأسعار' : 'نُسخت الخدمات والأسعار'} إلى ${picked.length} مختص');
  }
}

/// The driver's prices besides each district's: hours, specialists, fixed extra.
class _RatesCard extends StatelessWidget {
  final TripRates rates;
  const _RatesCard({required this.rates});

  @override
  Widget build(BuildContext context) {
    final s = context.read<MishwarStore>();
    TripRates r() => s.rates;
    return Section(
      title: 'أسعار المندوب',
      children: [
        Text(
          'سعر الحي حسب بُعده، ويشمل أول ساعة (نصف ساعة وساعة سعرهما واحد):',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        Row(
          spacing: 8,
          children: [
            for (var j = 0; j < districtTiers.length; j++)
              Expanded(
                child: MoneyField(
                  key: ValueKey('tier-$j'),
                  halalas: s.tierPrices[j],
                  label: 'حي ${districtTiers[j]}',
                  onChanged: (v) => s.setTierPrice(j, v),
                ),
              ),
          ],
        ),
        Text('وحي «سعر خاص» يُكتب سعره في صفحة الأحياء.', style: Theme.of(context).textTheme.bodySmall),
        Text('ثم يُضاف ما يلي:', style: Theme.of(context).textTheme.bodySmall),
        MoneyField(
          halalas: rates.extraHour,
          label: 'زيادة كل ساعة بعد الأولى (ساعة ونص = ساعتين)',
          onChanged: (v) => s.setRates(TripRates(extraHour: v, extraSpec: r().extraSpec, bonus: r().bonus)),
        ),
        MoneyField(
          halalas: rates.extraSpec,
          label: 'زيادة كل مختص بعد الأول',
          onChanged: (v) => s.setRates(TripRates(extraHour: r().extraHour, extraSpec: v, bonus: r().bonus)),
        ),
        MoneyField(
          halalas: rates.bonus,
          label: 'مبلغك الإضافي الثابت في كل مشوار',
          onChanged: (v) => s.setRates(TripRates(extraHour: r().extraHour, extraSpec: r().extraSpec, bonus: v)),
        ),
        Text(
          'المبلغ الإضافي الثابت لا يُكتب في رسالة المجموعة، ويُخصم مما تدين به للعمل الحر.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// «رسوم الجلسات»: fees some sessions carry, paid to someone else from the
/// session's money; each with its usual amount, ticked on the trip.
class _FeesCard extends StatelessWidget {
  const _FeesCard();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    return Section(
      title: 'رسوم الجلسات',
      children: [
        Text(
          'رسوم تُخصم من قيمة بعض الجلسات لطرف آخر. اكتب اسمها ومبلغها المعتاد، ثم علّمها في المشوار الذي فيه رسوم.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        for (final f in s.sessionFees)
          Row(
            key: ValueKey('fee-${f.id}'),
            spacing: 8,
            children: [
              Expanded(
                flex: 3,
                child: FieldText(
                  value: f.name,
                  label: 'اسم الرسوم',
                  onChanged: (v) => s.editSessionFee(f, name: v),
                ),
              ),
              Expanded(
                flex: 2,
                child: MoneyField(
                  halalas: f.amount,
                  label: 'المبلغ المعتاد',
                  onChanged: (v) => s.editSessionFee(f, amount: v),
                ),
              ),
              IconButton(
                tooltip: tr('حذف'),
                icon: const Icon(Icons.delete_outline),
                onPressed: () => s.deleteSessionFee(f),
              ),
            ],
          ),
        OutlinedButton.icon(
          onPressed: () => s.addSessionFee('', 0),
          icon: const Icon(Icons.add),
          label: const Text('رسوم جديدة'),
        ),
      ],
    );
  }
}

/// «أعذار التأخير»: accepted reasons, some for my arrival, some for a
/// session's length; picked when a trip is late, and not counted then.
class _ExcusesCard extends StatelessWidget {
  const _ExcusesCard();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    final small = Theme.of(context).textTheme.bodySmall;
    List<Widget> group(bool arrive) => [
      Text(arrive ? 'تأخري في الوصول' : 'زيادة مدة الجلسة', style: Theme.of(context).textTheme.titleSmall),
      for (final e in s.excuses.where((e) => e.arrive == arrive))
        Row(
          key: ValueKey('excuse-${e.id}'),
          children: [
            Expanded(
              child: FieldText(value: e.text, label: 'العذر', onChanged: (v) => s.editExcuse(e, v)),
            ),
            IconButton(tooltip: tr('حذف'), icon: const Icon(Icons.delete_outline), onPressed: () => s.deleteExcuse(e)),
          ],
        ),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          onPressed: () => s.addExcuse(arrive: arrive),
          icon: const Icon(Icons.add, size: 18),
          label: Text(arrive ? 'عذر للوصول' : 'عذر للمدة'),
        ),
      ),
    ];
    return Section(
      title: 'أعذار التأخير',
      children: [
        Text(
          'إذا تأخرت أكثر من المسموح تُعرض هذه الأعذار لتختار منها، أو لا تختار إن لم يكن هناك عذر. العذر المقبول لا يُحسب تأخيراً، ويمكن تغييره من سجل المشاوير.',
          style: small,
        ),
        ...group(true),
        ...group(false),
      ],
    );
  }
}

/// His own Google Maps key, for drive times with traffic.
class MapsKeyCard extends StatelessWidget {
  const MapsKeyCard({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    return Section(
      title: 'وقت الطريق من قوقل ماب',
      trailing: Pill(
        s.mapsKey.isEmpty ? 'غير مفعّل' : 'مفعّل',
        s.mapsKey.isEmpty ? const Color(0xFF9A5F06) : const Color(0xFF0B7A5F),
      ),
      children: [
        FieldText(value: s.mapsKey, label: 'مفتاح قوقل (Routes API)', ltr: true, onChanged: s.setMapsKey),
        Text(
          s.mapsKey.isEmpty
              ? 'بدون مفتاح يُحسب الوقت من خدمة مجانية لا تعرف الزحام.'
              : 'يُحسب الوقت من قوقل مع الزحام الآن. وإن تعذّر ذلك يُحسب من الخدمة المجانية.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// The order-reading model: download once (on Wi-Fi), then it reads with no internet.
class SmartCard extends StatefulWidget {
  const SmartCard({super.key});

  @override
  State<SmartCard> createState() => _SmartCardState();
}

class _SmartCardState extends State<SmartCard> {
  /// Downloads in progress (model id → percent), kept if the page is left.
  static final _progress = <String, int>{};
  static final _installed = <String, bool>{};

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    for (final m in smartModels) {
      try {
        _installed[m.id] = await GemmaEngine.installed(m);
      } catch (_) {
        _installed[m.id] = false;
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _download(MishwarStore s, SmartModel m) async {
    setState(() => _progress[m.id] = 0);
    try {
      await GemmaEngine.install(m, (p) {
        _progress[m.id] = p;
        if (mounted) setState(() {});
      });
      _installed[m.id] = true;
      s.setSmartModel(m.id);
      if (mounted) toast(context, 'تم تحميل النموذج «${m.label}». سيُستخدم في قراءة الطلبات.');
    } catch (e, st) {
      logError('smart.install', e, st);
      if (mounted) toast(context, 'تعذّر التحميل. تأكد من الإنترنت وحاول مرة أخرى.');
    }
    _progress.remove(m.id);
    if (mounted) setState(() {});
  }

  Future<void> _remove(MishwarStore s, SmartModel m) async {
    try {
      await GemmaEngine.remove(m);
    } catch (e, st) {
      logError('smart.remove', e, st);
    }
    _installed[m.id] = false;
    if (s.smartModel == m.id) s.setSmartModel('');
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    final theme = Theme.of(context);
    final on = smartModelById(s.smartModel);
    return Section(
      title: 'القراءة الذكية (بدون إنترنت)',
      trailing: Pill(
        on == null ? 'غير مفعّلة' : 'مفعّلة: ${on.label}',
        on == null ? const Color(0xFF9A5F06) : const Color(0xFF0B7A5F),
      ),
      children: [
        Text(
          'نموذج يُحمَّل مرة واحدة داخل التطبيق، ثم يفهم رسائل الطلب بدون إنترنت ويكمّل ما فات القراءة العادية. '
          'حمّله على الواي فاي.',
          style: theme.textTheme.bodySmall,
        ),
        for (final m in smartModels)
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              border: Border.all(color: s.smartModel == m.id ? theme.colorScheme.primary : theme.dividerColor),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(m.label, style: const TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(width: 8),
                    Text(m.size, style: theme.textTheme.bodySmall),
                    const Spacer(),
                    if (_installed[m.id] == true && s.smartModel == m.id)
                      const Pill('يُستخدم', Color(0xFF0B7A5F))
                    else if (_installed[m.id] == true)
                      const Pill('محمّل', Color(0xFF5B6B7A)),
                  ],
                ),
                Text(
                  m.id == 'fast' ? 'أسرع وأصغر، وفهمه للعربي مقبول.' : 'أفضل فهماً للعربي، وأكبر حجماً.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 6),
                if (_progress.containsKey(m.id)) ...[
                  LinearProgressIndicator(value: _progress[m.id]! / 100),
                  const SizedBox(height: 4),
                  Text('جاري التحميل ${_progress[m.id]}٪', style: theme.textTheme.bodySmall),
                ] else if (_installed[m.id] == true)
                  Row(
                    children: [
                      if (s.smartModel != m.id)
                        FilledButton(onPressed: () => s.setSmartModel(m.id), child: const Text('استخدمه')),
                      if (s.smartModel == m.id)
                        OutlinedButton(onPressed: () => s.setSmartModel(''), child: const Text('أوقفه')),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () => _remove(s, m),
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: const Text('احذفه'),
                      ),
                    ],
                  )
                else
                  OutlinedButton.icon(
                    onPressed: _progress.isEmpty ? () => _download(s, m) : null,
                    icon: const Icon(Icons.download_outlined, size: 18),
                    label: Text('حمّل (${m.size})'),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Sorting the districts: pick a category, tick its districts. A district in
/// another category shows it (a tap moves it); the unsorted ones have their own tab.
class DistrictSortScreen extends StatefulWidget {
  const DistrictSortScreen({super.key});

  @override
  State<DistrictSortScreen> createState() => _DistrictSortScreenState();
}

class _DistrictSortScreenState extends State<DistrictSortScreen> {
  /// The category being filled; -1 = the unsorted ones.
  int _tier = 0;
  String _q = '';

  static const _tiers = [0, 1, 2, specialTier, -1];
  static String _label(int t) => t == -1 ? 'غير مصنّفة' : tierName(t);

  void _set(MishwarStore s, District d, int tier) {
    d.tier = tier;
    s.save();
  }

  Future<void> _move(MishwarStore s, District d) async {
    final to = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('نقل حي ${d.name} إلى', style: Theme.of(c).textTheme.titleMedium),
            for (final t in _tiers)
              ListTile(
                title: Text(_label(t)),
                trailing: d.tier == t ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(c, t),
              ),
          ],
        ),
      ),
    );
    if (to != null) _set(s, d, to);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    final q = norm(_q.trim());
    int count(int t) => s.districts.where((d) => t == -1 ? !d.sorted : d.tier == t).length;
    int rank(District d) => d.tier == _tier ? 0 : (!d.sorted ? 1 : 2);
    final shown =
        [
          for (final d in s.districts)
            if ((q.isEmpty || d.names.any((n) => norm(n).contains(q))) && (_tier != -1 || !d.sorted)) d,
        ]..sort((a, b) {
          // This category's districts first, then the unsorted, then the rest.
          final r = rank(a).compareTo(rank(b));
          return r != 0 ? r : a.name.compareTo(b.name);
        });
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('تصنيف الأحياء')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in _tiers)
                  ChoiceChip(
                    label: Text('${_label(t)} (${count(t)})'),
                    selected: _tier == t,
                    onSelected: (_) => setState(() => _tier = t),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Text(
              _tier == -1
                  ? 'اختر لكل حي فئته.'
                  : 'علّم على أحياء «${_label(_tier)}». الحي المصنّف في فئة أخرى تظهر فئته بجانبه، واضغطها لتغييرها.'
                        '${_tier < districtTiers.length ? ' سعرها ${formatMoney(s.tierPrices[_tier])}.' : ''}',
              style: theme.textTheme.bodySmall,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
            child: SearchBox(hint: 'ابحث عن حي', onChanged: (v) => setState(() => _q = v)),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.only(bottom: 24),
              itemCount: shown.length,
              itemBuilder: (c, i) {
                final d = shown[i];
                if (_tier == -1) {
                  return ListTile(
                    title: Text(d.name),
                    subtitle: Wrap(
                      spacing: 6,
                      children: [
                        for (final t in [0, 1, 2, specialTier])
                          ActionChip(
                            visualDensity: VisualDensity.compact,
                            label: Text(tierName(t)),
                            onPressed: () => _set(s, d, t),
                          ),
                      ],
                    ),
                  );
                }
                final other = d.sorted && d.tier != _tier;
                return CheckboxListTile(
                  value: d.tier == _tier,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(d.name),
                  secondary: other
                      ? ActionChip(
                          visualDensity: VisualDensity.compact,
                          avatar: const Icon(Icons.swap_horiz, size: 16),
                          label: Text(tierName(d.tier)),
                          onPressed: () => _move(s, d),
                        )
                      : (d.sorted ? null : Text('غير مصنّف', style: theme.textTheme.bodySmall)),
                  onChanged: (v) => _set(s, d, v == true ? _tier : -1),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Places to set off from («البيت», «المكتب»): «رتّب من…» offers them.
class _PlacesCard extends StatelessWidget {
  const _PlacesCard();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    return Section(
      title: 'مواقع الانطلاق',
      children: [
        Text(
          'أماكن تنطلق منها للمشاوير، يظهر كل منها في «رتّب من…» داخل المشوار.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        for (final x in s.places)
          Row(
            key: ValueKey('place-${x.id}'),
            children: [
              Expanded(
                child: Column(
                  spacing: 6,
                  children: [
                    FieldText(
                      value: x.name,
                      label: 'الاسم (مثال: البيت)',
                      onChanged: (v) {
                        x.name = v.trim();
                        s.save();
                      },
                    ),
                    FieldText(
                      value: x.raw,
                      label: 'رابط الموقع',
                      ltr: true,
                      helper: x.loc == null ? 'لم يُعرف المكان بعد' : null,
                      onChanged: (v) async {
                        x.raw = v.trim();
                        x.loc = parseLoc(x.raw);
                        s.save();
                        if (x.loc == null && isShortLink(x.raw)) {
                          x.loc = await resolveShort(x.raw);
                          s.save(now: true);
                        }
                      },
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: tr('احذف الموقع'),
                onPressed: () {
                  s.places.remove(x);
                  s.save(now: true);
                },
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
        OutlinedButton.icon(
          onPressed: () {
            s.places.add(StartPlace(id: newId()));
            s.save(now: true);
          },
          icon: const Icon(Icons.add, size: 18),
          label: const Text('أضف موقع انطلاق'),
        ),
      ],
    );
  }
}

const _anyChoice = Object();

/// A chip that opens a menu of [options]; «الكل» clears it.
class _FilterChipMenu<T extends Object> extends StatelessWidget {
  final String label;
  final T? value;
  final String Function(T) text;
  final List<T> options;
  final ValueChanged<T?> onChanged;
  const _FilterChipMenu({
    required this.label,
    required this.value,
    required this.text,
    required this.options,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => PopupMenuButton<Object>(
    tooltip: label,
    onSelected: (v) => onChanged(identical(v, _anyChoice) ? null : v as T),
    itemBuilder: (_) => [
      const PopupMenuItem<Object>(value: _anyChoice, child: Text('الكل')),
      for (final o in options) CheckedPopupMenuItem<Object>(value: o, checked: o == value, child: Text(text(o))),
    ],
    child: Chip(
      avatar: Icon(Icons.filter_list, size: 16, color: value == null ? null : Theme.of(context).colorScheme.primary),
      label: Text(value == null ? label : '$label: ${text(value as T)}'),
      backgroundColor: value == null ? null : Theme.of(context).colorScheme.primaryContainer,
    ),
  );
}
