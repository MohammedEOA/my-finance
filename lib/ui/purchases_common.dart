import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'widgets.dart';

/// What the "record as expense" sheet returns. [amount] is 0 when left empty.
class ExpenseInput {
  final int amount;
  final String? accountId;
  final String? categoryId;
  final DateTime date;
  final String note;

  /// Sent by bank transfer: record the bank's fee too.
  final bool fee;
  const ExpenseInput(this.amount, this.accountId, this.categoryId, this.date, this.note, {this.fee = false});
}

/// Asks for one expense (amount, account, category, date). With [optional]
/// the amount can be left empty to only mark the thing as done.
Future<ExpenseInput?> askExpense(
  BuildContext context, {
  required String title,
  int? amount,
  String? categoryId,
  bool showCategory = true,
  bool optional = false,
  String? help,
  String? note,
  bool askFee = false,
}) => showModalBottomSheet<ExpenseInput>(
  context: context,
  isScrollControlled: true,
  builder: (_) => _ExpenseSheet(
    title: title,
    amount: amount,
    categoryId: categoryId,
    showCategory: showCategory,
    optional: optional,
    help: help,
    note: note,
    askFee: askFee,
  ),
);

class _ExpenseSheet extends StatefulWidget {
  final String title;
  final int? amount;
  final String? categoryId;
  final bool showCategory;
  final bool optional;
  final String? help;
  final String? note;
  const _ExpenseSheet({
    required this.title,
    this.amount,
    this.categoryId,
    required this.showCategory,
    required this.optional,
    this.help,
    this.note,
    this.askFee = false,
  });

  /// Offer «بتحويل بنكي» when the account is not cash.
  final bool askFee;

  @override
  State<_ExpenseSheet> createState() => _ExpenseSheetState();
}

class _ExpenseSheetState extends State<_ExpenseSheet> {
  late final _amount = TextEditingController(
    text: widget.amount == null || widget.amount == 0 ? '' : formatMoney(widget.amount!, withCurrency: false),
  );
  late final _note = TextEditingController(text: widget.note ?? '');
  String? _accountId;
  String? _categoryId;
  DateTime _date = DateTime.now();
  String? _error;
  bool _fee = false;

  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>();
    final cats = s.categoriesOf(TxnKind.expense);
    _categoryId = cats.any((c) => c.id == widget.categoryId) ? widget.categoryId : cats.firstOrNull?.id;
  }

  void _done() {
    final text = _amount.text.trim();
    final v = text.isEmpty ? 0 : parseMoney(text);
    if (v == null || (v == 0 && !widget.optional)) {
      setState(() => _error = 'اكتب المبلغ');
      return;
    }
    if (v > 0 && _accountId == null) {
      setState(() => _error = 'اختر الحساب');
      return;
    }
    final withFee = widget.askFee && _fee && context.read<AppState>().sendFeeFor(_accountId, 1) != null;
    Navigator.pop(context, ExpenseInput(v, _accountId, _categoryId, _date, _note.text.trim(), fee: withFee));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
            if (widget.help != null) ...[
              const SizedBox(height: 4),
              Text(widget.help!, style: Theme.of(context).textTheme.bodySmall),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _amount,
              onTap: () => cursorToEnd(_amount),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: widget.optional ? 'المبلغ (اتركه فارغاً إن لم تُرد تسجيله)' : 'المبلغ الإجمالي',
                suffixText: 'ر.س',
              ),
              onChanged: widget.askFee ? (_) => setState(() {}) : null,
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _accountId,
              decoration: const InputDecoration(labelText: 'من حساب'),
              items: [for (final a in s.activeAccounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
              onChanged: (v) => setState(() => _accountId = v),
            ),
            if (widget.showCategory) ...[
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _categoryId,
                decoration: const InputDecoration(labelText: 'التصنيف'),
                items: [
                  for (final c in s.categoriesOf(TxnKind.expense)) DropdownMenuItem(value: c.id, child: Text(c.name)),
                ],
                onChanged: (v) => setState(() => _categoryId = v),
              ),
            ],
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event),
              title: Text(formatShortDate(_date)),
              onTap: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: _date,
                  firstDate: DateTime(2000),
                  lastDate: DateTime.now().add(const Duration(days: 365)),
                );
                if (d != null) setState(() => _date = d);
              },
            ),
            TextField(
              controller: _note,
              decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)'),
            ),
            if (widget.askFee && s.sendFeeFor(_accountId, 1) != null) ...[
              const SizedBox(height: 8),
              FeeChip(
                fee: s.sendFeeFor(_accountId, parseMoney(_amount.text) ?? 0),
                selected: _fee,
                onChanged: (v) => setState(() => _fee = v),
              ),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _done, child: const Text('حفظ')),
          ],
        ),
      ),
    );
  }
}

/// Camera set up for product barcodes only (fewer wrong reads).
MobileScannerController barcodeController() => MobileScannerController(
  formats: const [
    BarcodeFormat.ean13,
    BarcodeFormat.ean8,
    BarcodeFormat.upcA,
    BarcodeFormat.upcE,
    BarcodeFormat.code128,
  ],
);

/// True when the last digit of an EAN/UPC barcode matches the others.
bool barcodeChecksumOk(String code) {
  if (!RegExp(r'^\d+$').hasMatch(code) || ![8, 12, 13].contains(code.length)) return true;
  final digits = code.split('').map(int.parse).toList();
  final check = digits.removeLast();
  var sum = 0;
  for (var k = 0; k < digits.length; k++) {
    // Weights 3,1,3,1… counted from the digit next to the check digit.
    sum += digits[digits.length - 1 - k] * (k.isEven ? 3 : 1);
  }
  return (10 - sum % 10) % 10 == check;
}

/// Accepts a code only after it was read the same way several times in a row,
/// so a single blurry, wrong read is ignored.
class BarcodeConfirm {
  String? _last;
  int _count = 0;

  String? feed(String code) {
    code = code.trim();
    if (code.isEmpty || !barcodeChecksumOk(code)) {
      _last = null;
      _count = 0;
      return null;
    }
    _count = code == _last ? _count + 1 : 1;
    _last = code;
    final needed = RegExp(r'^\d{8}$|^\d{12,13}$').hasMatch(code) ? 2 : 3;
    if (_count < needed) return null;
    _last = null;
    _count = 0;
    return code;
  }
}

/// Opens the camera and returns the first barcode read.
Future<String?> scanBarcode(BuildContext context) =>
    Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const _ScannerPage()));

class _ScannerPage extends StatefulWidget {
  const _ScannerPage();

  @override
  State<_ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<_ScannerPage> {
  bool _done = false;
  final _controller = barcodeController();
  final _confirm = BarcodeConfirm();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('امسح الباركود')),
      body: Stack(
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: (capture) {
              final raw = capture.barcodes.map((b) => b.rawValue).whereType<String>().firstOrNull;
              final code = raw == null ? null : _confirm.feed(raw);
              if (code == null || _done) return;
              _done = true;
              Navigator.pop(context, code);
            },
            errorBuilder: (context, error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'تعذّر فتح الكاميرا. تأكد من السماح للتطبيق باستخدامها.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white),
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
        ],
      ),
    );
  }
}

/// Five tappable stars.
class StarRating extends StatelessWidget {
  final int value;
  final ValueChanged<int>? onChanged;
  final double size;
  const StarRating({super.key, required this.value, this.onChanged, this.size = 18});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 1; i <= 5; i++)
        GestureDetector(
          onTap: onChanged == null ? null : () => onChanged!(value == i ? 0 : i),
          child: Padding(
            padding: EdgeInsets.all(onChanged == null ? 0 : 4),
            child: Icon(i <= value ? Icons.star : Icons.star_border, size: size, color: Colors.amber.shade700),
          ),
        ),
    ],
  );
}

/// A text field with suggestions taken from existing values (sections, stores…).
final _linked = Expando<bool>();

class SuggestField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final Iterable<String> options;
  const SuggestField({super.key, required this.controller, required this.label, required this.options});

  @override
  Widget build(BuildContext context) {
    final all = options.where((o) => o.isNotEmpty).toSet().toList()..sort();
    return Autocomplete<String>(
      initialValue: controller.value,
      optionsBuilder: (v) => v.text.isEmpty ? all : all.where((o) => matchesAr(o, v.text)),
      onSelected: (v) => controller.text = v,
      fieldViewBuilder: (context, c, focus, submit) {
        if (_linked[c] == null) {
          _linked[c] = true;
          c.addListener(() => controller.text = c.text);
        }
        return TextField(
          controller: c,
          focusNode: focus,
          decoration: InputDecoration(labelText: label),
        );
      },
    );
  }
}

/// Number with thousands separators (for kilometres).
String formatKm(int km) => '${formatMoney(km * 100, withCurrency: false)} كم';
