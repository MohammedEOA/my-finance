import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../state/prefs.dart';

/// Order and visibility of the home screen's blocks.
class HomeLayoutScreen extends StatelessWidget {
  const HomeLayoutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final order = s.homeOrder;
    final hidden = s.homeHidden;
    return Scaffold(
      appBar: AppBar(
        title: const Text('ترتيب الصفحة الرئيسية'),
        actions: [
          TextButton(
            onPressed: () async {
              await s.setPref('home_order', null);
              await s.setHomeHidden({});
            },
            child: const Text('الافتراضي'),
          ),
        ],
      ),
      body: ReorderableListView(
        padding: const EdgeInsets.only(bottom: 32),
        header: const Padding(
          padding: EdgeInsets.all(16),
          child: Text('اسحب من ≡ لتغيير الترتيب، وأطفئ ما لا تريد رؤيته. البطاقة تظهر فقط حين يكون فيها ما يُعرض.'),
        ),
        onReorderItem: (from, to) {
          final list = [...order];
          final item = list.removeAt(from);
          list.insert(to, item);
          s.setHomeOrder(list);
        },
        children: [
          for (final c in order)
            SwitchListTile(
              key: ValueKey(c),
              secondary: ReorderableDragStartListener(index: order.indexOf(c), child: const Icon(Icons.drag_handle)),
              title: Text(c.label),
              value: !hidden.contains(c),
              onChanged: (v) => s.setHomeHidden(v ? ({...hidden}..remove(c)) : {...hidden, c}),
            ),
        ],
      ),
    );
  }
}

/// Which screens sit in the bottom bar, and in what order.
class TabsScreen extends StatelessWidget {
  const TabsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final chosen = s.navTabs;
    final rest = s.allowedTabs.where((t) => !chosen.contains(t)).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('تبويبات الشريط السفلي')),
      body: ReorderableListView(
        padding: const EdgeInsets.only(bottom: 32),
        buildDefaultDragHandles: false,
        header: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            '«الرئيسية» و«المزيد» ثابتتان. اختر بينهما من تبويب إلى أربعة؛ ثلاثة تجعل الأزرار أوضح. '
            'ما لا تختاره يبقى في «المزيد».\nالمختار الآن: ${chosen.length}',
          ),
        ),
        onReorderItem: (from, to) {
          if (from >= chosen.length) return;
          final list = [...chosen];
          final item = list.removeAt(from);
          list.insert(to.clamp(0, list.length), item);
          s.setNavTabs(list);
        },
        children: [
          for (final t in [...chosen, ...rest])
            SwitchListTile(
              key: ValueKey(t),
              secondary: chosen.contains(t)
                  ? ReorderableDragStartListener(index: chosen.indexOf(t), child: const Icon(Icons.drag_handle))
                  : const Icon(Icons.remove, color: Colors.transparent),
              title: Text(t.label),
              value: chosen.contains(t),
              onChanged: (v) {
                if (v && chosen.length >= 4) {
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(const SnackBar(content: Text('أربعة تبويبات كحد أقصى. أطفئ واحداً أولاً.')));
                  return;
                }
                if (!v && chosen.length <= 1) return;
                s.setNavTabs(v ? [...chosen, t] : ([...chosen]..remove(t)));
              },
            ),
        ],
      ),
    );
  }
}
