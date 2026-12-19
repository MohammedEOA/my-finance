import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../../i18n/widgets.dart';
import 'package:provider/provider.dart';

import '../../util/format.dart';
import '../models.dart';
import '../store.dart';
import 'widgets.dart';
import '../../ui/unsaved_guard.dart';

/// «التصحيحات التلقائية»: what the reading learnt from my corrections, to
/// look over, change, turn off or delete.
class LessonsScreen extends StatelessWidget {
  const LessonsScreen({super.key});

  Future<void> _edit(BuildContext context, MishwarStore s, LabelRule? x) async {
    final label = TextEditingController(text: x?.label ?? '');
    var field = x?.field ?? 'time';
    final ok = await showFormDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(x == null ? 'كلمة جديدة' : 'تعديل الكلمة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              TextField(
                controller: label,
                autofocus: x == null,
                decoration: const InputDecoration(labelText: 'الكلمة في الرسالة', hintText: 'مثل: زمن الوصول'),
              ),
              DropdownButtonFormField<String>(
                initialValue: field,
                decoration: const InputDecoration(labelText: 'الرقم بعدها هو'),
                items: [for (final e in lessonFields.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => set(() => field = v ?? field),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حفظ')),
          ],
        ),
      ),
    );
    if (ok != true || label.text.trim().isEmpty) return;
    final r = x ?? LabelRule(id: newId(), label: '', field: field);
    r
      ..label = label.text.trim()
      ..field = field;
    s.saveRule(r);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    final theme = Theme.of(context);
    final examples = s.examples.reversed.toList();
    return Scaffold(
      appBar: AppBar(title: const Text('التصحيحات التلقائية')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-rule',
        onPressed: () => _edit(context, s, null),
        icon: const Icon(Icons.add),
        label: const Text('كلمة جديدة'),
      ),
      body: ListView(
        padding: const EdgeInsets.only(top: 6, bottom: 96),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Text(
              'كل ما تصحّحه في «هذا ما فهمته» يتعلّم منه التطبيق ويعتمده في الرسائل القادمة. '
              'تقدر تعدّله أو توقفه أو تحذفه من هنا.',
              style: theme.textTheme.bodySmall,
            ),
          ),
          Section(
            title: 'كلمات تعلّمتها (${s.rules.length})',
            children: [
              if (s.rules.isEmpty)
                const Text(
                  'لا شيء بعد. مثلاً إذا صحّحت الوقت ورسالتك فيها «زمن الوصول 9» أتعلّم أن الرقم بعد «زمن الوصول» هو الوقت.',
                ),
              for (final x in s.rules)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Switch(
                    value: x.on,
                    onChanged: (v) {
                      x.on = v;
                      s.saveRule(x);
                    },
                  ),
                  title: Text('«${x.label}» ← ${lessonFields[x.field] ?? x.field}'),
                  subtitle: Text(x.used == 0 ? 'لم تُستخدم بعد' : 'استُخدمت ${x.used} مرة'),
                  onTap: () => _edit(context, s, x),
                  trailing: IconButton(
                    tooltip: tr('حذف الكلمة'),
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => s.removeRule(x),
                  ),
                ),
            ],
          ),
          Section(
            title: 'رسائل صحّحتها (${s.examples.length})',
            children: [
              Text(
                'القراءة الذكية ترى أقرب رسالتين منها قبل أن تقرأ رسالة جديدة، فتقرأها بنفس طريقتك.',
                style: theme.textTheme.bodySmall,
              ),
              if (examples.isEmpty) const Text('لا شيء بعد.'),
              for (final x in examples)
                Card(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 6,
                            children: [
                              Text(x.message, maxLines: 4, overflow: TextOverflow.ellipsis),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  for (final e in x.answer.entries)
                                    Pill('${_answerLabels[e.key] ?? e.key}: ${e.value}', theme.colorScheme.primary),
                                ],
                              ),
                              Text(formatShortDate(x.at), style: theme.textTheme.bodySmall),
                            ],
                          ),
                        ),
                        Column(
                          children: [
                            Switch(
                              value: x.on,
                              onChanged: (v) {
                                x.on = v;
                                s.save(now: true);
                              },
                            ),
                            IconButton(
                              tooltip: tr('حذف الرسالة'),
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => s.removeExample(x),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

const _answerLabels = {
  'amount': 'المبلغ',
  'service': 'الخدمة',
  'hours': 'المدة',
  'time': 'الوقت',
  'district': 'الحي',
  'address': 'العنوان',
};
