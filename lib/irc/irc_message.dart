/// IRCv3 message codec: tags, prefix, command and parameters.
///
/// This is the only place the raw IRC wire syntax is interpreted. Everything
/// above the transport works with [IrcMessage] instances.
library;

/// Escaping rules for IRCv3 message tag values.
///
/// See <https://ircv3.net/specs/extensions/message-tags#escaping-values>.
class IrcTagCodec {
  const IrcTagCodec._();

  /// Parses the content of a tag section (without the leading `@`).
  static Map<String, String?> parse(String raw) {
    final tags = <String, String?>{};
    if (raw.isEmpty) return tags;
    for (final chunk in raw.split(';')) {
      if (chunk.isEmpty) continue;
      final separator = chunk.indexOf('=');
      if (separator < 0) {
        tags[chunk] = null;
        continue;
      }
      final key = chunk.substring(0, separator);
      if (key.isEmpty) continue;
      tags[key] = unescapeValue(chunk.substring(separator + 1));
    }
    return tags;
  }

  /// Serializes tags into the wire form, including the leading `@`.
  static String encode(Map<String, String?> tags) {
    final buffer = StringBuffer();
    var empty = true;
    tags.forEach((key, value) {
      if (key.isEmpty) return;
      buffer
        ..write(empty ? '@' : ';')
        ..write(key);
      empty = false;
      if (value != null) {
        buffer
          ..write('=')
          ..write(escapeValue(value));
      }
    });
    return buffer.toString();
  }

  static String escapeValue(String value) {
    final buffer = StringBuffer();
    for (final rune in value.runes) {
      switch (rune) {
        case 0x5C: // backslash
          buffer.write(r'\\');
        case 0x3B: // ;
          buffer.write(r'\:');
        case 0x20: // space
          buffer.write(r'\s');
        case 0x0D: // CR
          buffer.write(r'\r');
        case 0x0A: // LF
          buffer.write(r'\n');
        default:
          buffer.writeCharCode(rune);
      }
    }
    return buffer.toString();
  }

  static String unescapeValue(String value) {
    if (!value.contains(r'\')) return value;
    final buffer = StringBuffer();
    for (var i = 0; i < value.length; i++) {
      final char = value[i];
      if (char != r'\' || i == value.length - 1) {
        buffer.write(char);
        continue;
      }
      final next = value[++i];
      switch (next) {
        case ':':
          buffer.write(';');
        case 's':
          buffer.write(' ');
        case r'\':
          buffer.write(r'\');
        case 'r':
          buffer.write('\r');
        case 'n':
          buffer.write('\n');
        default:
          buffer.write(next);
      }
    }
    return buffer.toString();
  }
}

/// A single parsed IRC protocol line.
class IrcMessage {
  const IrcMessage({
    this.tags = const {},
    this.prefix,
    required this.command,
    this.params = const [],
  });

  final Map<String, String?> tags;
  final String? prefix;

  /// Command verb or three digit numeric, upper-cased for verbs.
  final String command;
  final List<String> params;

  /// Parses one wire line. Returns null when the line carries no command.
  static IrcMessage? tryParse(String line) {
    var rest = line;
    if (rest.endsWith('\r')) {
      rest = rest.substring(0, rest.length - 1);
    }
    if (rest.isEmpty) return null;

    var tags = const <String, String?>{};
    if (rest.startsWith('@')) {
      final end = rest.indexOf(' ');
      if (end < 0) return null;
      tags = IrcTagCodec.parse(rest.substring(1, end));
      rest = rest.substring(end + 1).trimLeft();
    }

    String? prefix;
    if (rest.startsWith(':')) {
      final end = rest.indexOf(' ');
      if (end < 0) return null;
      prefix = rest.substring(1, end);
      rest = rest.substring(end + 1).trimLeft();
    }

    if (rest.isEmpty) return null;
    final space = rest.indexOf(' ');
    final String command;
    if (space < 0) {
      command = rest;
      rest = '';
    } else {
      command = rest.substring(0, space);
      rest = rest.substring(space + 1);
    }
    if (command.isEmpty) return null;

    final params = <String>[];
    while (rest.isNotEmpty) {
      if (rest.startsWith(' ')) {
        rest = rest.substring(1);
        continue;
      }
      if (rest.startsWith(':')) {
        params.add(rest.substring(1));
        rest = '';
        break;
      }
      final end = rest.indexOf(' ');
      if (end < 0) {
        params.add(rest);
        rest = '';
      } else {
        params.add(rest.substring(0, end));
        rest = rest.substring(end + 1);
      }
    }

    final isNumeric =
        command.length == 3 && command.codeUnits.every((c) => c >= 0x30 && c <= 0x39);
    return IrcMessage(
      tags: tags,
      prefix: prefix,
      command: isNumeric ? command : command.toUpperCase(),
      params: params,
    );
  }

  bool get isNumeric =>
      command.length == 3 && command.codeUnits.every((c) => c >= 0x30 && c <= 0x39);

  int? get numeric => isNumeric ? int.tryParse(command) : null;

  String? tag(String name) => tags[name];

  bool hasTag(String name) => tags.containsKey(name);

  String get prefixNick {
    final value = prefix;
    if (value == null || value.isEmpty) return '';
    final bang = value.indexOf('!');
    if (bang >= 0) return value.substring(0, bang);
    final at = value.indexOf('@');
    if (at >= 0) return value.substring(0, at);
    return value;
  }

  String? get prefixUser {
    final value = prefix;
    if (value == null) return null;
    final bang = value.indexOf('!');
    if (bang < 0) return null;
    final at = value.indexOf('@', bang);
    return at < 0 ? value.substring(bang + 1) : value.substring(bang + 1, at);
  }

  String? get prefixHost {
    final value = prefix;
    if (value == null) return null;
    final at = value.indexOf('@');
    return at < 0 ? null : value.substring(at + 1);
  }

  /// `<nick>!<user>@<host>` when all parts are known.
  String? get fullAddress {
    final host = prefixHost;
    if (host == null) return null;
    final user = prefixUser;
    return user == null ? '$prefixNick@$host' : '$prefixNick!$user@$host';
  }

  String param(int index, [String fallback = '']) =>
      index < params.length ? params[index] : fallback;

  String get trailing => params.isEmpty ? '' : params.last;

  /// Server supplied timestamp (`server-time`). Always UTC.
  DateTime? get serverTime => IrcTagCodecTime.parse(tags['time']);

  IrcMessage withTag(String name, String? value) {
    final copy = Map<String, String?>.of(tags);
    copy[name] = value;
    return IrcMessage(tags: copy, prefix: prefix, command: command, params: params);
  }

  /// Serializes back to one wire line (without CRLF).
  String toLine() {
    final buffer = StringBuffer();
    if (tags.isNotEmpty) {
      buffer
        ..write(IrcTagCodec.encode(tags))
        ..write(' ');
    }
    if (prefix != null && prefix!.isNotEmpty) {
      buffer
        ..write(':')
        ..write(prefix)
        ..write(' ');
    }
    buffer.write(command);
    for (var i = 0; i < params.length; i++) {
      final param = params[i];
      final isLast = i == params.length - 1;
      buffer.write(' ');
      if (isLast && (param.isEmpty || param.startsWith(':') || param.contains(' '))) {
        buffer.write(':$param');
      } else {
        buffer.write(param);
      }
    }
    return buffer.toString();
  }

  @override
  String toString() => toLine();
}

/// ISO-8601 parsing for the `server-time` tag.
class IrcTagCodecTime {
  const IrcTagCodecTime._();

  static DateTime? parse(String? value) {
    if (value == null || value.isEmpty) return null;
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return null;
    return parsed.isUtc ? parsed : parsed.toUtc();
  }

  static String format(DateTime time) => time.toUtc().toIso8601String();
}
