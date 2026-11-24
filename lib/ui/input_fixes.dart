import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// App-wide fixes for text fields:
/// * the keyboard is closed before the app goes to the background, and while
///   no text field is focused the screen never shrinks for a keyboard (this is
///   what left the bottom half empty after switching apps);
/// * the first tap on a one-line field puts the cursor after the last character
///   (so the delete key works); later taps, and any tap in a field of several
///   lines, put it where tapped.
class InputFixes extends StatefulWidget {
  final Widget child;
  const InputFixes({super.key, required this.child});

  @override
  State<InputFixes> createState() => _InputFixesState();
}

class _InputFixesState extends State<InputFixes> with WidgetsBindingObserver {
  Offset? _downAt;
  Duration? _downTime;
  EditableTextState? _focusedAtDown;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FocusManager.instance.addListener(_focusChanged);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    FocusManager.instance.removeListener(_focusChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _focusChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused) {
      FocusManager.instance.primaryFocus?.unfocus();
      SystemChannels.textInput.invokeMethod('TextInput.hide');
    }
    if (state == AppLifecycleState.resumed && mounted) setState(() {});
  }

  static EditableTextState? _editing() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null || !ctx.mounted) return null;
    return ctx.findAncestorStateOfType<EditableTextState>();
  }

  void _onPointer(PointerEvent e) {
    if (e is PointerDownEvent) {
      _downAt = e.position;
      _downTime = e.timeStamp;
      _focusedAtDown = _editing();
    } else if (e is PointerUpEvent && _downAt != null) {
      final isTap =
          (e.position - _downAt!).distance < 18 && (e.timeStamp - (_downTime ?? e.timeStamp)).inMilliseconds < 500;
      _downAt = null;
      if (!isTap) return; // drags and handle moves keep the place the user chose
      // Let the field handle the tap first, then move the cursor to the end.
      final at = e.position;
      Future.delayed(const Duration(milliseconds: 60), () {
        final ed = _editing();
        if (ed == null || !ed.mounted) return;
        // Already being edited: the tap moves the cursor where the finger was.
        if (identical(ed, _focusedAtDown)) return snapToLineEdge(ed, at);
        // A text of several lines (an order message): the cursor stays where tapped.
        if (ed.widget.maxLines != 1) return snapToLineEdge(ed, at);
        final c = ed.widget.controller;
        if (!c.selection.isCollapsed) return; // keep a selection made on purpose
        if (c.selection.baseOffset != c.text.length) {
          c.selection = TextSelection.collapsed(offset: c.text.length);
        }
      });
    }
  }

  /// A tap past the end of a line (left of it in Arabic) puts the cursor at the
  /// end of that line. Flutter put it between the Arabic words and a number
  /// they end with, so delete erased the word before the number.
  static void snapToLineEdge(EditableTextState ed, Offset global) {
    final c = ed.widget.controller;
    final sel = c.selection;
    if (!sel.isValid || !sel.isCollapsed || c.text.isEmpty) return;
    final box = ed.renderEditable;
    if (!box.attached) return;
    final local = box.globalToLocal(global);
    // The line under the finger, found from a letter at that height (a point
    // past the line's end gives the start of the next line).
    final all = box.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: c.text.length));
    final onRow = all.where((r) => local.dy >= r.top - 4 && local.dy <= r.bottom + 4);
    if (onRow.isEmpty) return;
    final pos = box.getPositionForPoint(box.localToGlobal(onRow.first.toRect().center));
    // An "upstream" position is the end of the line before it.
    final line = box.getLineAtOffset(
      TextPosition(offset: pos.affinity == TextAffinity.upstream && pos.offset > 0 ? pos.offset - 1 : pos.offset),
    );
    var end = line.end;
    while (end > line.start && c.text[end - 1] == '\n') {
      end--;
    }
    if (end <= line.start) return;
    final rects = box.getBoxesForSelection(TextSelection(baseOffset: line.start, extentOffset: end));
    if (rects.isEmpty) return;
    var left = double.infinity, right = -double.infinity, top = double.infinity, bottom = -double.infinity;
    for (final r in rects) {
      left = r.left < left ? r.left : left;
      right = r.right > right ? r.right : right;
      top = r.top < top ? r.top : top;
      bottom = r.bottom > bottom ? r.bottom : bottom;
    }
    if (local.dy < top - 4 || local.dy > bottom + 4) return;
    final rtl = (ed.widget.textDirection ?? Directionality.of(ed.context)) == TextDirection.rtl;
    int? to;
    if (local.dx < left) to = rtl ? end : line.start;
    if (local.dx > right) to = rtl ? line.start : end;
    if (to != null && to != sel.baseOffset) {
      c.selection = TextSelection.collapsed(offset: to, affinity: TextAffinity.upstream);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final keep = _editing() != null || mq.viewInsets.bottom == 0;
    // Always the same widget shape: switching between two shapes rebuilt the
    // lock below from scratch, which asked for the fingerprint while editing.
    return MediaQuery(
      data: keep ? mq : mq.copyWith(viewInsets: EdgeInsets.zero),
      child: widget.child,
    );
  }
}
