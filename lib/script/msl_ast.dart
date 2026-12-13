/// Abstract syntax for the mIRC scripting subset Frek supports.
///
/// A `.mrc` file becomes [MslScript]s holding [MslEventDef]s and
/// [MslAliasDef]s; each body is a list of [MslNode]s executed by the runtime.
library;

import 'msl_gui.dart';

sealed class MslNode {
  const MslNode({required this.line});

  final int line;
}

/// One command line, kept as text: mSL evaluates parameters at run time.
class MslCommandNode extends MslNode {
  const MslCommandNode(this.text, {required super.line});

  final String text;

  @override
  String toString() => 'Command($text)';
}

class MslIfNode extends MslNode {
  const MslIfNode({
    required this.branches,
    required this.elseBody,
    required super.line,
  });

  /// Each branch is a condition and the body it guards, in source order.
  final List<({String condition, List<MslNode> body})> branches;
  final List<MslNode> elseBody;
}

class MslWhileNode extends MslNode {
  const MslWhileNode({
    required this.condition,
    required this.body,
    required super.line,
  });

  final String condition;
  final List<MslNode> body;
}

class MslLabelNode extends MslNode {
  const MslLabelNode(this.name, {required super.line});

  final String name;
}

class MslEventDef {
  const MslEventDef({
    required this.level,
    required this.event,
    required this.matchText,
    required this.matchChannel,
    required this.body,
    required this.scriptId,
    required this.scriptName,
    required this.line,
    this.prefixed = false,
  });

  /// `*` for every level, otherwise a numeric level.
  final String level;
  final String event;
  final String matchText;
  final String matchChannel;
  final List<MslNode> body;
  final String scriptId;
  final String scriptName;
  final int line;

  /// `^`-prefixed events run before the default handling; kept for scripts that
  /// rely on the prefix even though ordering barely matters here.
  final bool prefixed;

  bool get isCatchAllLevel => level == '*';

  String get describe => 'on $level:$event:$matchText:$matchChannel';
}

class MslAliasDef {
  const MslAliasDef({
    required this.name,
    required this.body,
    required this.scriptId,
    required this.scriptName,
    required this.line,
    this.local = false,
  });

  final String name;
  final List<MslNode> body;
  final String scriptId;
  final String scriptName;
  final int line;
  final bool local;
}

class MslParseIssue {
  const MslParseIssue({required this.line, required this.message});

  final int line;
  final String message;

  @override
  String toString() => 'line $line: $message';
}

class MslScript {
  MslScript({
    required this.id,
    required this.name,
    required this.source,
    this.enabled = true,
    this.path,
    this.builtIn = false,
  });

  final String id;
  String name;
  String source;
  bool enabled;
  final String? path;
  final bool builtIn;

  final List<MslEventDef> events = <MslEventDef>[];
  final List<MslAliasDef> aliases = <MslAliasDef>[];
  final List<MslDialogLayout> dialogs = <MslDialogLayout>[];
  final List<MslParseIssue> issues = <MslParseIssue>[];

  int get eventCount => events.length;
  int get aliasCount => aliases.length;
}
