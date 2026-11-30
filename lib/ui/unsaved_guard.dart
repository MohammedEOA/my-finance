import 'package:flutter/material.dart';

/// Asks before a form closes with what was typed still unsaved: by the back
/// button, a tap outside, or dragging a sheet down. It notices on its own:
/// when closing, any text field under it whose text differs from when the form
/// opened counts as unsaved. A save button that closes the form with
/// `Navigator.pop` is never asked.
///
/// A field that is not data (a search box) goes inside [NotUnsaved].
class UnsavedGuard extends StatefulWidget {
  final Widget child;

  /// More than text: e.g. a picked account or a switch. Null: text only.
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
  /// Each field's text as the form opened; a field that appears later starts empty.
  final _start = Expando<String>();
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _visit((c) => _start[c] ??= c.text);
    });
  }

  void _visit(void Function(TextEditingController) f) {
    void walk(Element e) {
      final w = e.widget;
      if (w is NotUnsaved) return;
      if (w is EditableText && !w.readOnly) f(w.controller);
      e.visitChildElements(walk);
    }

    if (mounted) context.visitChildElements(walk);
  }

  bool get _changed {
    if (widget.changed?.call() ?? false) return true;
    var changed = false;
    _visit((c) {
      if (c.text.trim() != (_start[c] ?? '').trim()) changed = true;
    });
    return changed;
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
