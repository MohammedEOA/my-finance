// Small pieces shared by the trips pages (ported from the standalone app).
import 'package:flutter/material.dart' hide Text, InputDecoration;

import 'package:flutter/services.dart' show TextInputFormatter;

import '../../i18n/widgets.dart';

import '../../util/format.dart';
import '../geo.dart' show LatLng;
import '../models.dart' show District, Job, districtTiers, specialTier;
import '../text.dart' show westernDigits, withoutChatStamps;
import '../../ui/unsaved_guard.dart';
import '../../ui/search_box.dart';

/// Drops «[التاريخ، الوقت] الاسم:» from what is pasted out of a WhatsApp chat.
final noChatStamps = TextInputFormatter.withFunction((_, v) {
  final clean = withoutChatStamps(v.text);
  return clean == v.text
      ? v
      : TextEditingValue(
          text: clean,
          selection: TextSelection.collapsed(offset: clean.length),
        );
});

/// A text field bound to a value in the model: edits go out through
/// [onChanged]; a new [value] from elsewhere shows unless you're typing.
class FieldText extends StatefulWidget {
  final String value;
  final String label;
  final ValueChanged<String> onChanged;
  final TextInputType? keyboard;
  final int? maxLines;
  final int minLines;
  final bool ltr;
  final String? hint;
  final Widget? suffix;
  final String? helper;

  /// An × to empty it.
  final bool clearable;

  /// Choices offered as you type (the registered services); typing narrows them.
  final List<String> options;

  const FieldText({
    super.key,
    required this.value,
    required this.label,
    required this.onChanged,
    this.keyboard,
    this.maxLines = 1,
    this.minLines = 1,
    this.ltr = false,
    this.hint,
    this.suffix,
    this.helper,
    this.clearable = false,
    this.options = const [],
  });

  @override
  State<FieldText> createState() => _FieldTextState();
}

class _FieldTextState extends State<FieldText> {
  late final TextEditingController _c = TextEditingController(text: widget.value);
  final _focus = FocusNode();

  @override
  void didUpdateWidget(FieldText old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && widget.value != _c.text) _c.text = widget.value;
  }

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  Widget _field(BuildContext context, VoidCallback? submit) => ListenableBuilder(
    listenable: _c,
    builder: (_, _) => TextField(
      controller: _c,
      focusNode: _focus,
      keyboardType: widget.keyboard,
      maxLines: widget.maxLines,
      minLines: widget.minLines,
      textDirection: widget.ltr ? TextDirection.ltr : null,
      inputFormatters: [noChatStamps],
      decoration: InputDecoration(
        labelText: widget.label,
        hintText: widget.hint,
        helperText: widget.helper,
        suffixIcon:
            widget.suffix ??
            (widget.clearable && _c.text.isNotEmpty
                ? IconButton(
                    tooltip: tr('امسح'),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () {
                      _c.clear();
                      widget.onChanged('');
                    },
                  )
                : null),
        isDense: true,
      ),
      onChanged: widget.onChanged,
      onSubmitted: submit == null ? null : (_) => submit(),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (widget.options.isEmpty) return _field(context, null);
    return RawAutocomplete<String>(
      textEditingController: _c,
      focusNode: _focus,
      optionsBuilder: (v) {
        final q = v.text.trim();
        if (q.isEmpty) return widget.options;
        return widget.options.where((o) => o.contains(q) && o != q);
      },
      onSelected: widget.onChanged,
      fieldViewBuilder: (context, _, _, submit) => _field(context, submit),
      optionsViewBuilder: (context, pick, options) => Align(
        alignment: AlignmentDirectional.topStart,
        child: Material(
          elevation: 4,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 240, maxWidth: 320),
            child: ListView(
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              children: [for (final o in options) ListTile(dense: true, title: Text(o), onTap: () => pick(o))],
            ),
          ),
        ),
      ),
    );
  }
}

/// An amount in riyals, kept as halalas.
class MoneyField extends StatelessWidget {
  final int halalas;
  final String label;
  final ValueChanged<int> onChanged;
  const MoneyField({super.key, required this.halalas, required this.label, required this.onChanged});

  @override
  Widget build(BuildContext context) => FieldText(
    value: halalas == 0 ? '' : formatMoney(halalas, withCurrency: false, mask: false).replaceAll(',', ''),
    label: label,
    keyboard: const TextInputType.numberWithOptions(decimal: true),
    onChanged: (v) => onChanged(parseMoney(v) ?? 0),
  );
}

/// A titled block on a page.
class Section extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final Widget? badge;
  final List<Widget> children;
  final Color? accent;
  const Section({super.key, required this.title, this.trailing, this.badge, required this.children, this.accent});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final heading = Text(title, style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600));
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      shape: accent == null
          ? null
          : RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: accent!, width: 1.5),
            ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: badge == null
                      ? heading
                      : Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [heading, badge!],
                        ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 10),
            ...children
                .expand((w) => [w, const SizedBox(height: 10)])
                .take(children.isEmpty ? 0 : children.length * 2 - 1),
          ],
        ),
      ),
    );
  }
}

/// A small coloured label.
class Pill extends StatelessWidget {
  final String text;
  final Color color;
  const Pill(this.text, this.color, {super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(99)),
    child: Text(
      text,
      style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600),
    ),
  );
}

Widget genderPill(bool male) => male ? const Pill('رجل', Color(0xFF2B5BA6)) : const Pill('امرأة', Color(0xFFA2386E));

Widget locPill(LatLng? loc, String raw, {bool busy = false}) {
  if (loc != null && loc.approx) return const Pill('📍 موقع تقريبي', Color(0xFF9A5F06));
  if (loc != null) return const Pill('📍 موقع محدد', Color(0xFF0B7A5F));
  if (busy) return const Pill('جاري قراءة الرابط…', Color(0xFF9A5F06));
  if (raw.trim().isNotEmpty) return const Pill('لا توجد إحداثيات', Color(0xFF9A5F06));
  return const Pill('لا يوجد موقع', Color(0xFFB4371F));
}

void toast(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));
}

Future<bool> confirm(BuildContext context, String title, String body, {String yes = 'نعم', bool danger = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: Theme.of(c).colorScheme.error) : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(yes),
        ),
      ],
    ),
  );
  return r == true;
}

/// Green WhatsApp button.
class WhatsAppButton extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;
  const WhatsAppButton({super.key, required this.label, required this.onPressed});

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF128C4A), foregroundColor: Colors.white),
    onPressed: onPressed,
    icon: const Icon(Icons.chat_outlined),
    label: Text(label),
  );
}

/// The services of one customer, each in its own box with its specialists and
/// hours. Removing down to one service hands it back ([onSingle]).
class JobsEditor extends StatelessWidget {
  final List<Job> jobs;

  /// The specialists who can be chosen: id and name.
  final List<(String, String)> people;
  final VoidCallback onChanged;
  final void Function(Job last) onSingle;

  /// The English shown for a service (null: no English field).
  final String Function(Job)? english;
  final String keyPrefix;

  /// The registered services to choose from, and the ids of those a name holds.
  final List<String> options;
  final List<String> Function(String)? idsOf;

  /// Whether a service is counted per person as it is set (null: no choice shown).
  final bool Function(Job)? perPerson;

  const JobsEditor({
    super.key,
    required this.jobs,
    required this.people,
    required this.onChanged,
    required this.onSingle,
    this.english,
    this.keyPrefix = 'job',
    this.options = const [],
    this.idsOf,
    this.perPerson,
  });

  /// People to choose from: one more than the highest chosen, at least two, up to the services.
  int get _persons {
    final top = jobs.fold(0, (a, j) => j.who > a ? j.who : a);
    final n = top + 1 < 2 ? 2 : top + 1;
    return n > jobs.length ? jobs.length : n;
  }

  /// Not said in the message: one hour (as it is counted).
  static String _hours(double h) => h <= 0 ? '1' : (h == h.roundToDouble() ? '${h.toInt()}' : '$h');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        for (var i = 0; i < jobs.length; i++)
          Container(
            key: ValueKey('$keyPrefix-$i-${jobs.length}'),
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
            decoration: BoxDecoration(
              border: Border.all(color: theme.colorScheme.outlineVariant),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Row(
                  children: [
                    Text('الخدمة ${i + 1}', style: theme.textTheme.titleSmall),
                    const Spacer(),
                    if (jobs.length > 1)
                      IconButton(
                        tooltip: tr('احذف الخدمة ${i + 1}'),
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () {
                          jobs.removeAt(i);
                          if (jobs.length == 1) return onSingle(jobs.single);
                          onChanged();
                        },
                      ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: FieldText(
                        value: jobs[i].name,
                        label: 'الخدمة',
                        options: options,
                        onChanged: (v) {
                          jobs[i].name = v;
                          if (idsOf != null) jobs[i].serviceIds = idsOf!(v);
                          onChanged();
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 90,
                      child: perPerson != null && perPerson!(jobs[i])
                          ? FieldText(
                              key: ValueKey('$keyPrefix-$i-people'),
                              value: '${jobs[i].people}',
                              label: 'أشخاص',
                              hint: '1',
                              keyboard: TextInputType.number,
                              onChanged: (v) {
                                jobs[i].people = int.tryParse(westernDigits(v)) ?? 1;
                                onChanged();
                              },
                            )
                          : FieldText(
                              key: ValueKey('$keyPrefix-$i-hours'),
                              value: _hours(jobs[i].hours),
                              label: 'ساعات',
                              hint: '1',
                              keyboard: const TextInputType.numberWithOptions(decimal: true),
                              onChanged: (v) {
                                jobs[i].hours = double.tryParse(westernDigits(v).replaceAll(',', '.')) ?? 0;
                                onChanged();
                              },
                            ),
                    ),
                  ],
                ),
                if (perPerson != null)
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(visualDensity: VisualDensity.compact),
                    segments: const [
                      ButtonSegment(value: false, label: Text('بالساعة')),
                      ButtonSegment(value: true, label: Text('بالشخص')),
                    ],
                    selected: {perPerson!(jobs[i])},
                    onSelectionChanged: (v) {
                      jobs[i].per = v.first ? 'person' : 'hour';
                      onChanged();
                    },
                  ),
                if (jobs.length > 1)
                  Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('لمن؟', style: theme.textTheme.bodySmall),
                      for (var w = 1; w <= _persons; w++)
                        ChoiceChip(
                          label: Text('الشخص $w'),
                          visualDensity: VisualDensity.compact,
                          selected: jobs[i].who == w,
                          onSelected: (on) {
                            jobs[i].who = on ? w : 0;
                            onChanged();
                          },
                        ),
                    ],
                  ),
                if (english != null)
                  FieldText(
                    value: english!(jobs[i]),
                    label: 'بالإنجليزي (لرسالة المختص)',
                    ltr: true,
                    onChanged: (v) {
                      jobs[i].en = v.trim();
                      onChanged();
                    },
                  ),
                if (people.isEmpty)
                  Text('اختر المختصين أولاً ثم حدّد من يقدّم كل خدمة.', style: theme.textTheme.bodySmall)
                else
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final (id, name) in people)
                        FilterChip(
                          label: Text(name),
                          selected: jobs[i].sids.contains(id),
                          onSelected: (on) {
                            // One service, one specialist: choosing another lets the first go.
                            if (on) {
                              jobs[i].sids
                                ..clear()
                                ..add(id);
                            } else {
                              jobs[i].sids.remove(id);
                            }
                            onChanged();
                          },
                        ),
                    ],
                  ),
              ],
            ),
          ),
        OutlinedButton.icon(
          onPressed: () {
            jobs.add(Job());
            onChanged();
          },
          icon: const Icon(Icons.add, size: 18),
          label: const Text('خدمة أخرى'),
        ),
      ],
    );
  }
}

/// The link's district is not the one chosen: put it right or leave it.
class DistrictMismatch extends StatelessWidget {
  final String link;
  final String chosen;
  final VoidCallback onFix;
  final VoidCallback onIgnore;
  const DistrictMismatch({
    super.key,
    required this.link,
    required this.chosen,
    required this.onFix,
    required this.onIgnore,
  });

  @override
  Widget build(BuildContext context) {
    const c = Color(0xFFB4371F);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 4),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.08),
        border: Border.all(color: c.withValues(alpha: 0.4)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'الرابط في حي $link وأنت اخترت حي $chosen',
            style: const TextStyle(color: c, fontWeight: FontWeight.w600),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(onPressed: onIgnore, child: const Text('تجاهل')),
              FilledButton.tonal(onPressed: onFix, child: Text('صحّح إلى حي $link')),
            ],
          ),
        ],
      ),
    );
  }
}

/// A district with no category yet, or with its own price: choose its category
/// or write its price (kept for the district in the settings).
class DistrictPriceBox extends StatelessWidget {
  final District district;
  final void Function(int tier, {int? price}) onSet;
  const DistrictPriceBox({super.key, required this.district, required this.onSet});

  @override
  Widget build(BuildContext context) {
    final x = district;
    if (x.hasTier) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Text(
            x.special ? 'حي ${x.name} له سعر خاص' : 'حي ${x.name} غير مصنّف: اختر تصنيفه',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (var i = 0; i < districtTiers.length; i++)
                ChoiceChip(label: Text(districtTiers[i]), selected: x.tier == i, onSelected: (_) => onSet(i)),
              ChoiceChip(label: const Text('سعر خاص'), selected: x.special, onSelected: (_) => onSet(specialTier)),
            ],
          ),
          if (x.special)
            MoneyField(
              key: ValueKey('dprice-${x.id}'),
              halalas: x.price,
              label: 'سعر حي ${x.name} (ريال)',
              onChanged: (v) => onSet(specialTier, price: v),
            ),
        ],
      ),
    );
  }
}

/// A list to choose from, with a search box at its top (typing narrows it).
/// Returns the chosen id; [free] also lets a new typed value be taken.
Future<String?> pickFrom(
  BuildContext context, {
  required String title,
  required List<(String id, String label, String sub)> items,
  bool free = false,
}) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (c) => _PickSheet(title: title, items: items, free: free),
);

class _PickSheet extends StatefulWidget {
  final String title;
  final List<(String, String, String)> items;
  final bool free;
  const _PickSheet({required this.title, required this.items, required this.free});

  @override
  State<_PickSheet> createState() => _PickSheetState();
}

class _PickSheetState extends State<_PickSheet> {
  String _q = '';

  static String _fold(String s) => s
      .replaceAll(RegExp('[أإآ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .replaceAll(RegExp(r'[ً-ْ]'), '')
      .toLowerCase();

  @override
  Widget build(BuildContext context) {
    final q = _fold(_q.trim());
    final list = [
      for (final x in widget.items)
        if (q.isEmpty || _fold(x.$2).contains(q) || _fold(x.$3).contains(q)) x,
    ];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(widget.title, style: Theme.of(context).textTheme.titleMedium),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SearchBox(
                autofocus: true,
                hint: 'اكتب للبحث',
                onChanged: (v) => setState(() => _q = v),
                onSubmitted: (_) {
                  if (list.length == 1) Navigator.pop(context, list.single.$1);
                },
              ),
            ),
            Expanded(
              child: ListView(
                children: [
                  if (widget.free && _q.trim().isNotEmpty && !list.any((x) => _fold(x.$2) == q))
                    ListTile(
                      leading: const Icon(Icons.add),
                      title: Text('«${_q.trim()}»'),
                      onTap: () => Navigator.pop(context, '+${_q.trim()}'),
                    ),
                  for (final x in list)
                    ListTile(
                      title: Text(x.$2),
                      subtitle: x.$3.isEmpty ? null : Text(x.$3),
                      onTap: () => Navigator.pop(context, x.$1),
                    ),
                  if (list.isEmpty && !widget.free) const Padding(padding: EdgeInsets.all(16), child: Text('لا نتائج')),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A field showing the chosen value; a tap opens [pickFrom].
class PickField extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback onTap;

  /// Shows × to empty the choice (null: no ×).
  final VoidCallback? onClear;
  const PickField({super.key, required this.label, required this.value, required this.onTap, this.onClear});

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(8),
    onTap: onTap,
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        suffixIcon: onClear == null
            ? const Icon(Icons.arrow_drop_down)
            : IconButton(tooltip: tr('امسح'), icon: const Icon(Icons.close, size: 18), onPressed: onClear),
      ),
      child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis),
    ),
  );
}

/// A one-line text dialog; null when cancelled.
Future<String?> askText(BuildContext context, String title, String initial) {
  final c = TextEditingController(text: initial);
  return showFormDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: TextField(controller: c, autofocus: true, onSubmitted: (v) => Navigator.pop(d, v)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(d, c.text), child: const Text('حفظ')),
      ],
    ),
  );
}
