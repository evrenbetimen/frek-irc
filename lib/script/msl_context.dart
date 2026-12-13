/// Execution context and resource budget for one mSL event or alias call.
library;

import 'msl_host.dart';
import 'msl_runtime.dart';

class MslBudget {
  const MslBudget({
    this.maxSteps = 200000,
    this.maxMillis = 500,
    this.maxLoopIterations = 20000,
    this.maxAliasDepth = 32,
    this.maxTimers = 32,
    this.maxOutputs = 50,
  });

  final int maxSteps;
  final int maxMillis;
  final int maxLoopIterations;
  final int maxAliasDepth;
  final int maxTimers;

  /// Outbound messages one event or alias call may send.
  final int maxOutputs;
}

class MslBudgetExceeded implements Exception {
  MslBudgetExceeded(this.message, {required this.script});

  final String message;
  final String script;

  @override
  String toString() => message;
}

/// Signals `/halt` and `/return` without unwinding through user code.
class MslHalt implements Exception {
  const MslHalt();

  @override
  String toString() => 'halt';
}

class MslReturn implements Exception {
  const MslReturn(this.value);

  final String value;
}

class MslBreak implements Exception {
  const MslBreak();
}

class MslContinue implements Exception {
  const MslContinue();
}

class MslContext {
  MslContext({
    required this.runtime,
    this.event,
    this.params = const <String>[],
    this.channel,
    this.scriptId = '',
    this.scriptName = 'script',
    this.depth = 0,
    Map<String, String>? locals,
  }) : locals = locals ?? <String, String>{};

  final MslRuntime runtime;
  final MslEvent? event;
  final List<String> params;
  final String? channel;
  final String scriptId;
  final String scriptName;
  final int depth;
  final Map<String, String> locals;

  int steps = 0;
  final DateTime started = DateTime.now();
  bool halted = false;
  bool haltDefault = false;
  bool returning = false;
  String? returnValue;
  int loopIterations = 0;
  int outputs = 0;

  String get nick => event?.nick ?? '';
  String? get chan => channel ?? event?.channel;
  String get text => event?.text ?? '';
  String get address => event?.address ?? '';

  String param(int index) {
    if (index == 0) {
      // $0 is the total count of parameters in mSL.
      return '${params.length}';
    }
    final all = <String>[...params];
    if (index >= 1 && index <= all.length) return all[index - 1];
    return '';
  }

  String get paramsAll => params.join(' ');
  String get paramsFromDash => params.join(' ');

  String variable(String name) {
    final key = name.toLowerCase();
    if (locals.containsKey(key)) return locals[key]!;
    return runtime.globals[key] ?? '';
  }

  bool hasVariable(String name) {
    final key = name.toLowerCase();
    return locals.containsKey(key) || runtime.globals.containsKey(key);
  }

  void setLocal(String name, String value) => locals[name.toLowerCase()] = value;

  void setGlobal(String name, String value) {
    runtime.globals[name.toLowerCase()] = value;
  }

  void unset(String name, {bool global = false}) {
    locals.remove(name.toLowerCase());
    if (global) runtime.globals.remove(name.toLowerCase());
  }

  /// Counts one outbound message; a script cannot flood the connection.
  void output() {
    outputs++;
    if (outputs > runtime.budget.maxOutputs) {
      throw MslBudgetExceeded(
        'message budget exhausted (${runtime.budget.maxOutputs} messages)',
        script: scriptName,
      );
    }
  }

  void tick([int amount = 1]) {
    steps += amount;
    final budget = runtime.budget;
    if (steps > budget.maxSteps) {
      throw MslBudgetExceeded(
        'instruction budget exhausted (${budget.maxSteps} steps)',
        script: scriptName,
      );
    }
    if (steps % 256 == 0 &&
        DateTime.now().difference(started).inMilliseconds > budget.maxMillis) {
      throw MslBudgetExceeded(
        'time budget exhausted (${budget.maxMillis}ms)',
        script: scriptName,
      );
    }
  }

  MslContext child({List<String>? params, String? channel, Map<String, String>? locals}) {
    return MslContext(
      runtime: runtime,
      event: event,
      params: params ?? this.params,
      channel: channel ?? this.channel,
      scriptId: scriptId,
      scriptName: scriptName,
      depth: depth + 1,
      locals: locals ?? <String, String>{},
    );
  }
}
