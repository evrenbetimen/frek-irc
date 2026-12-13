import 'package:flutter/material.dart';

/// Frek's palette: a graphite workspace with a mint signal colour and amber
/// for mentions. Every surface is a different depth of the same graphite so
/// the three panes read as one window rather than three cards.
class FrekColors {
  const FrekColors._();

  static const Color background = Color(0xFF0A0B0E);
  static const Color sidebar = Color(0xFF0C0E12);
  static const Color surface = Color(0xFF0F1217);
  static const Color surfaceHigh = Color(0xFF141821);
  static const Color surfaceHover = Color(0xFF171C25);
  static const Color border = Color(0xFF1B2028);
  static const Color borderStrong = Color(0xFF272E39);

  static const Color text = Color(0xFFE8EBF1);
  static const Color textSecondary = Color(0xFF9BA6B6);
  static const Color textTertiary = Color(0xFF66707E);

  static const Color accent = Color(0xFF5EEAD4);
  static const Color accentDeep = Color(0xFF2DD4BF);
  static const Color mention = Color(0xFFF6B85C);
  static const Color danger = Color(0xFFF87C7C);
  static const Color online = Color(0xFF57D98C);
  static const Color idle = Color(0xFF4C5563);

  static const Color code = Color(0xFF0B0D11);
}

const String kUiFont = '.AppleSystemUIFont';
const List<String> kUiFontFallback = <String>[
  'SF Pro Text',
  '.SF NS Text',
  'Helvetica Neue',
  'Arial',
];

/// Twelve tuned nick colours that stay readable on graphite.
const List<Color> kNickPalette = <Color>[
  Color(0xFF7DD3FC),
  Color(0xFFA5B4FC),
  Color(0xFFF0ABFC),
  Color(0xFFFDA4AF),
  Color(0xFFFDBA74),
  Color(0xFFFDE68A),
  Color(0xFF86EFAC),
  Color(0xFF5EEAD4),
  Color(0xFF93C5FD),
  Color(0xFFC4B5FD),
  Color(0xFFF9A8D4),
  Color(0xFF99F6E4),
];

Color nickColor(String nick) {
  if (nick.isEmpty) return FrekColors.textSecondary;
  var hash = 7;
  for (final unit in nick.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  return kNickPalette[hash % kNickPalette.length];
}

ThemeData buildFrekTheme() {
  const scheme = ColorScheme.dark(
    primary: FrekColors.accent,
    onPrimary: Color(0xFF062824),
    secondary: FrekColors.mention,
    onSecondary: Color(0xFF2A1E05),
    surface: FrekColors.surface,
    onSurface: FrekColors.text,
    error: FrekColors.danger,
    onError: Color(0xFF2A0A0A),
    outline: FrekColors.borderStrong,
  );

  final textTheme = TextTheme(
    displaySmall: const TextStyle(fontSize: 26, fontWeight: FontWeight.w600, letterSpacing: -0.6),
    headlineSmall: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, letterSpacing: -0.3),
    titleLarge: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, letterSpacing: -0.2),
    titleMedium: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    titleSmall: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
    bodyLarge: const TextStyle(fontSize: 13.5, height: 1.42),
    bodyMedium: const TextStyle(fontSize: 13, height: 1.4),
    bodySmall: const TextStyle(fontSize: 12, height: 1.35),
    labelLarge: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
    labelMedium: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500),
    labelSmall: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, letterSpacing: 0.6),
  ).apply(
    bodyColor: FrekColors.text,
    displayColor: FrekColors.text,
    fontFamily: kUiFont,
    fontFamilyFallback: kUiFontFallback,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: FrekColors.background,
    canvasColor: FrekColors.background,
    fontFamily: kUiFont,
    fontFamilyFallback: kUiFontFallback,
    textTheme: textTheme,
    visualDensity: VisualDensity.compact,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    hoverColor: FrekColors.surfaceHover,
    dividerColor: FrekColors.border,
    dividerTheme: const DividerThemeData(
      color: FrekColors.border,
      thickness: 1,
      space: 1,
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: WidgetStateProperty.all(6),
      radius: const Radius.circular(8),
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.hovered)
            ? FrekColors.borderStrong
            : const Color(0xFF20262F),
      ),
      crossAxisMargin: 2,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: const Color(0xFF1D222B),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: FrekColors.borderStrong),
      ),
      textStyle: const TextStyle(
        fontSize: 11.5,
        color: FrekColors.text,
        fontFamily: kUiFont,
      ),
      waitDuration: const Duration(milliseconds: 450),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: FrekColors.surfaceHigh,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: FrekColors.borderStrong),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: FrekColors.surfaceHigh,
      surfaceTintColor: Colors.transparent,
      textStyle: const TextStyle(fontSize: 12.5, color: FrekColors.text, fontFamily: kUiFont),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(9),
        side: const BorderSide(color: FrekColors.borderStrong),
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      isDense: true,
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      hintStyle: TextStyle(color: FrekColors.textTertiary, fontSize: 13),
      contentPadding: EdgeInsets.symmetric(vertical: 8),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: FrekColors.accent,
      selectionColor: FrekColors.accent.withValues(alpha: 0.25),
      selectionHandleColor: FrekColors.accent,
    ),
  );
}

/// Small reusable styles that keep widget code readable.
class FrekText {
  const FrekText._();

  /// Every Frek style states its own decoration, so text rendered outside a
  /// Material never inherits Flutter's diagnostic yellow underline.
  static const TextDecoration _none = TextDecoration.none;

  static const TextStyle base = TextStyle(
    fontFamily: kUiFont,
    fontFamilyFallback: kUiFontFallback,
    fontSize: 13,
    height: 1.4,
    color: FrekColors.text,
    decoration: _none,
  );

  static const TextStyle dim = TextStyle(
    fontFamily: kUiFont,
    fontFamilyFallback: kUiFontFallback,
    fontSize: 12,
    color: FrekColors.textSecondary,
    decoration: _none,
  );

  static const TextStyle faint = TextStyle(
    fontFamily: kUiFont,
    fontFamilyFallback: kUiFontFallback,
    fontSize: 11,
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
    fontSize: 10,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.9,
    color: FrekColors.textTertiary,
    decoration: _none,
  );
}
