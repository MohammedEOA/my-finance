import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_finance/ui/unsaved_guard.dart';

void main() {
  Future<BuildContext> app(WidgetTester t) async {
    late BuildContext ctx;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) {
              ctx = c;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );
    return ctx;
  }

  Widget form(BuildContext c, {String start = ''}) => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          key: const Key('f'),
          controller: TextEditingController(text: start),
        ),
        const NotUnsaved(child: TextField(key: Key('search'))),
        FilledButton(onPressed: () => Navigator.pop(c, 'saved'), child: const Text('حفظ')),
      ],
    ),
  );

  testWidgets('a sheet with typed text asks before closing by tap outside or back, and is not dragged away', (t) async {
    final ctx = await app(t);
    String? result;
    showFormSheet<String>(
      context: ctx,
      builder: (c) => form(c, start: 'old'),
    ).then((v) => result = v);
    await t.pumpAndSettle();

    // Nothing changed: a tap outside closes it.
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('f')), findsNothing);

    showFormSheet<String>(
      context: ctx,
      builder: (c) => form(c, start: 'old'),
    ).then((v) => result = v);
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('f')), 'new');
    for (final close in <Future<void> Function()>[
      () => t.tapAt(const Offset(10, 10)),
      () => t.binding.handlePopRoute(),
    ]) {
      await close();
      await t.pumpAndSettle();
      expect(find.text('لم تحفظ ما أدخلته'), findsOneWidget);
      await t.tap(find.text('متابعة الإدخال'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('f')), findsOneWidget, reason: 'still open');
    }

    // A drag down does not close it.
    await t.drag(find.byKey(const Key('f')), const Offset(0, 600));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('f')), findsOneWidget);

    // Saving closes it without asking.
    await t.tap(find.text('حفظ'));
    await t.pumpAndSettle();
    expect(result, 'saved');
    expect(find.text('لم تحفظ ما أدخلته'), findsNothing);
  });

  testWidgets('a search box does not count; leaving with typed text loses it', (t) async {
    final ctx = await app(t);
    showFormDialog<String>(
      context: ctx,
      builder: (c) => Dialog(child: form(c)),
    ).ignore();
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('search')), 'x');
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('f')), findsNothing);

    showFormDialog<String>(
      context: ctx,
      builder: (c) => Dialog(child: form(c)),
    ).ignore();
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('f')), 'typed');
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    await t.tap(find.text('خروج بدون حفظ'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('f')), findsNothing);
  });

  testWidgets('a switch or a picked value counts too, not an error message', (t) async {
    final ctx = await app(t);
    var on = false;
    var picked = 'لم يُختر';
    String? error;
    Widget sheet(BuildContext c) => StatefulBuilder(
      builder: (c, set) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Switch(key: const Key('sw'), value: on, onChanged: (v) => set(() => on = v)),
          TextButton(onPressed: () => set(() => picked = '10:30'), child: Text(picked)),
          TextButton(onPressed: () => set(() => error = 'اكتب المبلغ'), child: const Text('حفظ')),
          if (error != null) Text(error!, style: TextStyle(color: Theme.of(c).colorScheme.error)),
        ],
      ),
    );

    showFormSheet<void>(context: ctx, builder: sheet).ignore();
    await t.pumpAndSettle();
    await t.tap(find.text('حفظ'));
    await t.pump();
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    expect(find.text('لم تحفظ ما أدخلته'), findsNothing, reason: 'only an error appeared');
    expect(find.byKey(const Key('sw')), findsNothing);

    error = null;
    showFormSheet<void>(context: ctx, builder: sheet).ignore();
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('sw')));
    await t.pump();
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    expect(find.text('لم تحفظ ما أدخلته'), findsOneWidget);
    await t.tap(find.text('خروج بدون حفظ'));
    await t.pumpAndSettle();

    on = false;
    showFormSheet<void>(context: ctx, builder: sheet).ignore();
    await t.pumpAndSettle();
    await t.tap(find.text('لم يُختر'));
    await t.pump();
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    expect(find.text('لم تحفظ ما أدخلته'), findsOneWidget);
  });
}
