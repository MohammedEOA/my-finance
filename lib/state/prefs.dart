import 'package:flutter/material.dart' show ThemeMode, ValueNotifier;

import '../util/format.dart';
import 'app_state.dart';

/// Accounts that see «العمل الحر» (see [Prefs.showFreelance]).
const freelanceOwners = {'mohammedeoa'};

/// A screen that can sit in the bottom bar.
/// Asks the main screen to show a tab (its own tab when in the bar, otherwise as a page).
final openTab = ValueNotifier<NavTab?>(null);

enum NavTab {
  txns('العمليات'),
  debts('الديون'),
  purchases('المشتريات'),
  freelance('العمل الحر'),
  reports('التقارير');

  final String label;
  const NavTab(this.label);
}

/// A block of the home screen that can be moved or hidden.
enum HomeCard {
  bank('رسائل البنك بانتظار التسجيل'),
  balance('الرصيد وملخص الشهر'),
  outlook('ما يتبقى بعد السداد'),
  forecast('توقع نهاية الشهر'),
  quick('عمليات سريعة'),
  alerts('تنبيهات الصرف'),
  accounts('الحسابات'),
  debts('الديون'),
  bills('الفواتير المستحقة'),
  requests('طلبات العائلة'),
  car('صيانة السيارة'),
  budgets('الميزانيات'),
  goals('أهداف الادخار'),
  recent('آخر العمليات');

  final String label;
  const HomeCard(this.label);
}

/// Choices kept on this phone only.
extension Prefs on AppState {
  ThemeMode get themeMode => switch (prefs['theme']) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  Future<void> setThemeMode(ThemeMode m) => setPref('theme', m == ThemeMode.system ? null : m.name);

  bool get hideAmounts => prefs['hide_amounts'] == '1';

  Future<void> setHideAmounts(bool v) async {
    amountsHidden = v;
    await setPref('hide_amounts', v ? '1' : null);
    await onWidgetPrivacyChanged?.call(this);
  }

  /// Blocks screenshots and hides the app in the recent-apps list.
  bool get secureScreen => prefs['secure'] == '1';
  Future<void> setSecureScreen(bool v) => setPref('secure', v ? '1' : null);

  /// The screens between «الرئيسية» and «المزيد» in the bottom bar.
  List<NavTab> get navTabs {
    final raw = prefs['tabs'];
    final List<NavTab> out;
    if (raw == null) {
      out = const [NavTab.txns, NavTab.purchases, NavTab.freelance, NavTab.debts];
    } else {
      out = <NavTab>[for (final k in raw.split(',')) ?NavTab.values.where((t) => t.name == k).firstOrNull];
    }
    final shown = showFreelance ? out : out.where((t) => t != NavTab.freelance).toList();
    return shown.isEmpty ? const [NavTab.txns] : shown;
  }

  /// The screens this person may open (freelance only for its owner).
  List<NavTab> get allowedTabs => [
    for (final t in NavTab.values)
      if (t != NavTab.freelance || showFreelance) t,
  ];

  /// The freelance section (with its trips) is Mohamed's alone: other family
  /// members never see it, even empty, though they run the same app. It shows
  /// for the owner's account, and stays on a phone that already has it.
  bool get showFreelance => prefs['freelance'] == '1' || freelanceOwners.contains(me.trim().toLowerCase());

  /// Once per phone: freelance records already here keep the section shown.
  Future<void> keepFreelanceIfUsed({bool hasTrips = false}) async {
    if (prefs['freelance'] == '1') return;
    final used =
        hasTrips || allTxns.any((t) => t.id.startsWith('fl-') || t.id.contains('-fl-') || t.id.contains('-fl2-'));
    if (used || freelanceOwners.contains(me.trim().toLowerCase())) await setPref('freelance', '1');
  }

  /// Once (asked on 2026-11-19): debts take the place of freelance, freelance
  /// the place of purchases, and purchases go to the middle (debts' old place).
  Future<void> moveTabsOnce() async {
    if (prefs['tabs_v2'] == '1') return;
    final raw = prefs['tabs'];
    if (raw != null) {
      final list = navTabs.toList();
      final d = list.indexOf(NavTab.debts), p = list.indexOf(NavTab.purchases), f = list.indexOf(NavTab.freelance);
      if (d >= 0 && p >= 0 && f >= 0) {
        list[d] = NavTab.purchases;
        list[p] = NavTab.freelance;
        list[f] = NavTab.debts;
        await setNavTabs(list);
      }
    }
    await setPref('tabs_v2', '1');
  }

  Future<void> setNavTabs(List<NavTab> tabs) => setPref('tabs', tabs.map((t) => t.name).join(','));

  /// Home blocks in the owner's order (new kinds are added at their usual place).
  List<HomeCard> get homeOrder {
    final saved = <HomeCard>[
      for (final k in (prefs['home_order'] ?? '').split(',')) ?HomeCard.values.where((c) => c.name == k).firstOrNull,
    ];
    final out = [...saved];
    for (final c in HomeCard.values) {
      if (out.contains(c)) continue;
      final at = HomeCard.values.indexOf(c);
      final before = HomeCard.values.take(at).toList().reversed.where(out.contains).firstOrNull;
      out.insert(before == null ? 0 : out.indexOf(before) + 1, c);
    }
    return out;
  }

  Set<HomeCard> get homeHidden => {
    for (final k in (prefs['home_hidden'] ?? '').split(',')) ?HomeCard.values.where((c) => c.name == k).firstOrNull,
  };

  Future<void> setHomeOrder(List<HomeCard> order) => setPref('home_order', order.map((c) => c.name).join(','));
  Future<void> setHomeHidden(Set<HomeCard> hidden) =>
      setPref('home_hidden', hidden.isEmpty ? null : hidden.map((c) => c.name).join(','));
}
