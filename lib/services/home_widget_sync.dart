import 'package:home_widget/home_widget.dart';

import '../state/app_state.dart';
import '../state/prefs.dart';
import '../util/format.dart';

/// Pushes the numbers shown by the Android home-screen widget.
class HomeWidgetSync {
  static const _provider = 'com.mohammedeoa.my_finance.BalanceWidgetProvider';
  String _last = '';
  Future<void> _pending = Future.value();

  Future<void> update(AppState s) {
    final operation = _pending.then((_) => _write(s));
    _pending = operation.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return operation;
  }

  Future<void> _write(AppState s) async {
    final space = s.lockEnabled ? 'مالي' : s.currentSpace.name;
    final balance = s.lockEnabled || s.hideAmounts ? '••••' : formatMoney(s.totalBalance, mask: false);
    final key = '$space|$balance';
    if (key == _last) return;
    await HomeWidget.saveWidgetData<String>('space', space);
    await HomeWidget.saveWidgetData<String>('balance', balance);
    await HomeWidget.updateWidget(qualifiedAndroidName: _provider);
    _last = key;
  }
}
