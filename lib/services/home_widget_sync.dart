import 'package:home_widget/home_widget.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../util/format.dart';

/// Pushes the numbers shown by the Android home-screen widget.
class HomeWidgetSync {
  static const _provider = 'com.mohammedeoa.my_finance.BalanceWidgetProvider';
  String _last = '';

  Future<void> update(AppState s) async {
    final month = s.txnsInMonth(DateTime.now());
    final space = s.currentSpace.name;
    final balance = formatMoney(s.totalBalance, mask: false);
    final spent = 'مصروف ${formatMonth(DateTime.now())}: ${formatMoney(s.sumOf(month, TxnKind.expense), mask: false)}';
    final key = '$space|$balance|$spent';
    if (key == _last) return;
    _last = key;
    await HomeWidget.saveWidgetData<String>('space', space);
    await HomeWidget.saveWidgetData<String>('balance', balance);
    await HomeWidget.saveWidgetData<String>('month', spent);
    await HomeWidget.updateWidget(qualifiedAndroidName: _provider);
  }
}
