// Small pieces shared by the trips pages (ported from the standalone app).
import 'package:flutter/material.dart';

import '../../util/format.dart';
import '../models.dart' show District, Job, districtTiers, specialTier;
import '../text.dart' show westernDigits;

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
      decoration: InputDecoration(
        labelText: widget.label,
        hintText: widget.hint,
        helperText: widget.helper,
        suffixIcon:
            widget.suffix ??
            (widget.clearable && _c.text.isNotEmpty
                ? IconButton(
                    tooltip: 'امسح',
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
  final List<Widget> children;
  final Color? accent;
  const Section({super.key, required this.title, this.trailing, required this.children, this.accent});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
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
                  child: Text(title, style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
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

Widget locPill(bool has, String raw, {bool busy = false}) {
  if (has) return const Pill('📍 موقع محدد', Color(0xFF0B7A5F));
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
  });

  static String _hours(double h) => h == 0 ? '' : (h == h.roundToDouble() ? '${h.toInt()}' : '$h');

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
                        tooltip: 'احذف الخدمة ${i + 1}',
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
                      child: FieldText(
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
                            on ? jobs[i].sids.add(id) : jobs[i].sids.remove(id);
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
