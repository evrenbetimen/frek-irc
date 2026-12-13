/// IRC text formatting: mIRC control codes for bold, italic, underline,
/// colour and friends, both parsed for rendering and produced for sending.
library;

/// A resolved set of formatting attributes.
class IrcStyle {
  const IrcStyle({
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strikethrough = false,
    this.monospace = false,
    this.reverse = false,
    this.foreground,
    this.background,
  });

  final bool bold;
  final bool italic;
  final bool underline;
  final bool strikethrough;
  final bool monospace;
  final bool reverse;
  final int? foreground;
  final int? background;

  static const IrcStyle plain = IrcStyle();

  bool get isPlain =>
      !bold &&
      !italic &&
      !underline &&
      !strikethrough &&
      !monospace &&
      !reverse &&
      foreground == null &&
      background == null;

  IrcStyle copyWith({
    bool? bold,
    bool? italic,
    bool? underline,
    bool? strikethrough,
    bool? monospace,
    bool? reverse,
    int? foreground,
    int? background,
    bool clearForeground = false,
    bool clearBackground = false,
  }) {
    return IrcStyle(
      bold: bold ?? this.bold,
      italic: italic ?? this.italic,
      underline: underline ?? this.underline,
      strikethrough: strikethrough ?? this.strikethrough,
      monospace: monospace ?? this.monospace,
      reverse: reverse ?? this.reverse,
      foreground: clearForeground ? null : (foreground ?? this.foreground),
      background: clearBackground ? null : (background ?? this.background),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is IrcStyle &&
      other.bold == bold &&
      other.italic == italic &&
      other.underline == underline &&
      other.strikethrough == strikethrough &&
      other.monospace == monospace &&
      other.reverse == reverse &&
      other.foreground == foreground &&
      other.background == background;

  @override
  int get hashCode => Object.hash(
        bold,
        italic,
        underline,
        strikethrough,
        monospace,
        reverse,
        foreground,
        background,
      );
}

class IrcSpan {
  const IrcSpan(this.text, this.style);

  final String text;
  final IrcStyle style;

  @override
  String toString() => 'IrcSpan(${style.isPlain ? "plain" : style}, ${text.length} chars)';
}

class IrcFormatting {
  const IrcFormatting._();

  static const String bold = '\x02';
  static const String italic = '\x1D';
  static const String underline = '\x1F';
  static const String strikethrough = '\x1E';
  static const String monospace = '\x11';
  static const String reverse = '\x16';
  static const String color = '\x03';
  static const String reset = '\x0F';

  static bool hasFormatting(String input) {
    for (final rune in input.runes) {
      if (rune < 0x20 && rune != 0x09) {
        if (rune == 0x02 ||
            rune == 0x1D ||
            rune == 0x1F ||
            rune == 0x1E ||
            rune == 0x11 ||
            rune == 0x16 ||
            rune == 0x03 ||
            rune == 0x0F) {
          return true;
        }
      }
    }
    return false;
  }

  /// Splits [input] into spans with resolved attributes.
  static List<IrcSpan> parse(String input) {
    final spans = <IrcSpan>[];
    final buffer = StringBuffer();
    var style = IrcStyle.plain;

    void flush() {
      if (buffer.isEmpty) return;
      spans.add(IrcSpan(buffer.toString(), style));
      buffer.clear();
    }

    var index = 0;
    while (index < input.length) {
      final char = input.codeUnitAt(index);
      switch (char) {
        case 0x02:
          flush();
          style = style.copyWith(bold: !style.bold);
          index++;
        case 0x1D:
          flush();
          style = style.copyWith(italic: !style.italic);
          index++;
        case 0x1F:
          flush();
          style = style.copyWith(underline: !style.underline);
          index++;
        case 0x1E:
          flush();
          style = style.copyWith(strikethrough: !style.strikethrough);
          index++;
        case 0x11:
          flush();
          style = style.copyWith(monospace: !style.monospace);
          index++;
        case 0x16:
          flush();
          style = style.copyWith(reverse: !style.reverse);
          index++;
        case 0x0F:
          flush();
          style = IrcStyle.plain;
          index++;
        case 0x03:
          flush();
          final parsed = _readColorCodes(input, index + 1);
          style = style.copyWith(
            foreground: parsed.foreground,
            background: parsed.background,
            clearForeground: parsed.foreground == null,
            clearBackground: parsed.background == null,
          );
          index = parsed.next;
        default:
          buffer.writeCharCode(char);
          index++;
      }
    }
    flush();
    return spans;
  }

  /// Plain text with all control codes removed (used for search, notifications
  /// and the composer history preview).
  static String strip(String input) {
    final buffer = StringBuffer();
    var index = 0;
    while (index < input.length) {
      final char = input.codeUnitAt(index);
      if (char == 0x03) {
        final parsed = _readColorCodes(input, index + 1);
        index = parsed.next;
        continue;
      }
      if (char == 0x02 ||
          char == 0x1D ||
          char == 0x1F ||
          char == 0x1E ||
          char == 0x11 ||
          char == 0x16 ||
          char == 0x0F) {
        index++;
        continue;
      }
      buffer.writeCharCode(char);
      index++;
    }
    return buffer.toString();
  }

  /// Matches the `\x03[fg[,bg]]` form, including the "no digits resets" case.
  static ({int? foreground, int? background, int next}) _readColorCodes(
    String input,
    int start,
  ) {
    var index = start;
    int? readNumber() {
      var value = 0;
      var digits = 0;
      while (index < input.length && digits < 2) {
        final code = input.codeUnitAt(index);
        if (code < 0x30 || code > 0x39) break;
        value = value * 10 + (code - 0x30);
        index++;
        digits++;
      }
      return digits == 0 ? null : value;
    }

    final foreground = readNumber();
    if (foreground == null) {
      return (foreground: null, background: null, next: index);
    }
    int? background;
    if (index < input.length && input.codeUnitAt(index) == 0x2C) {
      index++;
      background = readNumber();
    }
    return (foreground: foreground, background: background, next: index);
  }

  /// Comma separated colour codes suitable for wrapping a selection.
  static String colorCode(int foreground, [int? background]) {
    final fg = foreground.toString().padLeft(2, '0');
    return background == null
        ? '\x03$fg'
        : '\x03$fg,${background.toString().padLeft(2, '0')}';
  }

  static String stripTrailingCodes(String input) => input.replaceAll(
        RegExp('[\x02\x1D\x1F\x1E\x11\x16\x0F]'),
        '',
      );

  /// mIRC colour palette. Index 0xff means "default foreground".
  static const List<int> palette = <int>[
    0xFFFFFF,
    0x000000,
    0x00007F,
    0x009300,
    0xFF0000,
    0x7F0000,
    0x9C009C,
    0xFC7F00,
    0xFFFF00,
    0x00FC00,
    0x00FFFF,
    0x0000FC,
    0xFF00FF,
    0x7F7F7F,
    0xD2D2D2,
    0xFFFFFF,
  ];

  /// Resolves a colour index into an ARGB value; 16..98 get a stable hue taken
  /// from the classic mIRC extended palette ordering.
  static int resolveColor(int index, {int fallback = 0xFFFFFFFF}) {
    if (index >= 0 && index < palette.length) return 0xFF000000 | palette[index];
    if (index >= 16 && index <= 98) {
      final step = index - 16;
      final hue = (step * 360 / 83) % 360;
      return _hslToArgb(hue, 0.55, 0.62);
    }
    return fallback;
  }

  static int _hslToArgb(double hue, double saturation, double lightness) {
    final c = (1 - (2 * lightness - 1).abs()) * saturation;
    final x = c * (1 - ((hue / 60) % 2 - 1).abs());
    final m = lightness - c / 2;
    double r = 0;
    double g = 0;
    double b = 0;
    if (hue < 60) {
      r = c;
      g = x;
    } else if (hue < 120) {
      r = x;
      g = c;
    } else if (hue < 180) {
      g = c;
      b = x;
    } else if (hue < 240) {
      g = x;
      b = c;
    } else if (hue < 300) {
      r = x;
      b = c;
    } else {
      r = c;
      b = x;
    }
    int channel(double value) => ((value + m) * 255).round().clamp(0, 255);
    return 0xFF000000 | (channel(r) << 16) | (channel(g) << 8) | channel(b);
  }
}
