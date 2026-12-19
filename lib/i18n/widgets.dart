import 'package:flutter/material.dart' as m;
import 'package:flutter/widgets.dart';

import 'tr.dart';

export 'tr.dart' show tr, trn, Lang;

/// [m.Text] that shows its words in the app's language (see [Lang]).
class Text extends m.Text {
  const Text(
    super.data, {
    super.key,
    super.style,
    super.strutStyle,
    super.textAlign,
    super.textDirection,
    super.locale,
    super.softWrap,
    super.overflow,
    super.textScaler,
    super.maxLines,
    super.semanticsLabel,
    super.semanticsIdentifier,
    super.textWidthBasis,
    super.textHeightBehavior,
    super.selectionColor,
  });

  const Text.rich(
    super.textSpan, {
    super.key,
    super.style,
    super.strutStyle,
    super.textAlign,
    super.textDirection,
    super.locale,
    super.softWrap,
    super.overflow,
    super.textScaler,
    super.maxLines,
    super.semanticsLabel,
    super.semanticsIdentifier,
    super.textWidthBasis,
    super.textHeightBehavior,
    super.selectionColor,
  }) : super.rich();

  @override
  Widget build(BuildContext context) {
    if (!Lang.en) return super.build(context);
    return ValueListenableBuilder<int>(
      valueListenable: Lang.version,
      builder: (context, _, _) {
        final d = data;
        if (d != null) return _with(context, Lang.of(d), null);
        final span = textSpan;
        if (span is TextSpan) return _with(context, null, _span(span));
        return super.build(context);
      },
    );
  }

  Widget _with(BuildContext context, String? d, InlineSpan? span) {
    final t = d != null
        ? m.Text(
            d,
            style: style,
            strutStyle: strutStyle,
            textAlign: textAlign,
            textDirection: textDirection,
            locale: locale,
            softWrap: softWrap,
            overflow: overflow,
            textScaler: textScaler,
            maxLines: maxLines,
            semanticsLabel: semanticsLabel,
            textWidthBasis: textWidthBasis,
            textHeightBehavior: textHeightBehavior,
            selectionColor: selectionColor,
          )
        : m.Text.rich(
            span!,
            style: style,
            strutStyle: strutStyle,
            textAlign: textAlign,
            textDirection: textDirection,
            locale: locale,
            softWrap: softWrap,
            overflow: overflow,
            textScaler: textScaler,
            maxLines: maxLines,
            semanticsLabel: semanticsLabel,
            textWidthBasis: textWidthBasis,
            textHeightBehavior: textHeightBehavior,
            selectionColor: selectionColor,
          );
    return t.build(context);
  }

  static TextSpan _span(TextSpan s) => TextSpan(
    text: s.text == null ? null : Lang.of(s.text!),
    style: s.style,
    recognizer: s.recognizer,
    semanticsLabel: s.semanticsLabel,
    children: s.children == null ? null : [for (final c in s.children!) c is TextSpan ? _span(c) : c],
  );
}

/// [m.InputDecoration] whose words follow the app's language.
class InputDecoration extends m.InputDecoration {
  const InputDecoration({
    super.icon,
    super.iconColor,
    super.label,
    super.labelText,
    super.labelStyle,
    super.floatingLabelStyle,
    super.helper,
    super.helperText,
    super.helperStyle,
    super.helperMaxLines,
    super.hintText,
    super.hint,
    super.hintStyle,
    super.hintTextDirection,
    super.hintMaxLines,
    super.hintFadeDuration,
    super.maintainHintSize,
    super.maintainLabelSize,
    super.error,
    super.errorText,
    super.errorStyle,
    super.errorMaxLines,
    super.floatingLabelBehavior,
    super.floatingLabelAlignment,
    super.isCollapsed,
    super.isDense,
    super.contentPadding,
    super.prefixIcon,
    super.prefixIconConstraints,
    super.prefix,
    super.prefixText,
    super.prefixStyle,
    super.prefixIconColor,
    super.suffixIcon,
    super.suffix,
    super.suffixText,
    super.suffixStyle,
    super.suffixIconColor,
    super.suffixIconConstraints,
    super.counter,
    super.counterText,
    super.counterStyle,
    super.filled,
    super.fillColor,
    super.focusColor,
    super.hoverColor,
    super.errorBorder,
    super.focusedBorder,
    super.focusedErrorBorder,
    super.disabledBorder,
    super.enabledBorder,
    super.border,
    super.enabled,
    super.semanticCounterText,
    super.alignLabelWithHint,
    super.constraints,
    super.visualDensity,
  });

  @override
  String? get labelText => trn(super.labelText);
  @override
  String? get helperText => trn(super.helperText);
  @override
  String? get hintText => trn(super.hintText);
  @override
  String? get errorText => trn(super.errorText);
  @override
  String? get prefixText => trn(super.prefixText);
  @override
  String? get suffixText => trn(super.suffixText);
  @override
  String? get counterText => trn(super.counterText);
}
