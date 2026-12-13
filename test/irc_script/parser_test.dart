import 'package:flutter_test/flutter_test.dart';
import 'package:frek_irc/script/msl_ast.dart';
import 'package:frek_irc/script/msl_parser.dart';

MslScript parse(String source, {String name = 'test.mrc'}) {
  final parser = MslParser(scriptId: name, scriptName: name);
  final result = parser.parse(source);
  return MslScript(id: name, name: name, source: source)
    ..events.addAll(result.events)
    ..aliases.addAll(result.aliases)
    ..issues.addAll(result.issues);
}

void main() {
  group('mSL parser', () {
    test('reads an inline event body', () {
      final script = parse('on *:TEXT:*:#frek-irc: msg \$chan hello');
      expect(script.events, hasLength(1));
      final event = script.events.single;
      expect(event.event, 'TEXT');
      expect(event.level, '*');
      expect(event.matchText, '*');
      expect(event.matchChannel, '#frek-irc');
      expect(event.body, hasLength(1));
      expect(event.body.single, isA<MslCommandNode>());
    });

    test('reads a brace block with a nested if', () {
      final script = parse('''
on *:TEXT:*:*:{
  if (\$1 == hi) { msg \$chan hello }
  msg \$chan done
}
''');
      final event = script.events.single;
      expect(event.body, hasLength(2));
      final node = event.body.first;
      expect(node, isA<MslIfNode>());
      final ifNode = node as MslIfNode;
      expect(ifNode.branches.single.condition, '\$1 == hi');
      expect(ifNode.branches.single.body, hasLength(1));
      expect(event.body.last, isA<MslCommandNode>());
    });

    test('reads multi-line if/elseif/else', () {
      final script = parse('''
on *:TEXT:*:*:{
  if (\$1 == a) {
    msg \$chan A
  }
  elseif (\$1 == b) {
    msg \$chan B
  }
  else {
    msg \$chan C
  }
}
''');
      final ifNode = script.events.single.body.single as MslIfNode;
      expect(ifNode.branches, hasLength(2));
      expect(ifNode.branches[1].condition, '\$1 == b');
      expect(ifNode.elseBody, hasLength(1));
    });

    test('parses aliases with and without braces', () {
      final script = parse('''
alias greet {
  msg \$chan hi
}
alias -l short msg \$chan short
''');
      expect(script.aliases, hasLength(2));
      expect(script.aliases[0].name, 'greet');
      expect(script.aliases[0].local, isFalse);
      expect(script.aliases[1].name, 'short');
      expect(script.aliases[1].local, isTrue);
    });

    test('splits commands on the pipe separator', () {
      final script = parse('alias both { msg \$chan one | msg \$chan two }');
      expect(script.aliases.single.body, hasLength(2));
    });

    test('keeps pipes inside parentheses intact', () {
      final script = parse('alias calc { msg \$chan \$calc(1|2) }');
      expect(script.aliases.single.body, hasLength(1));
    });

    test('skips comment lines', () {
      final script = parse('''
; a comment
on *:TEXT:*:*:msg \$chan yes
; another
''');
      expect(script.events, hasLength(1));
      expect(script.issues, isEmpty);
    });

    test('joins continuation lines', () {
      final script = parse('''
alias joinem {
  msg \$chan one,
  two
}
''');
      final body = script.aliases.single.body;
      expect(body, hasLength(1));
      expect((body.single as MslCommandNode).text, 'msg \$chan one two');
    });

    test('ignores menu and dialog sections', () {
      final script = parse('''
menu * {
  Hello:msg #chan hi
}
dialog dlg {
  title "x"
}
on *:TEXT:*:*:msg \$chan after
''');
      expect(script.events, hasLength(1));
      expect(script.events.single.event, 'TEXT');
    });

    test('reports malformed event headers', () {
      final script = parse('on *:TEXT:onlytwo\n');
      expect(script.issues, isNotEmpty);
      expect(script.events, isEmpty);
    });

    test('bare startup lines become a START event', () {
      final script = parse('set %started 1');
      expect(script.events.single.event, 'START');
    });

    test('parses while loops', () {
      final script = parse('''
on *:TEXT:*:*:{
  while (\$gettok(\$1-,1,32) != done) {
    halt
  }
}
''');
      final node = script.events.single.body.single;
      expect(node, isA<MslWhileNode>());
      expect((node as MslWhileNode).condition, contains('gettok'));
    });

    test('parses labels', () {
      final script = parse('''
alias lab {
  :again
  msg \$chan hi
}
''');
      final body = script.aliases.single.body;
      expect(body.first, isA<MslLabelNode>());
      expect((body.first as MslLabelNode).name, 'again');
    });

    test('handles CRLF sources', () {
      final script = parse('on *:TEXT:*:*:msg \$chan hi\r\non *:ACTION:*:*:msg \$chan act\r\n');
      expect(script.events, hasLength(2));
      expect(script.events[1].event, 'ACTION');
    });
  });
}
