import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'pickers.dart';
import 'purchases_organizer.dart';
import 'widgets.dart';
import 'unsaved_guard.dart';

class CategoriesScreen extends StatelessWidget {
  const CategoriesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 5,
      child: Builder(
        builder: (context) {
          final tabs = DefaultTabController.of(context);
          return AnimatedBuilder(
            animation: tabs,
            builder: (context, _) => Scaffold(
              appBar: AppBar(
                title: const Text('التصنيفات والترتيب'),
                bottom: TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: [
                    Tab(text: tr('المصروف')),
                    Tab(text: tr('الدخل')),
                    Tab(text: tr('التسوق')),
                    Tab(text: tr('المقتنيات')),
                    Tab(text: tr('السيارة')),
                  ],
                ),
              ),
              floatingActionButton: tabs.index > 1
                  ? null
                  : FloatingActionButton.extended(
                      onPressed: () => _edit(context, null, tabs.index == 0 ? TxnKind.expense : TxnKind.income),
                      icon: const Icon(Icons.add),
                      label: const Text('تصنيف جديد'),
                    ),
              body: const TabBarView(
                children: [
                  _CategoryList(kind: TxnKind.expense),
                  _CategoryList(kind: TxnKind.income),
                  ShopOrganizerBody(),
                  WishOrganizerBody(),
                  CarOrganizerBody(),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

void _edit(BuildContext context, Category? c, TxnKind kind) => showFormSheet(
  context: context,
  isScrollControlled: true,
  builder: (_) => _CategoryForm(existing: c, kind: kind),
);

class _CategoryList extends StatelessWidget {
  final TxnKind kind;
  const _CategoryList({required this.kind});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final cats = s.categoriesOf(kind);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            'اسحب التصنيف من المقبض ⠿ لترتيبه. اضغط عليه لتعديله.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        Expanded(
          child: ReorderableListView(
            buildDefaultDragHandles: false,
            padding: const EdgeInsets.only(bottom: 96),
            onReorderItem: (from, to) {
              final ids = [for (final c in cats) c.id];
              ids.insert(to, ids.removeAt(from));
              s.reorderCategories(ids);
            },
            children: [
              for (var k = 0; k < cats.length; k++)
                ListTile(
                  key: ValueKey(cats[k].id),
                  leading: CategoryAvatar(icon: cats[k].icon, color: cats[k].color),
                  title: Text(cats[k].name),
                  onTap: () => _edit(context, cats[k], kind),
                  trailing: ReorderableDragStartListener(index: k, child: const Icon(Icons.drag_indicator)),
                ),
            ],
          ),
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
