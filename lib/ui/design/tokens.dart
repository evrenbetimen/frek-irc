import 'package:flutter/material.dart';

/// The Phase 7 design system.
///
/// Discord's *bones* — a rail of workspaces, a channel column, a log, a member
/// list — drawn with 2027 restraint: three near-black surface steps, hairline
/// borders, one accent, and type that carries the hierarchy instead of colour
/// or shadow. Everything here is a semantic token; no screen may hard-code a
/// hex value, a radius or a duration.
class FrekTokens {
  const FrekTokens._();

  // ---------------------------------------------------------------- surfaces
  /// The message log and the window chrome: the darkest step.
  static const Color canvas = Color(0xFF0B0D10);

  /// The far-left rail, one step below the canvas so the window reads as a
  /// carved surface rather than a stack of cards.
  static const Color rail = Color(0xFF08090B);

  /// The channel column and the member list: a pane, not a card.
  static const Color panel = Color(0xFF0E1116);

  /// Headers, the composer, hovered rows: things that sit *on* a pane.
  static const Color raised = Color(0xFF11151A);

  /// Popovers, the palette, tooltips: the only step that may overlap content.
  static const Color overlay = Color(0xFF161B21);

  /// A pressed or selected row inside a pane.
  static const Color selected = Color(0xFF1A2027);

  /// Hairlines. Borders are never a lighter grey surface; they are a 1px line
  /// at low alpha so they survive on every surface step.
  static const Color hairline = Color(0x14FFFFFF); // 8%
  static const Color hairlineStrong = Color(0x24FFFFFF); // 14%

  // ------------------------------------------------------------------- text
  static const Color text = Color(0xFFECEEF2);
  static const Color textSecondary = Color(0xFFA0A8B4);
  /// Timestamps, section counters and empty-state hints. #7C8592 rather than a
  /// darker grey because it has to clear AA (4.5:1) on all three surface steps:
  /// 5.2 on canvas, 4.9 on raised, 4.6 on overlay.
  static const Color textTertiary = Color(0xFF7C8592);

  /// Text that only ever appears on an accent fill.
  static const Color accentInk = Color(0xFF062824);

  // ----------------------------------------------------------------- accent
  /// The single accent. Kept from Phases 1–6: mint is the product's signal.
  static const Color accent = Color(0xFF5EEAD4);
  static const Color accentSoft = Color(0xFF2DD4BF);

  // ----------------------------------------------------------- state colours
  static const Color mention = Color(0xFFF6B85C);
  static const Color danger = Color(0xFFF87C7C);
  static const Color online = Color(0xFF57D98C);
  static const Color idle = Color(0xFF4C5563);

  // --------------------------------------------------------------- geometry
  /// Controls: buttons, fields, chips.
  static const double radiusControl = 6;

  /// Panels, popovers, the palette.
  static const double radiusPanel = 8;

  /// Badges and dots.
  static const double radiusBadge = 4;

  /// Pills: unread counts, status chips.
  static const double radiusPill = 999;

  /// Everything that is 1px is exactly 1 logical pixel, never `0.5 * dpr`
  /// trickery, so borders stay crisp when the window is not on a Retina panel.
  static const double hairlineWidth = 1;

  // ----------------------------------------------------------- 8pt spacing
  static const double space1 = 2;
  static const double space2 = 4;
  static const double space3 = 6;
  static const double space4 = 8;
  static const double space5 = 12;
  static const double space6 = 16;
  static const double space7 = 24;
  static const double space8 = 32;

  // ------------------------------------------------------------------ motion
  /// Hover and focus.
  static const Duration fast = Duration(milliseconds: 120);

  /// Panel and popover entry.
  static const Duration base = Duration(milliseconds: 160);

  /// Deliberate moves: a rail selection, an unread pill settling.
  static const Duration slow = Duration(milliseconds: 180);

  /// Only spatial changes animate; the log never does. When the platform asks
  /// for reduced motion every duration becomes this.
  static const Duration none = Duration.zero;

  static const Curve curve = Curves.easeOutCubic;

  // ------------------------------------------------------------------ layout
  static const double railWidth = 64;
  static const double channelColumnWidth = 244;
  static const double memberListWidth = 224;
  static const double threadPaneWidth = 340;
  static const double headerHeight = 48;
  static const double rowHeight = 26;
  static const double messageRowMinHeight = 30;

  /// The breakpoint below which the sidebar becomes a drawer (unchanged from
  /// Phase 4, so the compact layout keeps working while it is restyled).
  static const double compactBreakpoint = 760;
}

/// Durations that respect Reduce Motion. A surface asks for a token duration and
/// gets zero when the platform says animations are off, which turns every hover
/// and indicator transition into an instant state change rather than a fast one.
class FrekMotion {
  const FrekMotion._();

  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  static Duration fast(BuildContext context) =>
      reduced(context) ? FrekTokens.none : FrekTokens.fast;

  static Duration base(BuildContext context) =>
      reduced(context) ? FrekTokens.none : FrekTokens.base;

  static Duration slow(BuildContext context) =>
      reduced(context) ? FrekTokens.none : FrekTokens.slow;

  static Curve curve(BuildContext context) =>
      reduced(context) ? Curves.linear : FrekTokens.curve;
}

/// Type scale: 11.5 / 13 / 15 / 17 / 22 / 28 with the weights each role needs.
/// Timestamps and counts use tabular figures so a column of them does not
/// shimmer as it updates.
class FrekType {
  const FrekType._();

  static const List<String> fontFamilyFallback = <String>[
    'SF Pro Text',
    'Inter',
    'Helvetica Neue',
    'Arial',
  ];

  static const String fontFamily = '.AppleSystemUIFont';

  static const FontFeature tabular = FontFeature.tabularFigures();

  static TextStyle get display => const TextStyle(
        fontFamily: fontFamily,
        fontFamilyFallback: fontFamilyFallback,
        fontSize: 28,
        height: 1.2,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.7,
        color: FrekTokens.text,
      );

  static TextStyle get title => const TextStyle(
        fontFamily: fontFamily,
        fontFamilyFallback: fontFamilyFallback,
        fontSize: 22,
        height: 1.25,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.4,
        color: FrekTokens.text,
      );

  static TextStyle get heading => const TextStyle(
        fontFamily: fontFamily,
        fontFamilyFallback: fontFamilyFallback,
        fontSize: 17,
        height: 1.3,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
        color: FrekTokens.text,
      );

  static TextStyle get subtitle => const TextStyle(
        fontFamily: fontFamily,
        fontFamilyFallback: fontFamilyFallback,
        fontSize: 15,
        height: 1.35,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.1,
        color: FrekTokens.text,
      );

  static TextStyle get body => const TextStyle(
        fontFamily: fontFamily,
        fontFamilyFallback: fontFamilyFallback,
        fontSize: 13.5,
        height: 1.5,
        color: FrekTokens.text,
      );

  static TextStyle get bodyMuted => body.copyWith(color: FrekTokens.textSecondary);

  static TextStyle get label => const TextStyle(
        fontFamily: fontFamily,
        fontFamilyFallback: fontFamilyFallback,
        fontSize: 13,
        height: 1.4,
        fontWeight: FontWeight.w500,
        color: FrekTokens.text,
      );

  static TextStyle get labelMuted => label.copyWith(color: FrekTokens.textSecondary);

  /// Section headers in the channel column and the member list.
  static TextStyle get caption => const TextStyle(
        fontFamily: fontFamily,
        fontFamilyFallback: fontFamilyFallback,
        fontSize: 11.5,
        height: 1.3,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.4,
        color: FrekTokens.textTertiary,
      );

  static TextStyle get meta => const TextStyle(
        fontFamily: fontFamily,
        fontFamilyFallback: fontFamilyFallback,
        fontSize: 11.5,
        height: 1.3,
        color: FrekTokens.textTertiary,
        fontFeatures: <FontFeature>[tabular],
      );

  static TextStyle get timestamp => meta;

  /// The text inside an unread or mention badge.
  static TextStyle get badge => const TextStyle(
        fontFamily: fontFamily,
        fontFamilyFallback: fontFamilyFallback,
        fontSize: 11,
        height: 1.1,
        fontWeight: FontWeight.w700,
        fontFeatures: <FontFeature>[tabular],
      );
}

/// Twelve network hues for the rail tiles. Muted on purpose: they identify a
/// workspace at a glance without turning the rail into a colour chart, and no
/// two neighbours in the list read the same. The same twelve hues are also the
/// nick palette, so a colour always means one thing.
const List<Color> kNetworkHues = <Color>[
  Color(0xFF5EEAD4),
  Color(0xFF7DD3FC),
  Color(0xFFA5B4FC),
  Color(0xFFF0ABFC),
  Color(0xFFFDA4AF),
  Color(0xFFFDBA74),
  Color(0xFFFDE68A),
  Color(0xFF86EFAC),
  Color(0xFF93C5FD),
  Color(0xFFC4B5FD),
  Color(0xFFF9A8D4),
  Color(0xFF99F6E4),
];

Color networkHue(String name) {
  if (name.isEmpty) return kNetworkHues.first;
  var hash = 5;
  for (final unit in name.codeUnits) {
    hash = (hash * 37 + unit) & 0x7fffffff;
  }
  return kNetworkHues[hash % kNetworkHues.length];
}

/// The Material theme the design system ships as. Widgets that still come from
/// Material (dialogs, menus, text fields) inherit it, so they cannot fall back
/// to stock purple or to a 16px radius.
ThemeData buildFrekDesignTheme() {
  const scheme = ColorScheme.dark(
    primary: FrekTokens.accent,
    onPrimary: FrekTokens.accentInk,
    secondary: FrekTokens.mention,
    onSecondary: Color(0xFF2A1E05),
    surface: FrekTokens.panel,
    onSurface: FrekTokens.text,
    error: FrekTokens.danger,
    onError: Color(0xFF2A0A0A),
    outline: FrekTokens.hairlineStrong,
  );

  final textTheme = TextTheme(
    displaySmall: FrekType.display,
    headlineSmall: FrekType.title,
    titleLarge: FrekType.heading,
    titleMedium: FrekType.subtitle,
    titleSmall: FrekType.label,
    bodyLarge: FrekType.body,
    bodyMedium: FrekType.body,
    bodySmall: FrekType.meta,
    labelLarge: FrekType.label,
    labelMedium: FrekType.labelMuted,
    labelSmall: FrekType.caption,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: FrekTokens.canvas,
    canvasColor: FrekTokens.canvas,
    fontFamily: FrekType.fontFamily,
    fontFamilyFallback: FrekType.fontFamilyFallback,
    textTheme: textTheme,
    visualDensity: VisualDensity.compact,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    hoverColor: FrekTokens.selected,
    dividerColor: FrekTokens.hairline,
    dividerTheme: const DividerThemeData(
      color: FrekTokens.hairline,
      thickness: FrekTokens.hairlineWidth,
      space: FrekTokens.hairlineWidth,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: FrekTokens.overlay,
        borderRadius: BorderRadius.circular(FrekTokens.radiusControl),
        border: Border.all(color: FrekTokens.hairlineStrong, width: FrekTokens.hairlineWidth),
      ),
      textStyle: FrekType.meta.copyWith(color: FrekTokens.text),
      waitDuration: const Duration(milliseconds: 400),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: FrekTokens.overlay,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(FrekTokens.radiusPanel),
        side: const BorderSide(color: FrekTokens.hairlineStrong, width: FrekTokens.hairlineWidth),
      ),
      textStyle: FrekType.label,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: FrekTokens.overlay,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(FrekTokens.radiusPanel),
        side: const BorderSide(color: FrekTokens.hairlineStrong, width: FrekTokens.hairlineWidth),
      ),
      titleTextStyle: FrekType.heading,
      contentTextStyle: FrekType.body,
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: FrekTokens.raised,
      hintStyle: FrekType.body.copyWith(color: FrekTokens.textTertiary),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: FrekTokens.space5,
        vertical: FrekTokens.space4,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(FrekTokens.radiusControl),
        borderSide: const BorderSide(color: FrekTokens.hairline, width: FrekTokens.hairlineWidth),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(FrekTokens.radiusControl),
        borderSide: const BorderSide(color: FrekTokens.hairline, width: FrekTokens.hairlineWidth),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(FrekTokens.radiusControl),
        borderSide: const BorderSide(color: FrekTokens.accent, width: FrekTokens.hairlineWidth),
      ),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll<double>(6),
      radius: const Radius.circular(FrekTokens.radiusPill),
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.hovered)
            ? FrekTokens.hairlineStrong
            : FrekTokens.hairline,
      ),
      crossAxisMargin: 2,
    ),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: FrekTokens.accent,
      selectionColor: Color(0x335EEAD4),
      selectionHandleColor: FrekTokens.accent,
    ),
  );
}
