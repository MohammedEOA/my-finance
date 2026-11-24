import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_finance/ui/input_fixes.dart';

void main() {
  testWidgets('a tap left of an Arabic line that ends with a number puts the cursor after the number', (tester) async {
    final c = TextEditingController(text: 'سارة ونورة 600\nحي الملقا');
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: InputFixes(
            child: Scaffold(body: TextField(controller: c, maxLines: 5)),
          ),
        ),
      ),
    );
    final field = tester.getRect(find.byType(TextField));
    // Focus first, then tap past the left end of the first line.
    await tester.tapAt(field.topRight + const Offset(-20, 20));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tapAt(Offset(field.left + 15, field.top + 20));
    await tester.pump(const Duration(milliseconds: 200));
    expect(c.selection.baseOffset, 'سارة ونورة 600'.length);
    // Delete removes the number's last digit.
    c.value = TextEditingValue(
      text: c.text.replaceRange(c.selection.baseOffset - 1, c.selection.baseOffset, ''),
      selection: TextSelection.collapsed(offset: c.selection.baseOffset - 1),
    );
    expect(c.text.split('\n').first, 'سارة ونورة 60');
  });
}
