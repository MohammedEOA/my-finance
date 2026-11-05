import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'pickers.dart';
import 'widgets.dart';

class CategoriesScreen extends StatelessWidget {
  const CategoriesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Builder(
        builder: (context) {
          return Scaffold(
            appBar: AppBar(
              title: const Text('التصنيفات'),
              bottom: const TabBar(
                tabs: [
                  Tab(text: 'المصروف'),
                  Tab(text: 'الدخل'),
                ],
              ),
            ),
            floatingActionButton: FloatingActionButton.extended(
              onPressed: () {
                final kind = DefaultTabController.of(context).index == 0 ? TxnKind.expense : TxnKind.income;
                _edit(context, null, kind);
              },
              icon: const Icon(Icons.add),
              label: const Text('تصنيف جديد'),
            ),
            body: const TabBarView(
              children: [
                _CategoryList(kind: TxnKind.expense),
                _CategoryList(kind: TxnKind.income),
              ],
            ),
          );
        },
      ),
    );
  }
}

void _edit(BuildContext context, Category? c, TxnKind kind) => showModalBottomSheet(
  context: context,
  isScrollControlled: true,
  builder: (_) => _CategoryForm(existing: c, kind: kind),
);

class _CategoryList extends StatelessWidget {
  final TxnKind kind;
  const _CategoryList({required this.kind});

  @override
  Widget build(BuildContext context) {
    final cats = context.watch<AppState>().categoriesOf(kind);
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        for (final c in cats)
          ListTile(
            leading: CategoryAvatar(icon: c.icon, color: c.color),
            title: Text(c.name),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => _edit(context, c, kind),
          ),
      ],
    );
  }
}

class _CategoryForm extends StatefulWidget {
  final Category? existing;
  final TxnKind kind;
  const _CategoryForm({this.existing, required this.kind});

  @override
  State<_CategoryForm> createState() => _CategoryFormState();
}

class _CategoryFormState extends State<_CategoryForm> {
  late final _name = TextEditingController(text: widget.existing?.name);
  late String _icon = widget.existing?.icon ?? (widget.kind == TxnKind.income ? 'other_in' : 'other_out');
  late int _color = widget.existing?.color ?? appColors[2];

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    await context.read<AppState>().saveCategory(
      Category(id: widget.existing?.id ?? newId(), name: name, kind: widget.kind, icon: _icon, color: _color),
    );
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('حذف التصنيف؟'),
        content: const Text('العمليات المسجلة عليه ستبقى وتظهر كـ «غير مصنف».'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await context.read<AppState>().deleteCategory(widget.existing!.id);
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
            Text(
              widget.existing == null ? 'تصنيف جديد' : 'تعديل التصنيف',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'الاسم'),
            ),
            const SizedBox(height: 12),
            ColorPicker(value: _color, onChanged: (c) => setState(() => _color = c)),
            const SizedBox(height: 12),
            IconPicker(value: _icon, color: _color, onChanged: (i) => setState(() => _icon = i)),
            const SizedBox(height: 16),
            Row(
              children: [
                if (widget.existing != null)
                  TextButton.icon(onPressed: _delete, icon: const Icon(Icons.delete_outline), label: const Text('حذف')),
                const Spacer(),
                FilledButton(onPressed: _save, child: const Text('حفظ')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
