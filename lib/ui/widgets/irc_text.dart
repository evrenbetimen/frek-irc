/// Renders IRC formatting codes with the app theme.
library;

import 'package:flutter/material.dart';

import 'package:frek_irc/irc/formatting.dart';

class IrcText extends StatelessWidget {
  const IrcText(
    this.text, {
    super.key,
    this.baseStyle,
    this.maxLines,
    this.overflow = TextOverflow.clip,
  });

  final String text;
  final TextStyle? baseStyle;
  final int? maxLines;
  final TextOverflow overflow;

  @override
  Widget build(BuildContext context) {
    final base = baseStyle ?? DefaultTextStyle.of(context).style;
    final spans = IrcFormatting.parse(text);
    return Text.rich(
      TextSpan(
        children: [
          for (final span in spans)
            TextSpan(
              text: span.text,
              style: _apply(span.style, base),
            ),
        ],
      ),
      maxLines: maxLines,
      overflow: overflow,
      softWrap: true,
    );
  }

  TextStyle _apply(IrcStyle style, TextStyle base) {
    var foreground = base.color;
    var background = base.backgroundColor;
    if (style.foreground != null) {
      foreground = Color(IrcFormatting.resolveColor(style.foreground!));
    }
    if (style.background != null) {
      background = Color(IrcFormatting.resolveColor(style.background!));
    }
    if (style.reverse) {
      final swap = foreground;
      foreground = background ?? base.color;
      background = swap;
    }
    return base.copyWith(
      color: foreground,
      backgroundColor: background,
      fontWeight: style.bold ? FontWeight.w700 : base.fontWeight,
      fontStyle: style.italic ? FontStyle.italic : base.fontStyle,
      decoration: _decoration(style, base),
      fontFamily: style.monospace ? 'Menlo' : base.fontFamily,
    );
  }

  TextDecoration _decoration(IrcStyle style, TextStyle base) {
    final decorations = <TextDecoration>[
      if (base.decoration != null && base.decoration != TextDecoration.none) base.decoration!,
      if (style.underline) TextDecoration.underline,
      if (style.strikethrough) TextDecoration.lineThrough,
    ];
    if (decorations.isEmpty) return TextDecoration.none;
    return TextDecoration.combine(decorations);
  }
}

/// Builds spans for embedding IRC formatted text inside a larger rich text.
List<InlineSpan> ircSpans(String text, TextStyle base) {
  const renderer = _SpanBuilder();
  return renderer.build(text, base);
}

class _SpanBuilder {
  const _SpanBuilder();

  List<InlineSpan> build(String text, TextStyle base) {
    return [
      for (final span in IrcFormatting.parse(text))
        TextSpan(text: span.text, style: _apply(span.style, base)),
    ];
  }

  TextStyle _apply(IrcStyle style, TextStyle base) {
    var foreground = base.color;
    var background = base.backgroundColor;
    if (style.foreground != null) {
      foreground = Color(IrcFormatting.resolveColor(style.foreground!));
    }
    if (style.background != null) {
      background = Color(IrcFormatting.resolveColor(style.background!));
    }
    if (style.reverse) {
      final swap = foreground;
      foreground = background ?? base.color;
      background = swap;
    }
    return base.copyWith(
      color: foreground,
      backgroundColor: background,
      fontWeight: style.bold ? FontWeight.w700 : base.fontWeight,
      fontStyle: style.italic ? FontStyle.italic : base.fontStyle,
      decoration: style.underline
          ? TextDecoration.underline
          : style.strikethrough
              ? TextDecoration.lineThrough
              : TextDecoration.none,
      fontFamily: style.monospace ? 'Menlo' : base.fontFamily,
    );
  }
}

/// Convenience for one-line previews (sidebar, palette) with formatting removed.
String plainPreview(String text) => IrcFormatting.strip(text).replaceAll('\n', ' ');
