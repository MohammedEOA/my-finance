import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:provider/provider.dart';

import '../services/sync.dart';
import '../state/app_state.dart';
import '../state/list_compare.dart';
import 'account_screen.dart';
import 'all_lists_screen.dart';
import 'car_tab.dart';
import 'family_screen.dart';
import 'list_compare_screen.dart';
import 'purchases_organizer.dart';
import 'shop_tab.dart';
import 'space_switcher.dart';
import 'wish_tab.dart';

/// Lets other screens (a tapped notification) switch the purchases tab.
final purchasesTab = ValueNotifier<int?>(null);

/// Purchases: shopping list, wishlist and the car.
class PurchasesScreen extends StatefulWidget {
  final int initialTab;
  const PurchasesScreen({super.key, this.initialTab = 0});

  /// Shopping mode («وضع التسوق»): only the shopping list, for family members.
  static Widget simple() => const _SimpleShop();

  @override
  State<PurchasesScreen> createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends State<PurchasesScreen> with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: 3, vsync: this, initialIndex: widget.initialTab)
    ..addListener(() => setState(() {}));

  @override
  void initState() {
    super.initState();
    purchasesTab.addListener(_jump);
  }

  void _jump() {
    final t = purchasesTab.value;
    if (t == null || !mounted) return;
    _tabs.animateTo(t);
    purchasesTab.value = null;
  }

  @override
  void dispose() {
    purchasesTab.removeListener(_jump);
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
        actions: [if (_tabs.index == 0) const ListSpaceSwitcher(), const SpaceSwitcher()],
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
            Tab(text: tr('المقتنيات')),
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
          if (s.listsToMove > 0 && _tabs.index == 0) const _MoveCard(),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              // Swiping moves between the shopping list and the inventory; these tabs change by tapping.
              physics: const NeverScrollableScrollPhysics(),
              children: const [ShopTab(), WishTab(), CarTab()],
            ),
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

const _compare = '__compare';
const _all = '__all';

/// Picks which family space's shopping list is shown (each has its own list).
class ListSpaceSwitcher extends StatelessWidget {
  const ListSpaceSwitcher({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final lists = s.listSpaces;
    if (lists.length < 2) return const SizedBox.shrink();
    final current = lists.where((x) => x.id == s.listSpaceId).firstOrNull ?? lists.first;
    final others = lists.where((x) => x.id != current.id).toList();
    final diffs = others.isEmpty
        ? 0
        : s.listDiffs(current.id, others.first.id).length + s.listDiffs(others.first.id, current.id).length;
    return PopupMenuButton<String>(
      tooltip: tr('قائمة أي مساحة'),
      onSelected: (v) => switch (v) {
        _compare => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ListCompareScreen())),
        _all => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AllListsScreen())),
        _ => s.selectListSpace(v),
      },
      itemBuilder: (_) => [
        for (final l in lists) CheckedPopupMenuItem(value: l.id, checked: l.id == current.id, child: Text(l.name)),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: _all,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.view_list_outlined),
            title: Text('كل القوائم معاً'),
          ),
        ),
        PopupMenuItem(
          value: _compare,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.compare_arrows),
            title: const Text('مقارنة القوائم ودمجها'),
            trailing: diffs > 0 ? Badge(label: Text('$diffs')) : null,
          ),
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.groups_outlined, size: 20),
            const SizedBox(width: 4),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 110),
              child: Text(current.name, overflow: TextOverflow.ellipsis),
            ),
            const Icon(Icons.arrow_drop_down),
          ],
        ),
      ),
    );
  }
}

/// The whole app in shopping mode: just the family shopping list.
class _SimpleShop extends StatelessWidget {
  const _SimpleShop();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final sync = context.watch<SyncService>();
    void open(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    final hasFamily = s.listSpaces.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: const Text('التسوق'),
        actions: [
          const ListSpaceSwitcher(),
          PopupMenuButton<int>(
            onSelected: (v) async {
              if (v == 0) open(const AccountScreen());
              if (v == 1) open(const FamilyScreen());
              if (v == 2) {
                open(
                  Scaffold(
                    appBar: AppBar(title: const Text('ترتيب التسوق')),
                    body: const ShopOrganizerBody(),
                  ),
                );
              }
              if (v == 3) await s.setSimpleMode(false);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 0, child: Text('حسابي واسمي')),
              PopupMenuItem(value: 1, child: Text('المساحة العائلية')),
              PopupMenuItem(value: 2, child: Text('ترتيب الأقسام والأصناف')),
              PopupMenuItem(value: 3, child: Text('فتح كل خصائص التطبيق')),
            ],
          ),
        ],
      ),
      body: hasFamily
          ? const ShopTab()
          : ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const Icon(Icons.shopping_basket_outlined, size: 64),
                const SizedBox(height: 12),
                const Text(
                  'لتظهر لك قائمة تسوق العائلة:\n'
                  '١. أنشئ حساباً (أو سجّل دخولك).\n'
                  '٢. أدخل رمز الدعوة الذي وصلك.',
                  style: TextStyle(fontSize: 16, height: 1.8),
                ),
                const SizedBox(height: 16),
                if (!sync.signedIn)
                  FilledButton(onPressed: () => open(const AccountScreen()), child: const Text('إنشاء حساب أو الدخول'))
                else
                  FilledButton(onPressed: () => open(const FamilyScreen()), child: const Text('الانضمام برمز الدعوة')),
                const SizedBox(height: 8),
                TextButton(onPressed: () => s.setSimpleMode(false), child: const Text('أو استخدم كل خصائص التطبيق')),
              ],
            ),
    );
  }
}

/// First start on a new phone: the full app, or shopping mode for a family member.
class WelcomeChoice extends StatelessWidget {
  const WelcomeChoice({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final theme = Theme.of(context);
    Widget option(IconData icon, String title, String body, bool simple) => Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => s.setSimpleMode(simple),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Icon(icon, size: 40, color: theme.colorScheme.primary),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleLarge),
                    const SizedBox(height: 4),
                    Text(body),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const SizedBox(height: 24),
            Text('أهلاً بك في مالي', style: theme.textTheme.headlineMedium),
            const SizedBox(height: 8),
            const Text('كيف ستستخدم التطبيق؟ يمكنك التغيير لاحقاً في أي وقت.'),
            const SizedBox(height: 24),
            option(
              Icons.shopping_basket_outlined,
              'وضع التسوق',
              'قائمة تسوق العائلة فقط: علّم ما ينقص البيت واشترِ من القائمة.',
              true,
            ),
            option(
              Icons.account_balance_wallet_outlined,
              'التطبيق الكامل',
              'حساباتك ومصروفاتك وديونك وتقاريرك، مع المشتريات.',
              false,
            ),
          ],
        ),
      ),
    );
  }
}
