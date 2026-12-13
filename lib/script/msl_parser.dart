/// Parses mIRC script files (`.mrc`) into events and aliases.
///
/// Supported: `on <level>:<event>:<match>:<matchchan>:<body>`, `alias name {…}`
/// and `alias name …`, block bodies with `{ }`, `|` command separators, `;`
/// comments and multi-line constructs. `menu`, `dialog`, `ctcp` and `raw`
/// sections are recognised and skipped, which the compatibility document notes.
library;

import 'msl_ast.dart';

class MslParser {
  MslParser({required this.scriptId, required this.scriptName});

  final String scriptId;
  final String scriptName;

  final List<MslEventDef> _events = <MslEventDef>[];
  final List<MslAliasDef> _aliases = <MslAliasDef>[];
  final List<MslParseIssue> _issues = <MslParseIssue>[];

  ({List<MslEventDef> events, List<MslAliasDef> aliases, List<MslParseIssue> issues}) parse(
    String source,
  ) {
    _events.clear();
    _aliases.clear();
    _issues.clear();

    // Join continuation lines: a trailing `,` or `\` continues the statement.
    final rawLines = source.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
    final lines = <_SourceLine>[];
    var pending = <String>[];
    var pendingStart = 0;
    for (var i = 0; i < rawLines.length; i++) {
      var line = rawLines[i];
      final trimmed = line.trimLeft();
      if (trimmed.startsWith(';')) continue;
      final continues = _continues(line);
      if (continues) line = _stripContinuation(line);
      if (pending.isEmpty) pendingStart = i + 1;
      pending.add(line);
      if (!continues) {
        lines.add(_SourceLine(
          pending.join(' ').replaceAll(RegExp(r'  +'), ' '),
          pendingStart,
        ));
        pending = <String>[];
      }
    }
    if (pending.isNotEmpty) {
      lines.add(_SourceLine(
        pending.join(' ').replaceAll(RegExp(r'  +'), ' '),
        pendingStart,
      ));
    }

    var index = 0;
    while (index < lines.length) {
      final line = lines[index];
      final text = line.text.trim();
      if (text.isEmpty) {
        index++;
        continue;
      }
      final lower = text.toLowerCase();
      if (lower.startsWith('on ') && text.contains(':')) {
        index = _parseEvent(lines, index);
        continue;
      }
      if (lower.startsWith('alias ') || lower == 'alias') {
        index = _parseAlias(lines, index);
        continue;
      }
      if (lower.startsWith('menu ') ||
          lower.startsWith('dialog ') ||
          lower.startsWith('ctcp ') ||
          lower.startsWith('raw ') ||
          lower.startsWith('dde ') ||
          lower.startsWith('remote ') ||
          lower.startsWith('#')) {
        // Sections Frek does not implement; skip a block if one follows.
        index = _skipBlock(lines, index);
        continue;
      }
      // Bare command lines outside an event/alias are legal mSL "startup"
      // lines; store them as a START event so they still run.
      final body = _parseBody(lines, index, inlineText: null);
      _events.add(MslEventDef(
        level: '*',
        event: 'START',
        matchText: '*',
        matchChannel: '*',
        body: body.nodes,
        scriptId: scriptId,
        scriptName: scriptName,
        line: line.line,
      ));
      index = body.next;
    }

    return (events: _events, aliases: _aliases, issues: _issues);
  }

  bool _continues(String line) {
    final trimmed = line.trimRight();
    return trimmed.endsWith(',') || trimmed.endsWith('\\');
  }

  String _stripContinuation(String line) {
    final trimmed = line.trimRight();
    return trimmed.substring(0, trimmed.length - 1);
  }

  int _parseEvent(List<_SourceLine> lines, int index) {
    final line = lines[index];
    final trimmed = line.text.trim();
    final header = trimmed.substring(2); // drop "on"
    final parts = _splitEventHeader(header);
    if (parts == null) {
      _issues.add(MslParseIssue(line: line.line, message: 'malformed event header'));
      return _skipBlock(lines, index);
    }
    var level = parts.level.trim();
    var prefixed = false;
    if (level.startsWith('^')) {
      prefixed = true;
      level = level.substring(1);
    }
    if (level.isEmpty) level = '*';
    final event = parts.event.trim().toUpperCase();
    if (event.isEmpty) {
      _issues.add(MslParseIssue(line: line.line, message: 'event without a name'));
      return _skipBlock(lines, index);
    }
    final body = _parseBody(lines, index, inlineText: parts.body);
    _events.add(MslEventDef(
      level: level,
      event: event,
      matchText: parts.match.trim().isEmpty ? '*' : parts.match.trim(),
      matchChannel: parts.matchChannel.trim().isEmpty ? '*' : parts.matchChannel.trim(),
      body: body.nodes,
      scriptId: scriptId,
      scriptName: scriptName,
      line: line.line,
      prefixed: prefixed,
    ));
    return body.next;
  }

  /// `level:event:field:field:body`. Only the text events carry a matchtext
  /// field, so the header is split by the event's own arity and colons inside
  /// the body stay intact.
  ({String level, String event, String match, String matchChannel, String? body})?
      _splitEventHeader(String header) {
    final first = header.indexOf(':');
    if (first < 0) return null;
    final second = header.indexOf(':', first + 1);
    if (second < 0) return null;
    final level = header.substring(0, first);
    final event = header.substring(first + 1, second).trim().toUpperCase();
    final fieldCount = _textEvents.contains(event)
        ? 2
        : (_channelEvents.contains(event) ? 1 : 0);
    final fields = <String>[];
    var cursor = second + 1;
    var missing = false;
    for (var field = 0; field < fieldCount; field++) {
      final next = header.indexOf(':', cursor);
      if (next < 0) {
        missing = true;
        break;
      }
      fields.add(header.substring(cursor, next));
      cursor = next + 1;
    }
    final rest = cursor <= header.length ? header.substring(cursor) : '';
    if (fieldCount == 0) {
      return (
        level: level,
        event: event,
        match: '*',
        matchChannel: '*',
        body: header.substring(second + 1),
      );
    }
    if (missing && fields.isEmpty) return null;
    String field(int index) => index < fields.length ? fields[index] : '*';
    return (
      level: level,
      event: event,
      match: _textEvents.contains(event) ? field(0) : '*',
      matchChannel: _textEvents.contains(event) ? field(1) : field(0),
      body: missing && fields.length < fieldCount ? (rest.isEmpty ? null : rest) : rest,
    );
  }

  static const Set<String> _textEvents = <String>{
    'TEXT',
    'ACTION',
    'NOTICE',
    'SNOTICE',
    'INPUT',
  };

  /// Events whose single header field is the channel (or nick) they target.
  static const Set<String> _channelEvents = <String>{
    'JOIN',
    'PART',
    'KICK',
    'MODE',
    'TOPIC',
    'OPEN',
    'CLOSE',
    'INVITE',
    'BAN',
    'UNBAN',
    'OP',
    'DEOP',
    'VOICE',
    'DEVOICE',
    'SERVERMODE',
    'USERMODE',
  };

  int _parseAlias(List<_SourceLine> lines, int index) {
    final line = lines[index];
    var rest = line.text.trim().substring('alias'.length).trim();
    var local = false;
    while (rest.startsWith('-')) {
      final space = rest.indexOf(' ');
      if (space < 0) break;
      final flags = rest.substring(0, space);
      if (flags.contains('l')) local = true;
      rest = rest.substring(space + 1).trim();
    }
    final space = rest.indexOf(RegExp(r'[\s{]'));
    final name = (space < 0 ? rest : rest.substring(0, space)).trim();
    if (name.isEmpty) {
      _issues.add(MslParseIssue(line: line.line, message: 'alias without a name'));
      return index + 1;
    }
    final inline = space < 0 ? null : rest.substring(space).trim();
    final body = _parseBody(lines, index, inlineText: inline);
    _aliases.add(MslAliasDef(
      name: name.toLowerCase(),
      body: body.nodes,
      scriptId: scriptId,
      scriptName: scriptName,
      line: line.line,
      local: local,
    ));
    return body.next;
  }

  /// Parses a body that either starts with `{` on the header line or is inline.
  ({List<MslNode> nodes, int next}) _parseBody(
    List<_SourceLine> lines,
    int index, {
    required String? inlineText,
  }) {
    final header = lines[index];
    var remainder = (inlineText ?? '').trim();
    if (remainder.startsWith('{')) {
      final open = remainder.indexOf('{');
      final afterBrace = remainder.substring(open + 1).trim();
      final collected = <_SourceLine>[];
      if (afterBrace.isNotEmpty) {
        final opens = '{'.allMatches(afterBrace).length;
        final closes = '}'.allMatches(afterBrace).length;
        if (opens - closes <= -1) {
          // `{ ... }` finished on the header line itself.
          final closeAt = afterBrace.lastIndexOf('}');
          final before = afterBrace.substring(0, closeAt).trim();
          if (before.isNotEmpty) collected.add(_SourceLine(before, header.line));
          return (nodes: _parseStatements(collected), next: index + 1);
        }
        collected.add(_SourceLine(afterBrace, header.line));
      }
      var depth = 1;
      var cursor = index + 1;
      while (cursor < lines.length) {
        final line = lines[cursor];
        var text = line.text;
        // Track braces to find the matching close.
        final opens = '{'.allMatches(text).length;
        final closes = '}'.allMatches(text).length;
        if (depth + opens - closes <= 0) {
          final closeAt = text.lastIndexOf('}');
          final before = text.substring(0, closeAt).trim();
          if (before.isNotEmpty) collected.add(_SourceLine(before, line.line));
          depth = 0;
          cursor++;
          break;
        }
        depth += opens - closes;
        collected.add(line);
        cursor++;
      }
      if (depth != 0) {
        _issues.add(MslParseIssue(line: header.line, message: 'unclosed { block'));
      }
      return (nodes: _parseStatements(collected), next: cursor);
    }

    // Inline body: everything after the colon or alias name on this line.
    if (remainder.isEmpty) {
      // Body starts on the following line(s) until a non-indented section.
      final collected = <_SourceLine>[];
      var cursor = index + 1;
      while (cursor < lines.length) {
        final line = lines[cursor];
        final trimmed = line.text.trim();
        if (trimmed.isEmpty) {
          cursor++;
          continue;
        }
        final lower = trimmed.toLowerCase();
        if (lower.startsWith('on ') || lower.startsWith('alias ')) break;
        if (trimmed.startsWith('}')) break;
        collected.add(line);
        cursor++;
      }
      return (nodes: _parseStatements(collected), next: cursor);
    }
    return (
      nodes: _parseStatements(<_SourceLine>[_SourceLine(remainder, header.line)]),
      next: index + 1,
    );
  }

  int _skipBlock(List<_SourceLine> lines, int index) {
    var cursor = index;
    var depth = 0;
    var seenBrace = false;
    while (cursor < lines.length) {
      final text = lines[cursor].text;
      depth += '{'.allMatches(text).length;
      depth -= '}'.allMatches(text).length;
      if (text.contains('{')) seenBrace = true;
      cursor++;
      if (!seenBrace) return cursor;
      if (depth <= 0) return cursor;
    }
    return cursor;
  }

  // ---------------------------------------------------------------------------
  // Statement parsing
  // ---------------------------------------------------------------------------

  List<MslNode> _parseStatements(List<_SourceLine> lines) {
    final result = _StatementParser(lines, _issues).parseBlock(toEnd: true);
    return result;
  }
}

class _SourceLine {
  const _SourceLine(this.text, this.line);

  final String text;
  final int line;
}

class _StatementParser {
  _StatementParser(this.lines, this.issues);

  final List<_SourceLine> lines;
  final List<MslParseIssue> issues;
  int _index = 0;

  List<MslNode> parseBlock({required bool toEnd, bool stopAtBrace = false}) {
    final nodes = <MslNode>[];
    while (_index < lines.length) {
      final line = lines[_index];
      final text = line.text.trim();
      if (text.isEmpty) {
        _index++;
        continue;
      }
      if (stopAtBrace && text.startsWith('}')) {
        _index++;
        return nodes;
      }
      final lower = text.toLowerCase();
      if (lower.startsWith('if ')) {
        nodes.add(_parseIf());
        continue;
      }
      if (lower.startsWith('while ')) {
        nodes.add(_parseWhile());
        continue;
      }
      if (text.startsWith(':')) {
        nodes.add(MslLabelNode(text.substring(1).trim(), line: line.line));
        _index++;
        continue;
      }
      if (text.startsWith('}')) {
        _index++;
        if (!toEnd) return nodes;
        continue;
      }
      for (final command in _splitCommands(text)) {
        if (command.trim().isEmpty) continue;
        nodes.add(MslCommandNode(command.trim(), line: line.line));
      }
      _index++;
    }
    return nodes;
  }

  MslIfNode _parseIf() {
    final startLine = lines[_index].line;
    final branches = <({String condition, List<MslNode> body})>[];
    List<MslNode> elseBody = const <MslNode>[];

    while (_index < lines.length) {
      final line = lines[_index];
      var text = line.text.trim();
      final lower = text.toLowerCase();
      final isIf = lower.startsWith('if ');
      final isElseIf = lower.startsWith('elseif ');
      final isElse = lower == 'else' || lower.startsWith('else ');
      if (!isIf && !isElseIf && !isElse) break;
      // A fresh `if` after a closed block is a new statement, not a branch.
      if (isIf && branches.isNotEmpty) break;

      if (isElse) {
        final rest = text.substring(4).trim();
        if (rest.startsWith('{')) {
          final inline = _inlineBraceBody(rest);
          _index++;
          elseBody = inline != null
              ? _StatementParser(<_SourceLine>[_SourceLine(inline, line.line)], issues)
                  .parseBlock(toEnd: true)
              : _parseBraceBlock();
        } else if (rest.isEmpty) {
          _index++;
          elseBody = _parseImplicitBlock();
        } else {
          elseBody = <MslNode>[MslCommandNode(rest, line: line.line)];
          _index++;
        }
        break;
      }

      final keyword = isIf ? 'if' : 'elseif';
      text = text.substring(keyword.length).trim();
      final condition = _takeCondition(text);
      var rest = text.substring(_conditionLength(text)).trim();
      _index++;
      final body = <MslNode>[];
      if (rest.startsWith('{')) {
        final inline = _inlineBraceBody(rest);
        if (inline != null) {
          body.addAll(_StatementParser(<_SourceLine>[_SourceLine(inline, line.line)], issues).parseBlock(toEnd: true));
        } else {
          body.addAll(_parseBraceBlock());
        }
      } else if (rest.isEmpty) {
        body.addAll(_parseImplicitBlock());
      } else {
        body.add(MslCommandNode(rest, line: line.line));
      }
      branches.add((condition: condition, body: body));
    }
    return MslIfNode(branches: branches, elseBody: elseBody, line: startLine);
  }

  MslWhileNode _parseWhile() {
    final line = lines[_index];
    final text = line.text.trim().substring('while'.length).trim();
    final condition = _takeCondition(text);
    final rest = text.substring(_conditionLength(text)).trim();
    _index++;
    final body = <MslNode>[];
    if (rest.startsWith('{')) {
      final inline = _inlineBraceBody(rest);
      if (inline != null) {
        body.addAll(_StatementParser(<_SourceLine>[_SourceLine(inline, line.line)], issues).parseBlock(toEnd: true));
      } else {
        body.addAll(_parseBraceBlock());
      }
    } else if (rest.isEmpty) {
      body.addAll(_parseImplicitBlock());
    } else {
      body.add(MslCommandNode(rest, line: line.line));
    }
    return MslWhileNode(condition: condition, body: body, line: line.line);
  }

  List<MslNode> _parseBraceBlock() {
    final nodes = <MslNode>[];
    while (_index < lines.length) {
      final text = lines[_index].text.trim();
      if (text.startsWith('}')) {
        _index++;
        break;
      }
      if (text.isEmpty) {
        _index++;
        continue;
      }
      final lower = text.toLowerCase();
      if (lower.startsWith('if ')) {
        nodes.add(_parseIf());
        continue;
      }
      if (lower.startsWith('while ')) {
        nodes.add(_parseWhile());
        continue;
      }
      if (text.startsWith(':')) {
        nodes.add(MslLabelNode(text.substring(1).trim(), line: lines[_index].line));
        _index++;
        continue;
      }
      for (final command in _splitCommands(text)) {
        if (command.trim().isEmpty) continue;
        nodes.add(MslCommandNode(command.trim(), line: lines[_index].line));
      }
      _index++;
    }
    return nodes;
  }

  List<MslNode> _parseImplicitBlock() {
    final nodes = <MslNode>[];
    while (_index < lines.length) {
      final text = lines[_index].text.trim();
      if (text.isEmpty) {
        _index++;
        continue;
      }
      final lower = text.toLowerCase();
      if (lower.startsWith('on ') || lower.startsWith('alias ') || text.startsWith('}')) {
        break;
      }
      if (lower.startsWith('elseif ') || lower == 'else' || lower.startsWith('else ')) break;
      for (final command in _splitCommands(text)) {
        if (command.trim().isEmpty) continue;
        nodes.add(MslCommandNode(command.trim(), line: lines[_index].line));
      }
      _index++;
    }
    return nodes;
  }

  /// Returns the body of a `{ ... }` that opens and closes on one line.
  String? _inlineBraceBody(String rest) {
    var depth = 0;
    for (var i = 0; i < rest.length; i++) {
      if (rest[i] == '{') depth++;
      if (rest[i] == '}') {
        depth--;
        if (depth == 0) {
          return rest.substring(1, i).trim();
        }
      }
    }
    return null;
  }

  String _takeCondition(String text) {
    final trimmed = text.trimLeft();
    if (!trimmed.startsWith('(')) {
      // Bare condition without parentheses: take up to `{` or end.
      final brace = trimmed.indexOf('{');
      return (brace < 0 ? trimmed : trimmed.substring(0, brace)).trim();
    }
    var depth = 0;
    for (var i = 0; i < trimmed.length; i++) {
      if (trimmed[i] == '(') depth++;
      if (trimmed[i] == ')') {
        depth--;
        if (depth == 0) return trimmed.substring(1, i);
      }
    }
    return trimmed.substring(1);
  }

  int _conditionLength(String text) {
    final trimmed = text.trimLeft();
    if (!trimmed.startsWith('(')) {
      final brace = trimmed.indexOf('{');
      return (brace < 0 ? trimmed.length : brace);
    }
    var depth = 0;
    for (var i = 0; i < trimmed.length; i++) {
      if (trimmed[i] == '(') depth++;
      if (trimmed[i] == ')') {
        depth--;
        if (depth == 0) return i + 1;
      }
    }
    return trimmed.length;
  }

  /// Splits a line on `|`, ignoring separators inside quotes or parentheses.
  List<String> _splitCommands(String text) {
    final out = <String>[];
    final buffer = StringBuffer();
    var depth = 0;
    var quote = false;
    for (var i = 0; i < text.length; i++) {
      final char = text[i];
      if (char == '"') quote = !quote;
      if (!quote) {
        if (char == '(') depth++;
        if (char == ')' && depth > 0) depth--;
        if (char == '|' && depth == 0) {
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
