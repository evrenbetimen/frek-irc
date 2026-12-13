/// Parses mIRC script files (`.mrc`) into events and aliases.
///
/// Supported: `on <level>:<event>:<match>:<matchchan>:<body>`, `alias name {…}`
/// and `alias name …`, `dialog name { … }` tables, block bodies with `{ }`, `|`
/// command separators, `;` comments and multi-line constructs. `menu`, `ctcp`
/// and `raw` sections are recognised and skipped, which the compatibility
/// document notes.
library;

import 'msl_ast.dart';
import 'msl_gui.dart';

class MslParser {
  MslParser({required this.scriptId, required this.scriptName});

  final String scriptId;
  final String scriptName;

  final List<MslEventDef> _events = <MslEventDef>[];
  final List<MslAliasDef> _aliases = <MslAliasDef>[];
  final List<MslDialogLayout> _dialogs = <MslDialogLayout>[];
  final List<MslParseIssue> _issues = <MslParseIssue>[];

  ({
    List<MslEventDef> events,
    List<MslAliasDef> aliases,
    List<MslDialogLayout> dialogs,
    List<MslParseIssue> issues,
  }) parse(String source) {
    _events.clear();
    _aliases.clear();
    _dialogs.clear();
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
      if (lower.startsWith('dialog ')) {
        index = _parseDialog(lines, index);
        continue;
      }
      if (lower.startsWith('menu ') ||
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

    return (events: _events, aliases: _aliases, dialogs: _dialogs, issues: _issues);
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
        : (_dialogEvents.contains(event)
            ? 3
            : (_channelEvents.contains(event) || _socketEvents.contains(event) ? 1 : 0));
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
    if (_dialogEvents.contains(event)) {
      // `on *:DIALOG:<name>:<event>:*` — the dialog name gates the event and the
      // sub-event is the matchtext.
      return (
        level: level,
        event: event,
        match: field(1),
        matchChannel: field(0),
        body: rest,
      );
    }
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
    'TABCOMPLETE',
  };

  /// `on *:SOCKOPEN:name:` — one field naming the socket.
  static const Set<String> _socketEvents = <String>{
    'SOCKOPEN',
    'SOCKREAD',
    'SOCKWRITE',
    'SOCKCLOSE',
    'SOCKLISTEN',
  };

  /// `on *:DIALOG:name:sclick:` — dialog name, then the sub-event, then the
  /// matchtext every dialog event carries (`*`).
  static const Set<String> _dialogEvents = <String>{'DIALOG'};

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

  /// `dialog <table> { title "…"; size 240 120; text "…", 1, 8 8 150 12 }`
  int _parseDialog(List<_SourceLine> lines, int index) {
    final line = lines[index];
    var rest = line.text.trim().substring('dialog'.length).trim();
    final braceAt = rest.indexOf('{');
    final name = (braceAt < 0 ? rest : rest.substring(0, braceAt)).trim();
    if (name.isEmpty) {
      _issues.add(MslParseIssue(line: line.line, message: 'dialog without a table name'));
      return index + 1;
    }
    final layout = MslDialogLayout(
      name: name,
      scriptId: scriptId,
      scriptName: scriptName,
    );
    final body = <String>[];
    if (braceAt >= 0) {
      final inline = rest.substring(braceAt + 1).trim();
      if (inline.endsWith('}')) {
        final inner = inline.substring(0, inline.length - 1).trim();
        if (inner.isNotEmpty) body.add(inner);
        _dialogs.add(_finishDialog(layout, body, line.line));
        return index + 1;
      }
      if (inline.isNotEmpty) body.add(inline);
    }
    var cursor = index + 1;
    while (cursor < lines.length) {
      final text = lines[cursor].text.trim();
      cursor++;
      if (text == '}') break;
      if (text.endsWith('}') && !text.startsWith('"')) {
        final trimmed = text.substring(0, text.length - 1).trim();
        if (trimmed.isNotEmpty) body.add(trimmed);
        break;
      }
      if (text.isNotEmpty) body.add(text);
    }
    _dialogs.add(_finishDialog(layout, body, line.line));
    return cursor;
  }

  MslDialogLayout _finishDialog(MslDialogLayout layout, List<String> body, int line) {
    String? issue;
    for (final raw in body) {
      // Controls may share a line; a semicolon separates them the way mIRC's
      // editor writes them.
      for (final part in raw.split(';')) {
        final text = part.trim();
        if (text.isEmpty) continue;
        final lower = text.toLowerCase();
        final control = _parseDialogControl(text, layout);
        if (control != null) {
          layout.controls.add(control);
          continue;
        }
        if (lower.startsWith('title ')) {
          layout.title = _unquote(text.substring(6).trim());
        } else if (lower.startsWith('size ')) {
          final numbers = RegExp(r'-?\d+')
              .allMatches(text.substring(5))
              .map((match) => int.parse(match.group(0)!))
              .toList();
          if (numbers.length >= 2) {
            layout.width = numbers[0];
            layout.height = numbers[1];
          }
        } else if (lower.startsWith('option ') ||
            lower.startsWith('menu ') ||
            lower == '}') {
          // Options (dbu/pixels) and menus have no analogue in the panel.
        } else {
          issue ??= 'unsupported dialog line: $text';
        }
      }
    }
    if (issue == null) return layout;
    _issues.add(MslParseIssue(line: line, message: issue));
    return MslDialogLayout(
      name: layout.name,
      title: layout.title,
      width: layout.width,
      height: layout.height,
      scriptId: layout.scriptId,
      scriptName: layout.scriptName,
      issue: issue,
    )..controls.addAll(layout.controls);
  }

  /// `<kind> ["text"], [id], x y w h [,styles]` — the id is optional on lists.
  MslDialogControl? _parseDialogControl(String text, MslDialogLayout layout) {
    final segments = _splitCommas(text);
    if (segments.isEmpty) return null;
    final head = segments.first.trim();
    final space = head.indexOf(RegExp(r'[\s]'));
    final keyword = (space < 0 ? head : head.substring(0, space)).toLowerCase();
    final kind = mslControlKind(keyword);
    if (kind == null) return null;
    var caption = '';
    var id = -1;
    final tail = space < 0 ? '' : head.substring(space + 1).trim();
    if (tail.startsWith('"')) {
      caption = _unquote(tail);
    } else if (tail.isNotEmpty) {
      id = int.tryParse(tail) ?? -1;
    }
    var cursor = 1;
    int? geometrySegment;
    final styles = <String>[];
    while (cursor < segments.length) {
      final segment = segments[cursor].trim();
      cursor++;
      if (segment.isEmpty) continue;
      final number = int.tryParse(segment);
      final numbers = RegExp(r'-?\d+').allMatches(segment).length;
      if (id < 0 && number != null) {
        id = number;
        continue;
      }
      if (geometrySegment == null && numbers >= 4 && !segment.contains('"')) {
        geometrySegment = cursor - 1;
        continue;
      }
      styles.add(segment);
    }
    id = id < 0 ? layout.controls.length + 1 : id;
    var x = 8;
    var y = 8 + layout.controls.length * 20;
    var w = 120;
    var h = 14;
    if (geometrySegment != null) {
      final numbers = RegExp(r'-?\d+')
          .allMatches(segments[geometrySegment])
          .map((match) => int.parse(match.group(0)!))
          .toList();
      x = numbers[0];
      y = numbers[1];
      w = numbers[2];
      h = numbers[3];
    }
    return MslDialogControl(
      id: id,
      kind: kind,
      text: caption,
      x: x,
      y: y,
      w: w,
      h: h,
      styles: styles.join(','),
      // mIRC treats an edit's caption as its initial contents.
      value: caption,
    );
  }

  static List<String> _splitCommas(String text) {
    final out = <String>[];
    final buffer = StringBuffer();
    var quote = false;
    for (var i = 0; i < text.length; i++) {
      final char = text[i];
      if (char == '"') quote = !quote;
      if (char == ',' && !quote) {
        out.add(buffer.toString());
        buffer.clear();
        continue;
      }
      buffer.write(char);
    }
    out.add(buffer.toString());
    return out;
  }

  static String _unquote(String text) {
    var value = text.trim();
    final start = value.indexOf('"');
    if (start < 0) return value;
    final end = value.indexOf('"', start + 1);
    if (end < 0) return value.substring(start + 1);
    return value.substring(start + 1, end);
  }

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
