/// RPL_ISUPPORT (005) parsing.
library;

/// Channel membership prefix mapping from `PREFIX=(qaohv)~&@%+`.
class PrefixSpec {
  const PrefixSpec({required this.modes, required this.symbols});

  final List<String> modes;
  final List<String> symbols;

  static const PrefixSpec fallback = PrefixSpec(modes: ['o', 'v'], symbols: ['@', '+']);

  factory PrefixSpec.parse(String? raw) {
    if (raw == null) return fallback;
    final open = raw.indexOf('(');
    final close = raw.indexOf(')', open + 1);
    if (open < 0 || close < 0 || close == raw.length - 1) return fallback;
    final modes = raw.substring(open + 1, close).split('');
    final symbols = raw.substring(close + 1).split('');
    if (modes.isEmpty || modes.length != symbols.length) return fallback;
    return PrefixSpec(modes: modes, symbols: symbols);
  }

  bool get isEmpty => symbols.isEmpty;

  String? symbolForMode(String mode) {
    final index = modes.indexOf(mode);
    return index < 0 ? null : symbols[index];
  }

  /// Highest-priority prefix symbol for a set of modes.
  String symbolForModes(Iterable<String> modes) {
    for (var i = 0; i < this.modes.length; i++) {
      if (modes.contains(this.modes[i])) return symbols[i];
    }
    return '';
  }

  /// Rank of a mode: 0 is the highest privilege.
  int rankOfMode(String mode) {
    final index = modes.indexOf(mode);
    return index < 0 ? modes.length : index;
  }

  String stripPrefixes(String nick) {
    var result = nick;
    while (result.isNotEmpty && symbols.contains(result[0])) {
      result = result.substring(1);
    }
    return result;
  }

  Set<String> modesOf(String nick) {
    final found = <String>{};
    for (var i = 0; i < nick.length; i++) {
      final index = symbols.indexOf(nick[i]);
      if (index < 0) break;
      found.add(modes[index]);
    }
    return found;
  }

  /// Sorts members by privilege then alphabetically.
  int compare(String a, String b) {
    final rankA = _rank(a);
    final rankB = _rank(b);
    if (rankA != rankB) return rankA - rankB;
    return a.toLowerCase().compareTo(b.toLowerCase());
  }

  int _rank(String nick) {
    if (nick.isEmpty) return modes.length;
    final index = symbols.indexOf(nick[0]);
    return index < 0 ? modes.length : index;
  }
}

/// Case folding rules advertised by `CASEMAPPING`.
class CaseMapping {
  const CaseMapping._();

  static String fold(String value, String mapping) {
    switch (mapping) {
      case 'ascii':
        return _asciiFold(value);
      case 'strict-rfc1459':
        return _rfc1459Fold(value, strict: true);
      case 'rfc1459':
      default:
        return _rfc1459Fold(value, strict: false);
    }
  }

  static String _asciiFold(String value) {
    final buffer = StringBuffer();
    for (final rune in value.runes) {
      if (rune >= 0x41 && rune <= 0x5A) {
        buffer.writeCharCode(rune + 0x20);
      } else {
        buffer.writeCharCode(rune);
      }
    }
    return buffer.toString();
  }

  static String _rfc1459Fold(String value, {required bool strict}) {
    final buffer = StringBuffer();
    for (final rune in value.runes) {
      if (rune >= 0x41 && rune <= 0x5A) {
        buffer.writeCharCode(rune + 0x20);
      } else if (rune == 0x5B) {
        buffer.writeCharCode(0x7B); // [
      } else if (rune == 0x5D) {
        buffer.writeCharCode(0x7D); // ]
      } else if (rune == 0x5C) {
        buffer.writeCharCode(0x7C); // backslash
      } else if (!strict && rune == 0x7E) {
        buffer.writeCharCode(0x5E); // ~
      } else {
        buffer.writeCharCode(rune);
      }
    }
    return buffer.toString();
  }
}

/// Parsed view over the ISUPPORT token map for one connection.
class Isupport {
  Isupport();

  final Map<String, String?> tokens = <String, String?>{};

  /// Folds advertisement tokens into the accumulated map.
  void absorb(Iterable<String> advertisement) {
    for (var token in advertisement) {
      if (token.isEmpty) continue;
      if (token.startsWith(':')) token = token.substring(1);
      if (token.isEmpty || token == 'are' || token == 'supported') continue;
      final equals = token.indexOf('=');
      if (equals < 0) {
        tokens[token.toUpperCase()] = null;
      } else {
        tokens[token.substring(0, equals).toUpperCase()] = token.substring(equals + 1);
      }
    }
  }

  String? operator [](String key) => tokens[key.toUpperCase()];

  bool has(String key) => tokens.containsKey(key.toUpperCase());

  /// Channel type prefixes, `#` and `&` by default.
  List<String> get channelTypes {
    final raw = this['CHANTYPES'] ?? '#&';
    return raw.isEmpty ? const ['#'] : raw.split('');
  }

  bool isChannel(String target) =>
      target.isNotEmpty && channelTypes.contains(target[0]);

  PrefixSpec get prefixes => PrefixSpec.parse(this['PREFIX']);

  String get network => this['NETWORK'] ?? '';

  String get casemapping => this['CASEMAPPING'] ?? 'rfc1459';

  int get maxChannels => int.tryParse(this['MAXCHANNELS'] ?? '') ?? 0;

  int get maxNickLength => int.tryParse(this['NICKLEN'] ?? '') ?? 16;

  /// Fold a nick or channel name for map keys.
  String fold(String value) => CaseMapping.fold(value, casemapping);

  /// Mode letters that are always followed by a parameter.
  Set<String> get typeBModes {
    final raw = this['CHANMODES'];
    if (raw == null) return const {'k'};
    final groups = raw.split(',');
    return groups.length > 1 ? groups[1].split('').toSet() : const {'k'};
  }

  static const List<String> defaultSupportTokens = [
    'NETWORK',
    'PREFIX',
    'CHANTYPES',
    'CHANMODES',
    'CASEMAPPING',
    'NICKLEN',
    'MAXCHANNELS',
  ];
}
