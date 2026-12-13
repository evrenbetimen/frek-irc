import 'package:flutter/material.dart';

import 'package:frek_irc/ui/design/tokens.dart';

export 'package:frek_irc/ui/design/tokens.dart'
    show FrekMotion, FrekTokens, FrekType, buildFrekDesignTheme, kNetworkHues, networkHue;

/// Compatibility names for the Phase 1–6 widgets. Every value here is a design
/// token, so a widget that still says `FrekColors.surface` is drawing the
/// Phase 7 system and not a leftover palette. New code should reach for
/// [FrekTokens] directly.
class FrekColors {
  const FrekColors._();

  static const Color background = FrekTokens.canvas;
  static const Color sidebar = FrekTokens.panel;
  static const Color surface = FrekTokens.panel;
  static const Color surfaceHigh = FrekTokens.raised;
  static const Color surfaceHover = FrekTokens.selected;
  static const Color border = FrekTokens.hairline;
  static const Color borderStrong = FrekTokens.hairlineStrong;

  static const Color text = FrekTokens.text;
  static const Color textSecondary = FrekTokens.textSecondary;
  static const Color textTertiary = FrekTokens.textTertiary;

  static const Color accent = FrekTokens.accent;
  static const Color accentDeep = FrekTokens.accentSoft;
  static const Color mention = FrekTokens.mention;
  static const Color danger = FrekTokens.danger;
  static const Color online = FrekTokens.online;
  static const Color idle = FrekTokens.idle;

  static const Color code = FrekTokens.overlay;
}

const String kUiFont = FrekType.fontFamily;
const List<String> kUiFontFallback = FrekType.fontFamilyFallback;

/// Twelve tuned nick colours that stay readable on graphite. The same set the
/// network tiles use, so a colour means one thing across the whole app.
const List<Color> kNickPalette = kNetworkHues;

Color nickColor(String nick) => networkHue(nick);

ThemeData buildFrekTheme() => buildFrekDesignTheme();

/// Small reusable styles that keep widget code readable. Each one states its own
/// decoration, so text rendered outside a Material never inherits Flutter's
/// diagnostic yellow underline.
class FrekText {
  const FrekText._();

  static const TextDecoration _none = TextDecoration.none;

  static const TextStyle base = TextStyle(
    fontFamily: kUiFont,
    fontFamilyFallback: kUiFontFallback,
    fontSize: 13.5,
    height: 1.5,
    color: FrekColors.text,
    decoration: _none,
  );

  static const TextStyle dim = TextStyle(
    fontFamily: kUiFont,
    fontFamilyFallback: kUiFontFallback,
    fontSize: 12,
    height: 1.35,
    color: FrekColors.textSecondary,
    decoration: _none,
  );

  static const TextStyle faint = TextStyle(
    fontFamily: kUiFont,
    fontFamilyFallback: kUiFontFallback,
    fontSize: 11,
    height: 1.3,
    color: FrekColors.textTertiary,
    decoration: _none,
  );

  static const TextStyle mono = TextStyle(
    fontFamily: 'Menlo',
    fontFamilyFallback: ['SF Mono', 'Monaco', 'Courier'],
    fontSize: 12,
    height: 1.45,
    color: FrekColors.text,
    decoration: _none,
  );

  static const TextStyle sectionLabel = TextStyle(
    fontFamily: kUiFont,
    fontSize: 10.5,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.8,
    color: FrekColors.textTertiary,
    decoration: _none,
  );
}
