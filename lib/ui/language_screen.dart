import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter/material.dart' as m show Text;

import '../i18n/data_translator.dart';
import '../i18n/widgets.dart';
import '../state/app_state.dart';

import 'package:provider/provider.dart';

import 'feedback.dart';
import 'search_box.dart';
import 'unsaved_guard.dart';

/// «اللغة»: Arabic or English, and the translations corrected by hand.
class LanguageTile extends StatelessWidget {
  const LanguageTile({super.key});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.translate),
      title: const Text('اللغة · Language'),
      subtitle: Text(Lang.en ? 'English' : 'العربية'),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LanguageScreen())),
    );
  }
}

class LanguageScreen extends StatefulWidget {
  const LanguageScreen({super.key});

  @override
  State<LanguageScreen> createState() => _LanguageScreenState();
}

class _LanguageScreenState extends State<LanguageScreen> {
  String _q = '';
  bool _downloading = false;

  Future<void> _set(String lang) async {
    await context.read<AppState>().db.setMeta('lang', lang);
    Lang.set(lang);
  }

  @override
  Widget build(BuildContext context) {
    final all =
        Lang.learnedAll.entries
            .where((e) => _q.isEmpty || e.key.contains(_q) || e.value.toLowerCase().contains(_q.toLowerCase()))
            .toList()
          ..sort((a, b) => a.key.compareTo(b.key));
    return Scaffold(
      appBar: AppBar(title: const Text('اللغة · Language')),
      body: ValueListenableBuilder<int>(
        valueListenable: Lang.version,
        builder: (context, _, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'ar', label: m.Text('العربية')),
                ButtonSegment(value: 'en', label: m.Text('English')),
              ],
              selected: {Lang.code.value},
              onSelectionChanged: (v) => _set(v.first),
            ),
            const SizedBox(height: 12),
            const Text(
              'في الإنجليزية تُترجم الأسماء والملاحظات على الجوال تلقائياً، وتُحفظ. '
              'اضغط أي ترجمة لتصحيحها.',
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _downloading
                  ? null
                  : () async {
                      setState(() => _downloading = true);
                      final ok = await DataTranslator.download();
                      if (!mounted) return;
                      setState(() => _downloading = false);
                      showMessage(ok ? 'نموذج الترجمة جاهز على الجوال' : 'تعذّر تنزيل نموذج الترجمة، تأكد من الإنترنت');
                    },
              icon: _downloading
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.download_outlined),
              label: Text(
                DataTranslator.modelReady == true ? 'نموذج الترجمة جاهز' : 'تنزيل نموذج الترجمة (30 ميجا تقريباً)',
              ),
            ),
            const SizedBox(height: 16),
            if (Lang.learnedAll.isNotEmpty) ...[
              SearchBox(hint: 'ابحث في الترجمات', onChanged: (v) => setState(() => _q = v.trim())),
              const SizedBox(height: 8),
            ],
            for (final e in all)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: m.Text(e.key),
                subtitle: m.Text(e.value, textDirection: TextDirection.ltr, textAlign: TextAlign.start),
                trailing: Lang.fixes.containsKey(e.key) ? const Icon(Icons.edit, size: 16) : null,
                onTap: () => _edit(e.key, e.value),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _edit(String ar, String en) async {
    final c = TextEditingController(text: en);
    final out = await showFormDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: m.Text(ar),
        content: TextField(
          controller: c,
          autofocus: true,
          textDirection: TextDirection.ltr,
          decoration: const InputDecoration(labelText: 'بالإنجليزي'),
        ),
        actions: [
          if (Lang.fixes.containsKey(ar))
            TextButton(onPressed: () => Navigator.pop(d, ''), child: const Text('الترجمة التلقائية')),
          FilledButton(onPressed: () => Navigator.pop(d, c.text), child: const Text('حفظ')),
        ],
      ),
    );
    if (out != null) Lang.fix(ar, out);
  }
}
