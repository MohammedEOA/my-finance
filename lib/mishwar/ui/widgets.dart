// Small pieces shared by the trips pages (ported from the standalone app).
import 'package:flutter/material.dart';

import '../../util/format.dart';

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

  @override
  Widget build(BuildContext context) => TextField(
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
      suffixIcon: widget.suffix,
      isDense: true,
    ),
    onChanged: widget.onChanged,
  );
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
