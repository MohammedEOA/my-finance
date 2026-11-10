import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import 'car_tab.dart';
import 'shop_tab.dart';
import 'space_switcher.dart';
import 'wish_tab.dart';

/// Purchases: shopping list, wishlist and the car.
class PurchasesScreen extends StatefulWidget {
  final int initialTab;
  const PurchasesScreen({super.key, this.initialTab = 0});

  @override
  State<PurchasesScreen> createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends State<PurchasesScreen> with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: 3, vsync: this, initialIndex: widget.initialTab)
    ..addListener(() => setState(() {}));

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    final s = context.read<AppState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('استيراد قوائمي'),
        content: Text('ستُضاف القوائم إلى مساحة «${s.currentSpace.name}». الأصناف الموجودة بنفس الاسم لا تتكرر.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('استيراد')),
        ],
      ),
    );
    if (ok != true) return;
    final seed = jsonDecode(await rootBundle.loadString('assets/seed/purchases.json')) as Map<String, dynamic>;
    final n = await s.importPurchases(seed);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('أُضيف $n عنصر')));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final alerts = s.carAlerts.length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('المشتريات'),
        actions: [
          PopupMenuButton<int>(
            onSelected: (_) => _import(),
            itemBuilder: (_) => const [PopupMenuItem(value: 0, child: Text('استيراد قوائمي من الإكسل'))],
          ),
          const SpaceSwitcher(),
        ],
        bottom: TabBar(
          controller: _tabs,
          tabs: [
            Tab(
              child: Badge(
                isLabelVisible: s.shoppingList.isNotEmpty,
                label: Text('${s.shoppingList.length}'),
                child: const Text('التسوق'),
              ),
            ),
            const Tab(text: 'المقتنيات'),
            Tab(
              child: Badge(isLabelVisible: alerts > 0, label: Text('$alerts'), child: const Text('السيارة')),
            ),
          ],
        ),
      ),
      // The shopping tab has its own add button (the bottom bar sits where this one would).
      floatingActionButton: _tabs.index == 0
          ? null
          : FloatingActionButton(
              heroTag: 'add-purchase',
              tooltip: _tabs.index == 1 ? 'غرض جديد' : 'صيانة أو إصلاح',
              onPressed: () => _tabs.index == 1 ? editWish(context, null) : carAddMenu(context),
              child: const Icon(Icons.add),
            ),
      body: TabBarView(
        controller: _tabs,
        children: [
          ShopTab(onImport: _import),
          WishTab(onImport: _import),
          CarTab(onImport: _import),
        ],
      ),
    );
  }
}
