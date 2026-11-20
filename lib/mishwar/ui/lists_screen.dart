import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../util/format.dart';
import '../device.dart';
import '../geo.dart';
import '../messages.dart';
import '../english.dart';
import '../models.dart';
import '../parser.dart' show norm;
import '../store.dart';
import 'widgets.dart';

void _push(BuildContext c, Widget w) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => w));

/// The lists the trips read messages with, and the message templates.
class TripListsScreen extends StatelessWidget {
  const TripListsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    return Scaffold(
      appBar: AppBar(title: const Text('إعدادات المشاوير')),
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
            leading: const Icon(Icons.chat_outlined),
            title: const Text('قوالب الرسائل'),
            subtitle: const Text('رسالة الموعد ورسالة «وصلت» للعميل'),
            onTap: () => _push(context, const TemplatesScreen()),
          ),
          _RatesCard(rates: s.rates),
          const MapsKeyCard(),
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

class SpecialistsScreen extends StatelessWidget {
  const SpecialistsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    return _ListPage(
      title: 'المختصون',
      addLabel: 'إضافة مختص',
      empty: 'أضف المختصين مع موقع استلام كل واحد.',
      onAdd: () => s.addSpecialist(),
      items: [for (final x in s.specialists) _SpecialistCard(key: ValueKey(x.id), sp: x)],
    );
  }
}

class _SpecialistCard extends StatefulWidget {
  final Specialist sp;
  const _SpecialistCard({super.key, required this.sp});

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
          value: x.nationality,
          label: 'الجنسية',
          hint: 'مثال: فلبينية',
          onChanged: (v) {
            x.nationality = v;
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
            ButtonSegment(value: false, label: Text('يستلم الآن')),
            ButtonSegment(value: true, label: Text('على الحساب (لاحقاً)')),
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
            locPill(x.loc != null, x.locRaw, busy: _busy),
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
                tooltip: 'انسخ أسعاره لمختصين آخرين',
                onPressed: () => _copyTo(context, s, x),
                icon: const Icon(Icons.copy_all_outlined),
              ),
            _deleteButton(context, 'المختص', () => s.removeSpecialist(x)),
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
    final unset = s.districts.where((x) => !x.hasTier && x.price == 0).length;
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
          if (unset > 0)
            Text(
              '$unset حي بلا سعر بعد',
              style: const TextStyle(color: Color(0xFF9A5F06), fontWeight: FontWeight.w600),
            ),
          OutlinedButton.icon(
            onPressed: () => _importJeddah(s),
            icon: const Icon(Icons.download_outlined, size: 18),
            label: const Text('أضف أحياء جدة الجاهزة بحدودها'),
          ),
          TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'ابحث عن حي', isDense: true),
            onChanged: (v) => setState(() => _q = v),
          ),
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
                  label: Text(x.hasTier || x.price == 0 ? 'سعر خاص' : 'سعر خاص · ${formatMoney(x.price)}'),
                  selected: !x.hasTier,
                  onSelected: (_) {
                    x.tier = -1;
                    save();
                  },
                ),
              ],
            ),
            if (!x.hasTier)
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

class ServicesScreen extends StatelessWidget {
  const ServicesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    return _ListPage(
      title: 'الخدمات',
      addLabel: 'إضافة خدمة',
      empty: 'لا توجد خدمات بعد. التطبيق يتعرّف أيضاً على كلمات مثل مساج وبدكير.',
      onAdd: () => s.addService(),
      items: [
        for (final x in s.services)
          Section(
            key: ValueKey(x.id),
            title: x.name.isEmpty ? 'خدمة جديدة' : x.name,
            children: [
              FieldText(
                value: x.name,
                label: 'الخدمة',
                onChanged: (v) {
                  x.name = v.trim();
                  s.save();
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
                key: ValueKey('en-${x.id}-${x.en.isEmpty ? autoEnglish(x.name) : ''}'),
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
      ],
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
                  s.setTemplates(customer: defaultCustomerTemplate, arrived: defaultArrivedTemplate);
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
    final all = context.watch<MishwarStore>().services.where((x) => x.name.isNotEmpty).toList();
    final x = widget.sp;
    final theme = Theme.of(context);
    if (all.isEmpty) {
      return Text('أضف الخدمات من «الخدمات» لتحدد ما يقدمه المختص وسعر كل خدمة له.', style: theme.textTheme.bodySmall);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('الخدمات التي يقدمها ومبلغه في كل خدمة', style: theme.textTheme.titleSmall),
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
                  onChanged: (on) {
                    setState(() => on == true ? x.prices[v.id] = x.prices[v.id] ?? x.fee : x.prices.remove(v.id));
                    widget.onChanged();
                  },
                ),
              ),
              if (x.prices.containsKey(v.id))
                SizedBox(
                  width: 110,
                  child: MoneyField(
                    key: ValueKey('price-${x.id}-${v.id}'),
                    halalas: x.prices[v.id] ?? 0,
                    label: 'مبلغه',
                    onChanged: (h) {
                      x.prices[v.id] = h;
                      widget.onChanged();
                    },
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

/// Picks the specialists who take [from]'s prices and way of payment.
Future<void> _copyTo(BuildContext context, MishwarStore s, Specialist from) async {
  final picked = <String>{};
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        final others = s.specialists.where((x) => x.id != from.id).toList();
        return AlertDialog(
          title: Text('نفس أسعار ${from.name.isEmpty ? 'هذا المختص' : from.name}'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: [
                Text(
                  'تُنسخ أسعار الخدمات، والمبلغ المعتاد، و«يستلم الآن/على الحساب».',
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
  s.copyPrices(from, s.specialists.where((x) => picked.contains(x.id)));
  if (context.mounted) toast(context, 'نُسخت الأسعار إلى ${picked.length} مختص');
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
