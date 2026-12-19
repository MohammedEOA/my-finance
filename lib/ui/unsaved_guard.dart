import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter/material.dart' as m show Text;

import '../i18n/widgets.dart';

/// Asks before a form closes with a change still unsaved: by the back button
/// or a tap outside. It notices on its own: when closing, anything under it
/// that differs from how the form looked once it opened counts: text typed, a
/// switch, a tick, a choice, a picked account, a date or time shown. A save
/// button that closes the form with `Navigator.pop` is never asked.
///
/// What is not data (a search box) goes inside [NotUnsaved].
class UnsavedGuard extends StatefulWidget {
  final Widget child;

  /// A change the form can't show (rare). Null: only what is on screen.
  final bool Function()? changed;
  const UnsavedGuard({super.key, required this.child, this.changed});

  @override
  State<UnsavedGuard> createState() => _UnsavedGuardState();
}

/// Fields under it are not checked by [UnsavedGuard] (searching, filtering).
class NotUnsaved extends StatelessWidget {
  final Widget child;
  const NotUnsaved({super.key, required this.child});

  @override
  Widget build(BuildContext context) => child;
}

class _UnsavedGuardState extends State<UnsavedGuard> {
  /// How the form looked once it opened (null: not yet, so nothing to lose).
  List<String>? _start;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Taken when the form has finished opening, so what it shows by itself is in.
      final anim = ModalRoute.of(context)?.animation;
      if (anim == null || anim.isCompleted) return _snap();
      void done(AnimationStatus st) {
        if (!st.isCompleted) return;
        anim.removeStatusListener(done);
        if (mounted) _snap();
      }

      anim.addStatusListener(done);
    });
  }

  void _snap() => _start = _look();

  /// What the form shows that the person can change, in order.
  List<String> _look() {
    final out = <String>[];
    final error = Theme.of(context).colorScheme.error;
    void walk(Element e) {
      final w = e.widget;
      if (w is NotUnsaved) return;
      switch (w) {
        case EditableText(:final readOnly, :final controller) when !readOnly:
          out.add('t:${controller.text.trim()}');
        case m.Text(:final data, :final textSpan, :final style) when style?.color != error:
          out.add('x:${data ?? textSpan?.toPlainText() ?? ''}');
        case Switch(:final value):
          out.add('s:$value');
        case Checkbox(:final value):
          out.add('c:$value');
        case RadioGroup(:final groupValue):
          out.add('r:$groupValue');
        case DropdownButton(:final value):
          out.add('d:$value');
        case SegmentedButton(:final selected):
          out.add('g:${selected.map((x) => '$x').toList()..sort()}');
        case ChoiceChip(:final selected) || FilterChip(:final selected):
          out.add('h:$selected');
        case Slider(:final value):
          out.add('l:$value');
        default:
      }
      e.visitChildElements(walk);
    }

    context.visitChildElements(walk);
    return out;
  }

  bool get _changed {
    if (widget.changed?.call() ?? false) return true;
    final start = _start;
    if (start == null || !mounted) return false;
    final now = _look();
    if (now.length != start.length) return true;
    for (var i = 0; i < now.length; i++) {
      if (now[i] != start[i]) return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) async {
      if (didPop || _asking) return;
      final nav = Navigator.of(context);
      if (!_changed) {
        nav.pop();
        return;
      }
      _asking = true;
      final leave = await askLeaveUnsaved(context);
      _asking = false;
      if (leave && mounted) nav.pop();
    },
    child: widget.child,
  );
}

/// «خروج بدون حفظ؟»: true to leave and lose what was typed.
Future<bool> askLeaveUnsaved(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('لم تحفظ ما أدخلته'),
        content: const Text('إذا خرجت الآن يضيع ما كتبته.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('خروج بدون حفظ')),
          FilledButton(onPressed: () => Navigator.pop(c, false), child: const Text('متابعة الإدخال')),
        ],
      ),
    ) ??
    false;

/// A bottom sheet with a form: it asks before closing with unsaved text.
/// It is not dragged down (a drag would close it without asking); a tap
/// outside or the back button closes it. [showDragHandle] keeps the space the
/// handle took, so the form looks as before.
Future<T?> showFormSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool showDragHandle = false,
  bool useSafeArea = false,
  bool Function()? changed,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: isScrollControlled,
  enableDrag: false,
  useSafeArea: useSafeArea,
  builder: (c) => UnsavedGuard(
    changed: changed,
    child: showDragHandle
        ? Padding(
            padding: const EdgeInsets.only(top: 24),
            child: Builder(builder: builder),
          )
        : Builder(builder: builder),
  ),
);

/// A dialog with a form: it asks before closing with unsaved text.
Future<T?> showFormDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool Function()? changed,
}) => showDialog<T>(
  context: context,
  builder: (c) => UnsavedGuard(
    changed: changed,
    child: Builder(builder: builder),
  ),
);
