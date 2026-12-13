/// The sandboxed mSL interpreter: event dispatch, aliases, control flow,
/// conditions, timers and resource limits.
library;

import 'dart:async';

import 'msl_ast.dart';
import 'msl_commands.dart';
import 'msl_context.dart';
import 'msl_host.dart';
import 'msl_identifiers.dart';

class MslDispatchResult {
  const MslDispatchResult({
    this.eventsRun = 0,
    this.haltDefault = false,
    this.errors = const <String>[],
  });

  final int eventsRun;
  final bool haltDefault;
  final List<String> errors;
}

class MslTimerHandle {
  MslTimerHandle({
    required this.name,
    required this.command,
    required this.remaining,
    required this.seconds,
    required this.scriptName,
    required this.channel,
  });

  final String name;
  final String command;
  int remaining;
  final int seconds;
  final String scriptName;
  final String? channel;
  Timer? timer;
}

class MslRuntime {
  MslRuntime({
    required this.host,
    required this.log,
    this.budget = const MslBudget(),
  });

  final MslHost host;
  final MslDebugLog log;
  MslBudget budget;
  int maxTimers = 32;

  final Map<String, String> globals = <String, String>{};
  final List<MslEventDef> _events = <MslEventDef>[];
  final Map<String, MslAliasDef> _aliases = <String, MslAliasDef>{};
  final Map<String, MslTimerHandle> _timers = <String, MslTimerHandle>{};
  final List<MslScript> scripts = <MslScript>[];

  int get timerCount => _timers.length;
  List<MslTimerHandle> get timers => _timers.values.toList(growable: false);

  /// Replaces the active script set; timers from the old set are dropped.
  void load(List<MslScript> incoming) {
    scripts
      ..clear()
      ..addAll(incoming);
    _events.clear();
    _aliases.clear();
    for (final script in incoming) {
      if (!script.enabled) continue;
      _events.addAll(script.events);
      for (final alias in script.aliases) {
        _aliases.putIfAbsent(alias.name.toLowerCase(), () => alias);
      }
    }
    for (final name in _timers.keys.toList()) {
      cancelTimer(name);
    }
  }

  MslAliasDef? findAlias(String name) => _aliases[name.toLowerCase()];

  List<MslEventDef> eventsFor(String event, {String? channel}) {
    return _events
        .where((def) => def.event == event.toUpperCase())
        .where((def) => channel == null || _channelMatches(def.matchChannel, channel))
        .toList(growable: false);
  }

  // ---------------------------------------------------------------------------
  // Dispatch
  // ---------------------------------------------------------------------------

  MslDispatchResult dispatch(MslEvent event) {
    final matching = _events.where((def) => _matches(def, event)).toList(growable: false);
    if (matching.isEmpty) return const MslDispatchResult();
    var run = 0;
    var haltDefault = false;
    final errors = <String>[];
    for (final def in matching) {
      final ctx = MslContext(
        runtime: this,
        event: event,
        params: _paramsFor(event),
        channel: event.channel,
        scriptId: def.scriptId,
        scriptName: def.scriptName,
      );
      try {
        _runBody(def.body, ctx);
      } on MslHalt {
        haltDefault = haltDefault || ctx.haltDefault;
        run++;
        break;
      } on MslReturn {
        run++;
        continue;
      } on MslBudgetExceeded catch (error) {
        errors.add('${def.scriptName}: ${error.message}');
        log.add(
          MslLogLevel.error,
          def.scriptName,
          '${error.message} — halted ${def.describe}',
        );
        break;
      } on MslBreak {
        continue;
      } on MslContinue {
        continue;
      } catch (error) {
        errors.add('${def.scriptName}: $error');
        log.add(MslLogLevel.error, def.scriptName, 'error in ${def.describe}: $error');
      }
      haltDefault = haltDefault || ctx.haltDefault;
      run++;
      if (ctx.halted) break;
    }
    return MslDispatchResult(eventsRun: run, haltDefault: haltDefault, errors: errors);
  }

  /// Runs the INPUT event; a halted default means the composer must not send.
  bool allowInput(String target, String text, {bool isChannel = true}) {
    final event = MslEvent(
      name: 'INPUT',
      nick: host.myNick,
      text: text,
      channel: isChannel ? target : null,
      target: target,
      level: '1',
    );
    final result = dispatch(event);
    return !result.haltDefault;
  }

  bool _matches(MslEventDef def, MslEvent event) {
    if (def.event != event.name.toUpperCase()) return false;
    if (!def.isCatchAllLevel && int.tryParse(def.level) != null) {
      // Levels are cosmetic in Frek: every event is treated as level 1.
      if (int.parse(def.level) != 1) return false;
    }
    if (!_wildcard(def.matchText, event.text)) return false;
    final channel = event.channel ?? event.target ?? '';
    if (!_channelMatches(def.matchChannel, channel, isQuery: event.channel == null)) {
      return false;
    }
    return true;
  }

  bool _channelMatches(String pattern, String channel, {bool isQuery = false}) {
    if (pattern == '*' || pattern.isEmpty) return true;
    for (final candidate in pattern.split(',')) {
      final trimmed = candidate.trim();
      if (trimmed.isEmpty) continue;
      if (trimmed == '*') return true;
      // mIRC spells "a private conversation" as `?`.
      if (trimmed == '?' || trimmed.split('?').any((part) => part.contains('?'))) {
        if (isQuery) return true;
        continue;
      }
      if (_wildcard(trimmed, channel)) return true;
      // `*!*@*` style channel masks are not meaningful; treat as no match.
    }
    return false;
  }

  bool _wildcard(String pattern, String value) {
    if (pattern == '*' || pattern.isEmpty) return true;
    if (!pattern.contains('*') && !pattern.contains('?')) {
      return pattern.toLowerCase() == value.toLowerCase();
    }
    final buffer = StringBuffer('^');
    for (final char in pattern.split('')) {
      if (char == '*') {
        buffer.write('.*');
      } else if (char == '?') {
        buffer.write('.');
      } else {
        buffer.write(RegExp.escape(char));
      }
    }
    buffer.write(r'$');
    return RegExp(buffer.toString(), caseSensitive: false).hasMatch(value);
  }

  List<String> _paramsFor(MslEvent event) {
    List<String> words(String value) =>
        value.trim().isEmpty ? const <String>[] : value.trim().split(RegExp(r'\s+'));
    switch (event.name.toUpperCase()) {
      case 'TEXT':
      case 'ACTION':
      case 'NOTICE':
      case 'INPUT':
        // `$1-` is the message text, exactly like mIRC.
        return words(event.text);
      case 'TABCOMPLETE':
        return <String>[event.text, event.channel ?? event.target ?? ''];
      case 'DIALOG':
        // `$1` is the control id, `$2` the dialog name.
        return <String>[
          event.fields['id'] ?? '',
          event.channel ?? event.target ?? '',
        ];
      case 'SOCKOPEN':
      case 'SOCKREAD':
      case 'SOCKWRITE':
      case 'SOCKCLOSE':
      case 'SOCKLISTEN':
        return <String>[event.text, event.channel ?? event.target ?? ''];
      case 'JOIN':
        return <String>[event.channel ?? event.text];
      case 'PART':
        return <String>[event.channel ?? '', ...words(event.text)];
      case 'QUIT':
        return words(event.text);
      case 'NICK':
        return <String>[event.text];
      case 'KICK':
        return <String>[
          event.channel ?? '',
          event.fields['kicked'] ?? '',
          ...words(event.text),
        ];
      case 'MODE':
        return <String>[event.channel ?? event.target ?? '', ...words(event.text)];
      case 'TOPIC':
        return <String>[event.channel ?? '', ...words(event.text)];
      case 'CONNECT':
        return <String>[host.serverName, '${host.serverPort}'];
      case 'OPEN':
        return <String>[event.channel ?? ''];
      default:
        return words(event.text);
    }
  }

  /// Runs the TABCOMPLETE handlers for [event] and returns whatever the script
  /// passed to `/return`, or null when no handler exists.
  String? tabComplete(MslEvent event) {
    final matching = _events.where((def) => _matches(def, event)).toList(growable: false);
    if (matching.isEmpty) return null;
    for (final def in matching) {
      final ctx = MslContext(
        runtime: this,
        event: event,
        params: _paramsFor(event),
        channel: event.channel,
        scriptId: def.scriptId,
        scriptName: def.scriptName,
      );
      try {
        _runBody(def.body, ctx);
      } on MslReturn catch (value) {
        return value.value;
      } on MslHalt {
        return null;
      } on MslBudgetExceeded catch (error) {
        log.add(MslLogLevel.error, def.scriptName, '${error.message} — tab completion');
        return null;
      } catch (error) {
        log.add(MslLogLevel.error, def.scriptName, 'error in ${def.describe}: $error');
      }
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Aliases
  // ---------------------------------------------------------------------------

  String? runAlias(
    String name,
    List<String> params,
    MslContext parent, {
    String? channel,
  }) {
    final def = findAlias(name);
    if (def == null) return null;
    if (parent.depth + 1 > budget.maxAliasDepth) {
      throw MslBudgetExceeded(
        'alias recursion limit (${budget.maxAliasDepth}) reached calling /$name',
        script: def.scriptName,
      );
    }
    final ctx = MslContext(
      runtime: this,
      event: parent.event,
      params: params,
      channel: channel ?? parent.channel,
      scriptId: def.scriptId,
      scriptName: def.scriptName,
      depth: parent.depth + 1,
      locals: Map<String, String>.of(parent.locals),
    );
    ctx.tick();
    try {
      _runBody(def.body, ctx);
    } on MslReturn catch (result) {
      return result.value;
    } on MslHalt {
      return ctx.returnValue;
    } on MslBreak {
      return null;
    } on MslContinue {
      return null;
    }
    return ctx.returnValue;
  }

  // ---------------------------------------------------------------------------
  // Statements
  // ---------------------------------------------------------------------------

  /// Runs an event or alias body: `/goto` resolves against its labels and
  /// `/break` or `/continue` outside a loop end the routine.
  void _runBody(List<MslNode> nodes, MslContext ctx) {
    final labels = <String, int>{};
    for (var i = 0; i < nodes.length; i++) {
      final node = nodes[i];
      if (node is MslLabelNode) labels[node.name.toLowerCase()] = i;
    }
    var ip = 0;
    while (ip < nodes.length) {
      ctx.tick();
      try {
        ip = _runNode(nodes[ip], ctx, ip);
      } on MslJump catch (jump) {
        final target = labels[jump.label.toLowerCase()];
        if (target == null) {
          log.add(
            MslLogLevel.warning,
            ctx.scriptName,
            'goto to unknown label :${jump.label}',
          );
          return;
        }
        ip = target;
      } on MslBreak {
        return;
      } on MslContinue {
        ip++;
      }
    }
  }

  /// Runs a nested block; `break`, `continue` and `goto` bubble out to the
  /// loop or routine that owns them.
  void _runBlock(List<MslNode> nodes, MslContext ctx) {
    var ip = 0;
    while (ip < nodes.length) {
      ctx.tick();
      ip = _runNode(nodes[ip], ctx, ip);
    }
  }

  int _runNode(MslNode node, MslContext ctx, int ip) {
    switch (node) {
      case MslCommandNode():
        MslCommands.execute(node.text, ctx);
        return ip + 1;
      case MslLabelNode():
        return ip + 1;
      case MslIfNode():
        for (final branch in node.branches) {
          if (evaluateCondition(branch.condition, ctx)) {
            _runBlock(branch.body, ctx);
            return ip + 1;
          }
        }
        if (node.elseBody.isNotEmpty) _runBlock(node.elseBody, ctx);
        return ip + 1;
      case MslWhileNode():
        var iterations = 0;
        while (evaluateCondition(node.condition, ctx)) {
          iterations++;
          ctx.loopIterations++;
          if (iterations > budget.maxLoopIterations) {
            throw MslBudgetExceeded(
              'while loop exceeded ${budget.maxLoopIterations} iterations',
              script: ctx.scriptName,
            );
          }
          ctx.tick();
          try {
            _runBlock(node.body, ctx);
          } on MslBreak {
            break;
          } on MslContinue {
            continue;
          }
        }
        return ip + 1;
    }
  }

  // ---------------------------------------------------------------------------
  // Conditions
  // ---------------------------------------------------------------------------

  bool evaluateCondition(String raw, MslContext ctx) {
    final text = MslValues.substitute(raw, ctx).trim();
    if (text.isEmpty) return false;
    try {
      final parser = _ConditionParser(text, this, ctx);
      return parser.parse();
    } catch (error) {
      log.add(MslLogLevel.warning, ctx.scriptName, 'bad condition "$text": $error');
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // Timers
  // ---------------------------------------------------------------------------

  void scheduleTimer({
    required String name,
    required int repetitions,
    required int seconds,
    required String command,
    required MslContext ctx,
  }) {
    if (_timers.length >= budget.maxTimers) {
      log.add(MslLogLevel.warning, ctx.scriptName, 'timer limit (${budget.maxTimers}) reached');
      return;
    }
    cancelTimer(name);
    final handle = MslTimerHandle(
      name: name,
      command: command,
      remaining: repetitions,
      seconds: seconds <= 0 ? 1 : seconds,
      scriptName: ctx.scriptName,
      channel: ctx.channel,
    );
    handle.timer = Timer.periodic(Duration(seconds: handle.seconds), (timer) {
      if (handle.remaining != 0) {
        handle.remaining--;
        final runContext = MslContext(
          runtime: this,
          event: ctx.event,
          params: ctx.params,
          channel: handle.channel,
          scriptId: ctx.scriptId,
          scriptName: ctx.scriptName,
        );
        try {
          MslCommands.execute(handle.command, runContext);
        } on MslHalt {
          // `/halt` inside a timer just ends this run.
        } on MslBudgetExceeded catch (error) {
          log.add(MslLogLevel.error, ctx.scriptName, '${error.message} in timer ${handle.name}');
          timer.cancel();
          _timers.remove(handle.name.toLowerCase());
        } catch (error) {
          log.add(MslLogLevel.error, ctx.scriptName, 'timer ${handle.name}: $error');
        }
      }
      if (handle.remaining == 0) {
        timer.cancel();
        _timers.remove(handle.name.toLowerCase());
      }
    });
    _timers[name.toLowerCase()] = handle;
  }

  void cancelTimer(String name) {
    final existing = _timers.remove(name.toLowerCase());
    existing?.timer?.cancel();
  }

  void listTimers() {
    if (_timers.isEmpty) {
      host.echo('No active timers');
      return;
    }
    for (final timer in _timers.values) {
      host.echo('${timer.name}: ${timer.remaining < 0 ? 'repeating' : timer.remaining} '
          'every ${timer.seconds}s → ${timer.command}');
    }
  }

  void dispose() {
    for (final timer in _timers.values) {
      timer.timer?.cancel();
    }
    _timers.clear();
  }
}

/// Recursive-descent evaluation of mSL conditions.
class _ConditionParser {
  _ConditionParser(this.source, this.runtime, this.ctx);

  final String source;
  final MslRuntime runtime;
  final MslContext ctx;
  int _index = 0;

  bool parse() {
    final value = _or();
    return value;
  }

  bool _or() {
    var value = _and();
    while (true) {
      _skipSpaces();
      if (_startsWith('||')) {
        _index += 2;
        final right = _and();
        value = value || right;
      } else if (_startsWith('&&')) {
        return value; // handled by _and
      } else {
        return value;
      }
    }
  }

  bool _and() {
    var value = _unary();
    while (true) {
      _skipSpaces();
      if (_startsWith('&&')) {
        _index += 2;
        final right = _unary();
        value = value && right;
      } else {
        return value;
      }
    }
  }

  bool _unary() {
    _skipSpaces();
    if (_startsWith('!') && !_startsWith('!=')) {
      _index++;
      return !_unary();
    }
    if (_startsWith('(')) {
      _index++;
      final value = _or();
      _skipSpaces();
      if (_startsWith(')')) _index++;
      return value;
    }
    return _comparison();
  }

  bool _comparison() {
    final left = _value();
    _skipSpaces();
    final op = _readOperator();
    if (op == null) return _truthy(left);
    _skipSpaces();
    final right = _value();
    switch (op) {
      case '==':
        return left.toLowerCase() == right.toLowerCase();
      case '!=':
        return left.toLowerCase() != right.toLowerCase();
      case '<':
        return _number(left) < _number(right);
      case '>':
        return _number(left) > _number(right);
      case '<=':
        return _number(left) <= _number(right);
      case '>=':
        return _number(left) >= _number(right);
      case 'isin':
        return right.toLowerCase().contains(left.toLowerCase());
      case '!isin':
        return !right.toLowerCase().contains(left.toLowerCase());
      case 'iswm':
        return _wildcard(right, left);
      case '!iswm':
        return !_wildcard(right, left);
      case 'isnum':
        return num.tryParse(left) != null;
      case '!isnum':
        return num.tryParse(left) == null;
      case 'isalpha':
        return left.isNotEmpty && RegExp(r'^[A-Za-z]+$').hasMatch(left);
      case '!isalpha':
        return !(left.isNotEmpty && RegExp(r'^[A-Za-z]+$').hasMatch(left));
      case 'isletter':
        return left.isNotEmpty && RegExp(r'^[A-Za-z]$').hasMatch(left);
      case '!isletter':
        return !(left.isNotEmpty && RegExp(r'^[A-Za-z]$').hasMatch(left));
      case 'ison':
        return runtime.host.isOnChannel(right, left);
      case '!ison':
        return !runtime.host.isOnChannel(right, left);
      case 'isop':
        return runtime.host.isOp(right, left);
      case '!isop':
        return !runtime.host.isOp(right, left);
      case 'ischannel':
        return right.startsWith('#') || right.startsWith('&');
      case 'istopic':
        return runtime.host.topic(right).isNotEmpty;
      default:
        return false;
    }
  }

  bool _startsOperator() {
    for (final operator in _operators) {
      if (_startsWith(operator)) return true;
    }
    return false;
  }

  String _value() {
    _skipSpaces();
    // A substituted-to-nothing operand leaves the operator first.
    if (_startsOperator()) return '';
    if (_startsWith('(')) {
      // Already handled by _unary for grouped booleans; here it is a literal.
    }
    if (_startsWith('"')) {
      _index++;
      final start = _index;
      while (_index < source.length && source[_index] != '"') {
        _index++;
      }
      final value = source.substring(start, _index);
      if (_index < source.length) _index++;
      return value;
    }
    final start = _index;
    while (_index < source.length && !RegExp(r'[\s()]').hasMatch(source[_index])) {
      _index++;
    }
    return source.substring(start, _index);
  }

  static const List<String> _operators = <String>[
    '!isin',
    '!iswm',
    '!isnum',
    '!isalpha',
    '!isletter',
    '!ison',
    '!isop',
    'isin',
    'iswm',
    'isnum',
    'isalpha',
    'isletter',
    'ison',
    'isop',
    'ischannel',
    'istopic',
    '==',
    '!=',
    '<=',
    '>=',
    '<',
    '>',
  ];

  String? _readOperator() {
    for (final operator in _operators) {
      if (_startsWith(operator)) {
        _index += operator.length;
        return operator.toLowerCase();
      }
    }
    return null;
  }

  bool _truthy(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return false;
    if (trimmed == '0') return false;
    if (trimmed.toLowerCase() == 'false') return false;
    return true;
  }

  double _number(String value) => double.tryParse(value.trim()) ?? 0;

  bool _wildcard(String pattern, String value) {
    if (pattern.contains('*') || pattern.contains('?')) {
      final buffer = StringBuffer('^');
      for (final char in pattern.split('')) {
        if (char == '*') {
          buffer.write('.*');
        } else if (char == '?') {
          buffer.write('.');
        } else {
          buffer.write(RegExp.escape(char));
        }
      }
      buffer.write(r'$');
      return RegExp(buffer.toString(), caseSensitive: false).hasMatch(value);
    }
    return pattern.toLowerCase() == value.toLowerCase();
  }

  bool _startsWith(String token) =>
      source.toLowerCase().startsWith(token, _index);

  void _skipSpaces() {
    while (_index < source.length && source[_index] == ' ') {
      _index++;
    }
  }
}
