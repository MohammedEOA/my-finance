import 'package:flutter/material.dart';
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

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final alerts = s.carAlerts.length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('المشتريات'),
        actions: [
          IconButton(
            tooltip: 'ترتيب وتعديل',
            icon: const Icon(Icons.swap_vert),
            onPressed: () => switch (_tabs.index) {
              0 => openShopOrganizer(context),
              1 => openWishOrganizer(context),
              _ => openCarOrganizer(context),
            },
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
      body: Column(
        children: [
          if (s.listsToMove > 0 && _tabs.index < 2) const _MoveCard(),
          Expanded(
            child: TabBarView(controller: _tabs, children: const [ShopTab(), WishTab(), CarTab()]),
          ),
        ],
      ),
    );
  }
}

/// Offers to move lists made before the family space existed into it.
class _MoveCard extends StatelessWidget {
  const _MoveCard();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final family = s.spaces.where((x) => x.isFamily).first.name;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      color: Theme.of(context).colorScheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'عندك ${s.listsToMove} صنف في مساحتك الشخصية. انقلها إلى «$family» لتظهر للعائلة '
              'ويستطيعوا الطلب منها. حساباتك ومصروفاتك لا تنتقل.',
            ),
            const SizedBox(height: 8),
            FilledButton(onPressed: () => s.moveListsToShared(), child: const Text('نقل القوائم')),
          ],
        ),
      ),
    );
  }
}
