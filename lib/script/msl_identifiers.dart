/// Identifier resolution and the `$`/`%` substitution pass.
library;

import 'dart:math' as math;

import 'package:intl/intl.dart';

import 'msl_context.dart';
import 'msl_host.dart';

class MslValues {
  const MslValues._();

  /// Expands `$identifiers`, `$1-` parameters and `%variables` in [input].
  static String substitute(String input, MslContext ctx, {int depth = 0}) {
    if (!input.contains(r'$') && !input.contains('%')) return input;
    if (depth > 12) return input;
    final buffer = StringBuffer();
    var index = 0;
    while (index < input.length) {
      final char = input[index];
      if (char == r'$') {
        final parsed = _parseDollar(input, index, ctx, depth);
        if (parsed == null) {
          buffer.write(char);
          index++;
          continue;
        }
        buffer.write(parsed.value);
        index = parsed.next;
        continue;
      }
      if (char == '%') {
        final parsed = _parseVariable(input, index, ctx);
        if (parsed == null) {
          buffer.write(char);
          index++;
          continue;
        }
        buffer.write(parsed.value);
        index = parsed.next;
        continue;
      }
      buffer.write(char);
      index++;
    }
    return buffer.toString();
  }

  static ({String value, int next})? _parseDollar(
    String input,
    int start,
    MslContext ctx,
    int depth,
  ) {
    var index = start + 1;
    if (index >= input.length) return null;

    // `$1`, `$2`, `$1-`, `$0`
    if (RegExp(r'[0-9]').hasMatch(input[index])) {
      var end = index;
      while (end < input.length && RegExp(r'[0-9]').hasMatch(input[end])) {
        end++;
      }
      final number = int.parse(input.substring(index, end));
      if (end < input.length && input[end] == '-') {
        final from = number <= 1 ? 1 : number;
        final remaining = <String>[];
        for (var i = from; i <= ctx.params.length; i++) {
          remaining.add(ctx.param(i));
        }
        return (value: remaining.join(' '), next: end + 1);
      }
      if (number == 0) return (value: '${ctx.params.length}', next: end);
      return (value: ctx.param(number), next: end);
    }

    var end = index;
    while (end < input.length && RegExp(r'[A-Za-z0-9_]').hasMatch(input[end])) {
      end++;
    }
    if (end == index) {
      // `$+` concatenation operator with no name.
      if (input[index] == '+') {
        var cursor = index + 1;
        if (cursor < input.length && input[cursor] == '(') {
          final args = _readBalanced(input, cursor);
          if (args == null) return (value: r'$+', next: cursor);
          final parts = splitArgs(args.content)
              .map((arg) => substitute(arg, ctx, depth: depth + 1))
              .join();
          return (value: parts, next: args.next);
        }
        return (value: '', next: cursor);
      }
      return null;
    }

    var name = input.substring(index, end);
    // `$+` may also be followed by a name-less form; `$+(...)` handled above.
    String? rawArgs;
    if (end < input.length && input[end] == '(') {
      final args = _readBalanced(input, end);
      if (args == null) return (value: '', next: input.length);
      rawArgs = args.content;
      end = args.next;
    }

    final properties = <String>[];
    while (end < input.length && input[end] == '.') {
      var propEnd = end + 1;
      while (propEnd < input.length && RegExp(r'[A-Za-z0-9_]').hasMatch(input[propEnd])) {
        propEnd++;
      }
      if (propEnd == end + 1) break;
      var property = input.substring(end + 1, propEnd);
      end = propEnd;
      if (end < input.length && input[end] == '(') {
        final args = _readBalanced(input, end);
        if (args == null) break;
        property = '$property(${substitute(args.content, ctx, depth: depth + 1)})';
        end = args.next;
      }
      properties.add(property);
    }

    ctx.tick();
    final value = MslIdentifiers.evaluate(
      name,
      rawArgs,
      properties,
      ctx,
      depth: depth,
    );
    return (value: value, next: end);
  }

  static ({String value, int next})? _parseVariable(String input, int start, MslContext ctx) {
    var end = start + 1;
    if (end < input.length && input[end] == '{') {
      final close = input.indexOf('}', end);
      if (close < 0) return null;
      final name = input.substring(end + 1, close);
      return (value: ctx.variable(name), next: close + 1);
    }
    while (end < input.length && RegExp(r'[A-Za-z0-9_#]').hasMatch(input[end])) {
      end++;
    }
    if (end == start + 1) return null;
    return (value: ctx.variable(input.substring(start + 1, end)), next: end);
  }

  static ({String content, int next})? _readBalanced(String input, int openIndex) {
    var depth = 0;
    var quote = false;
    for (var i = openIndex; i < input.length; i++) {
      final char = input[i];
      if (char == '"') quote = !quote;
      if (quote) continue;
      if (char == '(') depth++;
      if (char == ')') {
        depth--;
        if (depth == 0) {
          return (content: input.substring(openIndex + 1, i), next: i + 1);
        }
      }
    }
    return null;
  }

  /// Splits an argument list on commas that are not nested in parentheses or
  /// quotes.
  static List<String> splitArgs(String raw) {
    if (raw.isEmpty) return const <String>[];
    final out = <String>[];
    final buffer = StringBuffer();
    var depth = 0;
    var quote = false;
    for (var i = 0; i < raw.length; i++) {
      final char = raw[i];
      if (char == '"') {
        quote = !quote;
        continue;
      }
      if (!quote) {
        if (char == '(') depth++;
        if (char == ')' && depth > 0) depth--;
        if (char == ',' && depth == 0) {
          out.add(buffer.toString());
          buffer.clear();
          continue;
        }
      }
      buffer.write(char);
    }
    out.add(buffer.toString());
    return out;
  }
}

class MslIdentifiers {
  const MslIdentifiers._();

  static final Set<String> _warned = <String>{};

  static String evaluate(
    String rawName,
    String? rawArgs,
    List<String> properties,
    MslContext ctx, {
    int depth = 0,
  }) {
    final name = rawName.toLowerCase();
    final args = rawArgs == null
        ? const <String>[]
        : MslValues.splitArgs(MslValues.substitute(rawArgs, ctx, depth: depth + 1));
    final host = ctx.runtime.host;

    String arg(int index, [String fallback = '']) => index < args.length ? args[index] : fallback;
    int intArg(int index, [int fallback = 0]) => int.tryParse(arg(index)) ?? fallback;

    String base;
    switch (name) {
      case 'nick':
        base = ctx.nick.isEmpty ? host.myNick : ctx.nick;
      case 'chan':
        base = ctx.chan ?? '';
      case 'target':
        base = ctx.event?.target ?? ctx.chan ?? '';
      case 'me':
        base = host.myNick;
      case 'network':
        base = host.networkName;
      case 'server':
        base = host.serverName;
      case 'port':
        base = '${host.serverPort}';
      case 'address':
      case 'fulladdress':
        base = ctx.address.isEmpty ? host.addressOf(ctx.nick) : ctx.address;
      case 'site':
      case 'host':
        final address = ctx.address.isEmpty ? host.addressOf(ctx.nick) : ctx.address;
        final at = address.indexOf('@');
        base = at < 0 ? address : address.substring(at + 1);
      case 'mode':
        base = host.channelModes(arg(0, ctx.chan ?? ''));
      case 'active':
        base = host.activeWindow ?? '';
      case 'comchan':
        final nick = arg(0, ctx.nick);
        final index = intArg(1, 1);
        final shared = host.channelsWithNick(nick);
        base = index >= 1 && index <= shared.length ? shared[index - 1] : '';
      case 'len':
        base = '${arg(0).length}';
      case 'left':
        base = _left(arg(0), intArg(1));
      case 'right':
        base = _right(arg(0), intArg(1));
      case 'mid':
        base = _mid(arg(0), intArg(1), args.length > 2 ? intArg(2) : null);
      case 'upper':
        base = arg(0).toUpperCase();
      case 'lower':
        base = arg(0).toLowerCase();
      case 'pos':
        base = '${_pos(arg(0), arg(1), intArg(2, 1))}';
      case 'remove':
        base = arg(0).replaceAll(arg(1), '');
      case 'replace':
        base = _replace(arg(0), args.skip(1).toList());
      case 'replaceex':
        base = _replaceExact(arg(0), args.skip(1).toList());
      case 'strip':
        base = _strip(arg(0));
      case 'count':
        base = '${_count(arg(0), arg(1))}';
      case 'gettok':
        base = _getTok(arg(0), arg(1), _delimiter(arg(2, ' ')));
      case 'addtok':
        base = _addTok(arg(0), arg(1), _delimiter(arg(2, ' ')));
      case 'remtok':
        base = _remTok(
          arg(0),
          arg(1),
          _delimiter(arg(2, ' ')),
          args.length > 3 ? intArg(3) : 0,
        );
      case 'reptok':
        base = _repTok(
          arg(0),
          arg(1),
          arg(2),
          _delimiter(arg(3, ' ')),
          args.length > 4 ? intArg(4) : 0,
        );
      case 'istok':
        base = _isTok(arg(0), arg(1), _delimiter(arg(2, ' '))) ? '1' : '0';
      case 'sorttok':
        base = _sortTok(
          arg(0),
          _delimiter(arg(1, ' ')),
          args.length > 2 ? arg(2) : '',
        );
      case 'ial':
        base = _ial(host, arg(0), intArg(1, 1));
      case 'ialchan':
        base = _ialchan(host, arg(0), arg(1), intArg(2, 1));
      case 'time':
        base = _time(args.isEmpty ? null : arg(0));
      case 'date':
        base = _date(args.isEmpty ? null : arg(0));
      case 'ctime':
        base = '${DateTime.now().millisecondsSinceEpoch ~/ 1000}';
      case 'duration':
        base = _duration(intArg(0));
      case 'rand':
      case 'r':
        base = _rand(args);
      case 'read':
        base = host.readScriptFile(arg(0), line: args.length > 1 ? _readLine(arg(1)) : null) ?? '';
      case 'null':
        base = '';
      case 'true':
        base = '1';
      case 'false':
        base = '0';
      case 'chr':
        final code = intArg(0);
        base = code > 0 && code < 0x110000 ? String.fromCharCode(code) : '';
      case 'asc':
        base = arg(0).isEmpty ? '0' : '${arg(0).codeUnitAt(0)}';
      case 'abs':
        base = '${intArg(0).abs()}';
      case 'calc':
        base = _formatNumber(_Calc(rawArgs == null ? '' : MslValues.substitute(rawArgs, ctx)).evaluate());
      case 'iif':
        base = _iif(args, ctx);
      case 'regsub':
        base = _regsub(args, ctx, _rawArgument(rawArgs, 3));
      case 'regex':
        base = _regex(arg(0), arg(1));
      case 'eval':
        base = MslValues.substitute(arg(0), ctx, depth: depth + 1);
      case 'color':
        final index = intArg(0, 99);
        base = '\x03${index.toString().padLeft(2, '0')}';
      case 'style':
        base = _style(intArg(0));
      default:
        final alias = ctx.runtime.findAlias(name);
        if (alias != null) {
          final value = ctx.runtime.runAlias(name, args, ctx, channel: ctx.channel);
          return value ?? '';
        }
        if (_warned.add(name)) {
          ctx.runtime.log.add(
            MslLogLevel.warning,
            ctx.scriptName,
            'unsupported identifier \$$rawName — returning \$null',
          );
        }
        return '';
    }

    // Property access, e.g. `$chan(1).topic`.
    var result = base;
    for (final property in properties) {
      result = _applyProperty(property, name, intArg, ctx, host, result);
    }
    return result;
  }

  static String _applyProperty(
    String property,
    String identifier,
    int Function(int, [int]) intArg,
    MslContext ctx,
    MslHost host,
    String current,
  ) {
    final dot = property.indexOf('(');
    final key = (dot < 0 ? property : property.substring(0, dot)).toLowerCase();
    final arg = dot < 0 ? '' : property.substring(dot + 1, property.length - 1);
    switch (key) {
      case 'topic':
        if (identifier == 'chan') {
          final channels = host.channels();
          final index = intArg(0, 1);
          if (index >= 1 && index <= channels.length) return host.topic(channels[index - 1]);
        }
        return host.topic(arg.isEmpty ? (ctx.chan ?? '') : arg);
      case 'mode':
        return host.channelModes(arg.isEmpty ? (ctx.chan ?? '') : arg);
      case 'account':
        if (identifier == 'nick' && arg.isEmpty) {
          return host.account(ctx.nick) ?? '';
        }
        return host.account(arg) ?? '';
      case 'nick':
        return current;
      default:
        return current;
    }
  }

  // ---------------------------------------------------------------------------
  // String helpers
  // ---------------------------------------------------------------------------

  /// mSL accepts a delimiter as a literal or as its character code (`32`).
  static String _delimiter(String value) {
    if (value.isEmpty) return ' ';
    final code = int.tryParse(value);
    if (code != null && code > 0 && code < 0x110000) return String.fromCharCode(code);
    return value;
  }

  static String _left(String value, int count) {
    if (count <= 0) return '';
    return count >= value.length ? value : value.substring(0, count);
  }

  static String _right(String value, int count) {
    if (count <= 0) return '';
    return count >= value.length ? value : value.substring(value.length - count);
  }

  static String _mid(String value, int start, int? count) {
    if (start < 1) start = 1;
    if (start > value.length) return '';
    final from = start - 1;
    if (count == null) return value.substring(from);
    if (count <= 0) return '';
    final to = math.min(value.length, from + count);
    return value.substring(from, to);
  }

  static int _pos(String value, String needle, int start) {
    if (needle.isEmpty) return 0;
    final from = (start - 1).clamp(0, value.length);
    return value.indexOf(needle, from) + 1;
  }

  static String _replace(String value, List<String> pairs) {
    var result = value;
    for (var i = 0; i + 1 < pairs.length; i += 2) {
      result = result.replaceAll(pairs[i], pairs[i + 1]);
    }
    return result;
  }

  static String _replaceExact(String value, List<String> pairs) {
    var result = value;
    for (var i = 0; i + 1 < pairs.length; i += 2) {
      if (result == pairs[i]) result = pairs[i + 1];
    }
    return result;
  }

  static String _strip(String value) {
    return value.replaceAll(RegExp('[\x02\x1D\x1F\x1E\x11\x16\x0F]'), '').replaceAll(
          RegExp('\x03[0-9]{0,2}(,[0-9]{1,2})?'),
          '',
        );
  }

  static int _count(String value, String needle) {
    if (needle.isEmpty) return 0;
    return needle.allMatches(value).length;
  }

  static String _getTok(String value, String range, String delimiter) {
    if (delimiter.isEmpty) return '';
    final tokens = value.split(delimiter);
    final dash = range.indexOf('-');
    if (dash > 0) {
      final from = int.tryParse(range.substring(0, dash)) ?? 1;
      final to = int.tryParse(range.substring(dash + 1)) ?? tokens.length;
      final start = math.max(1, from);
      final end = math.min(tokens.length, to);
      if (start > end) return '';
      return tokens.sublist(start - 1, end).join(delimiter);
    }
    final index = int.tryParse(range) ?? 1;
    final resolved = index < 0 ? tokens.length + index + 1 : index;
    if (resolved < 1 || resolved > tokens.length) return '';
    return tokens[resolved - 1];
  }

  static String _addTok(String value, String token, String delimiter) {
    if (token.isEmpty || value.split(delimiter).contains(token)) return value;
    if (value.isEmpty) return token;
    return '$value$delimiter$token';
  }

  static String _remTok(String value, String token, String delimiter, int occurrence) {
    final tokens = value.split(delimiter);
    var removed = 0;
    final kept = <String>[];
    for (final candidate in tokens) {
      if (candidate == token && (occurrence == 0 || removed < occurrence)) {
        removed++;
        continue;
      }
      kept.add(candidate);
    }
    return kept.join(delimiter);
  }

  static String _repTok(
    String value,
    String find,
    String replacement,
    String delimiter,
    int occurrence,
  ) {
    final tokens = value.split(delimiter);
    var replaced = 0;
    for (var i = 0; i < tokens.length; i++) {
      if (tokens[i] == find && (occurrence == 0 || replaced < occurrence)) {
        tokens[i] = replacement;
        replaced++;
      }
    }
    return tokens.join(delimiter);
  }

  static bool _isTok(String value, String token, String delimiter) {
    if (value.isEmpty || token.isEmpty) return false;
    final pattern = RegExp(
      '^${token.split('*').map(RegExp.escape).join('.*')}\$',
      caseSensitive: false,
    );
    return value.split(delimiter).any(pattern.hasMatch);
  }

  static String _sortTok(String value, String delimiter, String flags) {
    final tokens = value.split(delimiter);
    final numeric = flags.contains('n');
    final reverse = flags.contains('r');
    final unique = flags.contains('u');
    if (numeric) {
      tokens.sort((a, b) {
        final left = int.tryParse(a) ?? 0;
        final right = int.tryParse(b) ?? 0;
        return left.compareTo(right);
      });
    } else {
      tokens.sort((a, b) => a.compareTo(b));
    }
    var result = unique ? tokens.toSet().toList() : tokens;
    if (unique) {
      result.sort(numeric
          ? (a, b) => (int.tryParse(a) ?? 0).compareTo(int.tryParse(b) ?? 0)
          : (a, b) => a.compareTo(b));
    }
    if (reverse) result = result.reversed.toList();
    return result.join(delimiter);
  }

  static String _ial(MslHost host, String mask, int index) {
    final matches = <String>[];
    for (final channel in host.channels()) {
      for (final nick in host.members(channel)) {
        if (_nickMaskMatch(mask, nick)) {
          final address = host.addressOf(nick);
          if (address.isNotEmpty) matches.add(address);
        }
      }
    }
    final unique = matches.toSet().toList();
    return index >= 1 && index <= unique.length ? unique[index - 1] : '';
  }

  static String _ialchan(MslHost host, String mask, String channel, int index) {
    final matches = <String>[];
    for (final nick in host.members(channel)) {
      if (_nickMaskMatch(mask, nick)) {
        final address = host.addressOf(nick);
        if (address.isNotEmpty) matches.add(address);
      }
    }
    return index >= 1 && index <= matches.length ? matches[index - 1] : '';
  }

  static bool _nickMaskMatch(String mask, String nick) {
    if (mask.isEmpty || mask == '*') return true;
    final pattern = RegExp(
      '^${mask.split('*').map(RegExp.escape).join('.*')}\$',
      caseSensitive: false,
    );
    return pattern.hasMatch(nick);
  }

  static String _time(String? format) {
    final now = DateTime.now();
    if (format == null || format.trim().isEmpty) {
      return DateFormat('HH:mm:ss').format(now);
    }
    return _formatDate(now, format);
  }

  static String _date(String? format) {
    final now = DateTime.now();
    if (format == null || format.trim().isEmpty) {
      return DateFormat('EEE MMM d yyyy').format(now);
    }
    return _formatDate(now, format);
  }

  static String _formatDate(DateTime value, String format) {
    // mSL uses placeholders such as `ddd mmm dd yyyy`; accept both those and
    // Intl patterns so ordinary scripts work.
    var pattern = format
        .replaceAll('ddd', 'EEE')
        .replaceAll('mmm', 'MMM')
        .replaceAll('dddd', 'EEEE')
        .replaceAll('mmmm', 'MMMM')
        .replaceAll('yyyy', 'yyyy')
        .replaceAll('yy', 'yy')
        .replaceAll('dd', 'dd')
        .replaceAll('HH', 'HH')
        .replaceAll('nn', 'mm')
        .replaceAll('ss', 'ss');
    try {
      return DateFormat(pattern).format(value);
    } catch (_) {
      return format;
    }
  }

  static String _duration(int seconds) {
    if (seconds <= 0) return '0secs';
    var remaining = seconds;
    final parts = <String>[];
    final days = remaining ~/ 86400;
    if (days > 0) {
      parts.add('${days}day${days == 1 ? '' : 's'}');
      remaining -= days * 86400;
    }
    final hours = remaining ~/ 3600;
    if (hours > 0) {
      parts.add('${hours}hr${hours == 1 ? '' : 's'}');
      remaining -= hours * 3600;
    }
    final minutes = remaining ~/ 60;
    if (minutes > 0) {
      parts.add('${minutes}min${minutes == 1 ? '' : 's'}');
      remaining -= minutes * 60;
    }
    if (remaining > 0) parts.add('${remaining}sec${remaining == 1 ? '' : 's'}');
    return parts.join(' ');
  }

  static String _rand(List<String> args) {
    final random = math.Random();
    if (args.length >= 2) {
      final low = int.tryParse(args[0]) ?? 0;
      final high = int.tryParse(args[1]) ?? 0;
      final min = math.min(low, high);
      final max = math.max(low, high);
      return '${min + random.nextInt(max - min + 1)}';
    }
    final pool = args.isEmpty || args[0].isEmpty ? 'abcdefghijklmnopqrstuvwxyz0123456789' : args[0];
    return pool[random.nextInt(pool.length)];
  }

  static int? _readLine(String selector) {
    final trimmed = selector.trim().toLowerCase();
    if (trimmed == 'w') return null;
    return int.tryParse(trimmed);
  }

  static String _formatNumber(double value) {
    if (value == value.roundToDouble() && value.abs() < 1e15) {
      return '${value.toInt()}';
    }
    return value.toString();
  }

  static String _iif(List<String> args, MslContext ctx) {
    if (args.length < 2) return '';
    final condition = args[0];
    final truthy = _evalConditionValue(condition, ctx);
    return truthy ? args[1] : (args.length > 2 ? args[2] : '');
  }

  static bool _evalConditionValue(String raw, MslContext ctx) {
    final text = raw.trim();
    if (text.isEmpty) return false;
    // Re-use the comparison engine from the command interpreter.
    return ctx.runtime.evaluateCondition(text, ctx);
  }

  /// The raw (unsubstituted) nth argument, for identifiers that name a
  /// variable to write into.
  static String _rawArgument(String? rawArgs, int index) {
    if (rawArgs == null) return '';
    final parts = MslValues.splitArgs(rawArgs);
    return index < parts.length ? parts[index].trim() : '';
  }

  static String _regsub(List<String> args, MslContext ctx, String rawTarget) {
    if (args.length < 3) return '';
    final text = args[0];
    final pattern = args[1];
    final replacement = args[2];
    final target = rawTarget.isNotEmpty
        ? rawTarget
        : (args.length > 3 ? args[3] : '');
    try {
      final result = text.replaceAll(RegExp(pattern), replacement);
      if (target.isNotEmpty) {
        final variable = target.replaceFirst(RegExp(r'^[%&]'), '');
        ctx.setLocal(variable, result);
      }
      return '${RegExp(pattern).allMatches(text).length}';
    } catch (_) {
      return '0';
    }
  }

  static String _regex(String pattern, String text) {
    try {
      final match = RegExp(pattern).firstMatch(text);
      return match?.group(0) ?? '';
    } catch (_) {
      return '';
    }
  }

  static String _style(int index) {
    switch (index) {
      case 1:
        return '\x02';
      case 2:
        return '\x1D';
      case 3:
        return '\x1F';
      case 4:
        return '\x16';
      case 5:
        return '\x1E';
      case 6:
        return '\x11';
      case 0:
      default:
        return '\x0F';
    }
  }
}

/// Small arithmetic evaluator for `$calc`.
class _Calc {
  _Calc(this.source);

  final String source;
  int _index = 0;

  double evaluate() {
    if (source.trim().isEmpty) return 0;
    _index = 0;
    final value = _expression();
    return value;
  }

  double _expression() {
    var value = _term();
    while (true) {
      _skipSpaces();
      if (_peek() == '+') {
        _index++;
        value += _term();
      } else if (_peek() == '-') {
        _index++;
        value -= _term();
      } else {
        return value;
      }
    }
  }

  double _term() {
    var value = _factor();
    while (true) {
      _skipSpaces();
      final char = _peek();
      if (char == '*') {
        _index++;
        value *= _factor();
      } else if (char == '/') {
        _index++;
        final divisor = _factor();
        value = divisor == 0 ? 0 : value / divisor;
      } else if (char == '%') {
        _index++;
        final divisor = _factor();
        value = divisor == 0 ? 0 : value % divisor;
      } else {
        return value;
      }
    }
  }

  double _factor() {
    _skipSpaces();
    final char = _peek();
    if (char == '-') {
      _index++;
      return -_factor();
    }
    if (char == '+') {
      _index++;
      return _factor();
    }
    if (char == '(') {
      _index++;
      final value = _expression();
      _skipSpaces();
      if (_peek() == ')') _index++;
      return value;
    }
    var start = _index;
    while (_index < source.length && RegExp(r'[0-9.]').hasMatch(source[_index])) {
      _index++;
    }
    if (start == _index) return 0;
    return double.tryParse(source.substring(start, _index)) ?? 0;
  }

  String? _peek() => _index < source.length ? source[_index] : null;

  void _skipSpaces() {
    while (_index < source.length && source[_index] == ' ') {
      _index++;
    }
  }
}
