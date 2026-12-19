import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../services/reminders.dart';
import '../services/sync.dart';
import '../state/app_state.dart';
import 'account_screen.dart';
import 'widgets.dart';
import 'unsaved_guard.dart';

class FamilyScreen extends StatelessWidget {
  const FamilyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<SyncService>();
    final s = context.watch<AppState>();
    final families = s.spaces.where((x) => x.isFamily).toList();
    final theme = Theme.of(context);

    if (!sync.signedIn) {
      return Scaffold(
        appBar: AppBar(title: const Text('المساحة العائلية')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const EmptyHint(
              icon: Icons.family_restroom,
              text: 'المساحة العائلية تحتاج حساباً، لأن البيانات المشتركة تُحفظ في السحابة.',
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AccountScreen())),
              child: const Text('إنشاء حساب أو الدخول'),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('المساحة العائلية')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'المساحة العائلية فيها قائمة تسوق مشتركة يراها ويعدّلها أعضاؤها. '
            'حساباتك وعملياتك وديونك ومقتنياتك وسيارتك تبقى في مساحتك الشخصية ولا يراها أحد غيرك. '
            'لكل مساحة عائلية قائمة تسوق مستقلة؛ أنشئ مساحة لكل شخص تريد أن يتسوق بقائمته الخاصة، '
            'وتنقّل بين القوائم من أعلى صفحة المشتريات.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          for (final f in families)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.family_restroom),
                        const SizedBox(width: 8),
                        Expanded(child: Text(f.name, style: theme.textTheme.titleMedium)),
                        IconButton(
                          tooltip: tr('تغيير الاسم'),
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () async {
                            final name = await _ask(context, 'اسم المساحة', 'الاسم', initial: f.name);
                            if (name == null || name.isEmpty || name == f.name || !context.mounted) return;
                            await _run(context, () => context.read<SyncService>().renameFamily(f.id, name));
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text('الأعضاء: ${f.members.map(s.nameOf).join('، ')}'),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      icon: const Icon(Icons.shopping_basket_outlined),
                      label: const Text('انتقل إلى التسوق'),
                      onPressed: () async {
                        await s.selectListSpace(f.id);
                        if (!context.mounted) return;
                        Navigator.of(context).popUntil((r) => r.isFirst);
                        Reminders.tapped.value = 'shop'; // opens the shopping tab
                      },
                    ),
                    if (f.inviteCode != null) ...[
                      const SizedBox(height: 12),
                      Text('رمز الدعوة', style: theme.textTheme.labelMedium),
                      Row(
                        children: [
                          SelectableText(
                            f.inviteCode!,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              letterSpacing: 4,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          IconButton(
                            tooltip: tr('نسخ'),
                            icon: const Icon(Icons.copy),
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: f.inviteCode!));
                              ScaffoldMessenger.of(context)
                                  .showSnackBar(const SnackBar(content: Text('نُسخ رمز الدعوة')));
                            },
                          ),
                        ],
                      ),
                      Text(
                        'أرسله لفرد العائلة: يثبّت التطبيق، ينشئ حسابه، ثم يختار «الانضمام برمز».',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton.icon(
                        icon: const Icon(Icons.exit_to_app),
                        label: const Text('مغادرة'),
                        onPressed: () => _leave(context, f.id, f.name),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          FilledButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('إنشاء مساحة عائلية'),
            onPressed: () => _create(context),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.group_add_outlined),
            label: const Text('الانضمام برمز دعوة'),
            onPressed: () => _join(context),
          ),
        ],
      ),
    );
  }

  Future<String?> _ask(BuildContext context, String title, String label, {String initial = ''}) {
    final c = TextEditingController(text: initial);
    return showFormDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: InputDecoration(labelText: label),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('تم')),
        ],
      ),
    );
  }

  Future<void> _run(BuildContext context, Future<String?> Function() action) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    final err = await action();
    if (!context.mounted) return;
    Navigator.of(context).pop();
    if (err != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
  }

  Future<void> _create(BuildContext context) async {
    final name = await _ask(context, 'مساحة عائلية جديدة', 'الاسم', initial: 'العائلة');
    if (name == null || name.isEmpty || !context.mounted) return;
    await _run(context, () => context.read<SyncService>().createFamily(name));
  }

  Future<void> _join(BuildContext context) async {
    final code = await _ask(context, 'الانضمام لمساحة عائلية', 'رمز الدعوة');
    if (code == null || code.isEmpty || !context.mounted) return;
    await _run(context, () => context.read<SyncService>().joinFamily(code));
  }

  Future<void> _leave(BuildContext context, String id, String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('مغادرة «$name»؟'),
        content: const Text('ستختفي بياناتها من جوالك، وتبقى عند بقية الأعضاء. يمكنك العودة برمز الدعوة.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('مغادرة')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await _run(context, () => context.read<SyncService>().leaveFamily(id));
  }
}
