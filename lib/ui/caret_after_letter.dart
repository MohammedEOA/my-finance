import 'package:flutter/material.dart';

/// A tap on a letter puts the cursor after it (on its left in Arabic), not
/// before it: Flutter puts it on whichever side of the letter is nearer.
class CaretAfterLetter extends StatelessWidget {
  final Widget child;
  const CaretAfterLetter({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    Offset? down;
    return Listener(
      onPointerDown: (e) => down = e.position,
      onPointerUp: (e) {
        final at = down;
        down = null;
        if (at == null || (e.position - at).distance > 18) return; // a drag or a handle move
        // After the field has placed the cursor itself.
        Future.delayed(const Duration(milliseconds: 80), () {
          final ctx = FocusManager.instance.primaryFocus?.context;
          final ed = ctx != null && ctx.mounted ? ctx.findAncestorStateOfType<EditableTextState>() : null;
          if (ed == null || !ed.mounted) return;
          final c = ed.widget.controller;
          final sel = c.selection;
          if (!sel.isValid || !sel.isCollapsed || sel.baseOffset >= c.text.length) return;
          final box = ed.renderEditable;
          final local = box.globalToLocal(e.position);
          final o = sel.baseOffset;
          // The letter right after the cursor is the one under the finger: go past it.
          final rects = box.getBoxesForSelection(TextSelection(baseOffset: o, extentOffset: o + 1));
          if (rects.any((r) => r.toRect().inflate(1).contains(local)) && c.text[o] != '\n') {
            c.selection = TextSelection.collapsed(offset: o + 1);
          }
        });
      },
      child: child,
    );
  }
}
