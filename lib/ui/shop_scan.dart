import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';

import '../data/models.dart' show dayString;
import '../data/purchases.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'purchases_common.dart';
import 'shop_tab.dart';
import 'widgets.dart';

/// Scans products one after another without leaving the camera.
/// From the inventory one tap puts the product on the list; from the shopping
/// list one tap marks it bought (in the cart). Returns an unknown barcode the
/// owner wants to attach to a product.
class ShopScanScreen extends StatefulWidget {
  final bool inventory;
  const ShopScanScreen({super.key, required this.inventory});

  @override
  State<ShopScanScreen> createState() => _ShopScanScreenState();
}

class _ShopScanScreenState extends State<ShopScanScreen> {
  ShopItem? _item;
  ShopBrand? _brand;
  String? _unknown;
  int _qty = 1;
  String? _lastCode;
  DateTime _lastAt = DateTime(2000);
  final _done = <String>[];
  final _controller = barcodeController();
  final _confirmRead = BarcodeConfirm();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _detect(BarcodeCapture capture) {
    if (_item != null || _unknown != null) return;
    final raw = capture.barcodes.map((b) => b.rawValue).whereType<String>().firstOrNull;
    final code = raw == null ? null : _confirmRead.feed(raw);
    if (code == null) return;
    // The same code stays in front of the camera after it was handled.
    if (code == _lastCode && DateTime.now().difference(_lastAt) < const Duration(seconds: 3)) return;
    _lastCode = code;
    _lastAt = DateTime.now();
    final s = context.read<AppState>();
    final b = s.brandByBarcode(code);
    final item = b == null ? null : s.shopItem(b.itemId);
    setState(() {
      if (item == null) {
        _unknown = code;
      } else {
        _item = item;
        _brand = b;
        _qty = item.wantQty;
      }
    });
  }

  void _clear() => setState(() {
    _item = null;
    _brand = null;
    _unknown = null;
    _lastAt = DateTime.now();
  });

  Future<void> _confirm() async {
    final s = context.read<AppState>();
    final i = s.shopItem(_item!.id) ?? _item!;
    await s.saveShopItem(
      i.copyWith(
        needed: true,
        needQty: _qty,
        brandId: _brand?.id,
        inCart: widget.inventory ? (i.needed && i.inCart) : true,
      ),
    );
    _done.add(i.name);
    _clear();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.inventory ? 'مسح وإضافة للقائمة' : 'مسح وتعليم المشترى'),
        actions: [
          if (_done.isNotEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text('${widget.inventory ? 'أُضيف' : 'في السلة'} ${_done.length}'),
              ),
            ),
        ],
      ),
      body: Stack(
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _detect,
            errorBuilder: (context, error) => const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'تعذّر فتح الكاميرا. تأكد من السماح للتطبيق باستخدامها.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ),
          ),
          Center(
            child: Container(
              width: 260,
              height: 160,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white, width: 2),
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          if (_done.isNotEmpty && _item == null && _unknown == null)
            Positioned(
              left: 16,
              right: 16,
              bottom: 24,
              child: Card(
                child: ListTile(
                  leading: const Icon(Icons.check_circle, color: incomeColor),
                  title: Text('«${_done.last}» ${widget.inventory ? 'في القائمة' : 'في السلة'}'),
                  subtitle: const Text('امسح المنتج التالي'),
                ),
              ),
            ),
          if (_item != null || _unknown != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Material(
                elevation: 8,
                color: theme.colorScheme.surface,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: _unknown != null ? _unknownPanel(theme) : _itemPanel(theme),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _itemPanel(ThemeData theme) {
    final i = _item!;
    final b = _brand;
    final label = widget.inventory ? (i.needed ? 'تحديث في القائمة' : 'أضف للقائمة') : 'تم الشراء';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(i.name, style: theme.textTheme.titleLarge),
        if (b != null)
          Text(
            [b.brand, b.size, if (b.price != null) formatMoney(b.price!)].where((x) => x.isNotEmpty).join(' · '),
            style: theme.textTheme.bodyMedium,
          ),
        if (widget.inventory && i.needed) Text('موجود في القائمة من قبل', style: theme.textTheme.bodySmall),
        const SizedBox(height: 12),
        Row(
          children: [
            Text('الكمية${i.qty.isEmpty ? '' : ' (${i.qty})'}'),
            const Spacer(),
            QtyStepper(value: _qty, onChanged: (v) => setState(() => _qty = v)),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            TextButton(onPressed: _clear, child: const Text('تخطي')),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                onPressed: _confirm,
                icon: Icon(widget.inventory ? Icons.add_shopping_cart : Icons.done),
                label: Text(label),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _unknownPanel(ThemeData theme) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('باركود غير مسجّل', style: theme.textTheme.titleLarge),
      Text('اربطه بصنف موجود أو جديد ليُعرف في المرة القادمة.', style: theme.textTheme.bodySmall),
      const SizedBox(height: 12),
      Row(
        children: [
          TextButton(onPressed: _clear, child: const Text('تخطي')),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton(onPressed: () => Navigator.pop(context, _unknown), child: const Text('ربطه بصنف')),
          ),
        ],
      ),
    ],
  );
}

/// Everything bought on finished trips: what, which brand, how many and when.
class ShopHistoryScreen extends StatelessWidget {
  const ShopHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final byDay = <String, List<ShopPurchase>>{};
    for (final p in s.shopHistory) {
      byDay.putIfAbsent(dayString(p.date), () => []).add(p);
    }
    return Scaffold(
      appBar: AppBar(title: const Text('سجل المشتريات')),
      body: byDay.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'لا يوجد سجل بعد.\nعند الضغط على «تم الشراء» تُحفظ هنا الأصناف التي في السلة مع الماركة والكمية والتاريخ.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                for (final e in byDay.entries) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                    child: Row(
                      children: [
                        Expanded(child: Text(formatShortDate(e.value.first.date), style: theme.textTheme.titleSmall)),
                        Text(
                          '${e.value.length} صنف'
                          '${_total(e.value) > 0 ? ' · تقريباً ${formatMoney(_total(e.value))}' : ''}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  for (final p in e.value)
                    ListTile(
                      dense: true,
                      title: Text(p.name),
                      subtitle: Text(
                        [
                          if (p.brand.isNotEmpty) p.brand,
                          'الكمية ${p.qty}${p.unit.isEmpty ? '' : ' ${p.unit}'}',
                          if (p.boughtBy.isNotEmpty && p.boughtBy != s.me) 'اشتراه ${s.nameOf(p.boughtBy)}',
                        ].join(' · '),
                      ),
                      trailing: p.price == null ? null : Text(formatMoney(p.price! * p.qty)),
                    ),
                ],
              ],
            ),
    );
  }

  static int _total(List<ShopPurchase> l) => l.fold(0, (s, p) => s + (p.price ?? 0) * p.qty);
}

/// «سجل التغييرات»: who deleted or changed a product or a brand of the
/// shopping list and when, with a button to bring the old one back.
class ShopChangesScreen extends StatelessWidget {
  const ShopChangesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final list = s.shopChanges;
    return Scaffold(
      appBar: AppBar(title: const Text('سجل التغييرات')),
      body: list.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'لا توجد تغييرات بعد.\nهنا يظهر من حذف صنفاً أو ماركة أو عدّلهما ومتى، ويمكن استرجاعهما.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.only(bottom: 32),
              itemCount: list.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, k) {
                final c = list[k];
                final verb = switch (c.kind) {
                  'del-item' => 'حذف الصنف',
                  'del-brand' => 'حذف الماركة',
                  'edit-item' => 'عدّل الصنف',
                  _ => 'عدّل الماركة',
                };
                return ListTile(
                  leading: Icon(
                    c.deleted ? Icons.delete_outline : Icons.edit_outlined,
                    color: c.deleted ? expenseColor : theme.colorScheme.primary,
                  ),
                  title: Text('$verb «${c.name}»'),
                  subtitle: Text(
                    [
                      if (c.what.isNotEmpty) c.what,
                      '${c.by.isEmpty ? '' : '${s.nameOf(c.by)} · '}${formatShortDate(c.at)} ${formatTime(c.at)}',
                      if (c.restored) 'استُرجع${c.restoredBy.isEmpty ? '' : ' بواسطة ${s.nameOf(c.restoredBy)}'}',
                    ].join('\n'),
                  ),
                  isThreeLine: c.what.isNotEmpty || c.restored,
                  trailing: c.restored
                      ? const Icon(Icons.check, color: incomeColor)
                      : TextButton(
                          onPressed: () async {
                            final ok = await s.restoreShopChange(c);
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  ok
                                      ? (c.deleted ? 'رجع «${c.name}»' : 'رجع «${c.name}» كما كان')
                                      : 'الصنف نفسه محذوف، استرجعه أولاً',
                                ),
                              ),
                            );
                          },
                          child: const Text('استرجاع'),
                        ),
                );
              },
            ),
    );
  }
}
