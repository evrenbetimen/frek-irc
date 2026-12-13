import 'package:flutter_test/flutter_test.dart';
import 'package:frek_irc/script/msl_host.dart';

import 'fake_msl_host.dart';

/// Fires one TEXT event and returns what the script wrote to the channel.
String evaluate(ScriptHarness h, String expression) {
  h.load('on *:TEXT:*:#frek-irc:msg \$chan $expression');
  h.fire('TEXT', text: 'hello');
  final line = h.host.messages.last;
  return line.substring(line.indexOf('|') + 1);
}

void main() {
  late ScriptHarness h;

  setUp(() {
    h = ScriptHarness();
  });

  tearDown(() {
    h.dispose();
  });

  group('string identifiers', () {
    test(r'$len, $left, $right and $mid', () {
      expect(evaluate(h, r'$len(abcdef)'), '6');
      expect(evaluate(h, r'$left(abcdef,3)'), 'abc');
      expect(evaluate(h, r'$right(abcdef,2)'), 'ef');
      expect(evaluate(h, r'$mid(abcdef,2,3)'), 'bcd');
    });

    test(r'$pos, $remove and $count', () {
      expect(evaluate(h, r'$pos(abcdef,cd)'), '3');
      expect(evaluate(h, r'$remove(abcdef,cd)'), 'abef');
      expect(evaluate(h, r'$count(banana,an)'), '2');
    });

    test(r'$replace and $replaceex', () {
      expect(evaluate(h, r'$replace(aXbXc,X,-)'), 'a-b-c');
      expect(evaluate(h, r'$replaceex(him,him,her)'), 'her');
      expect(evaluate(h, r'$replaceex(hi,him,her)'), 'hi');
    });

    test('case conversion and stripping control codes', () {
      expect(evaluate(h, r'$upper(abc)'), 'ABC');
      expect(evaluate(h, r'$lower(ABC)'), 'abc');
      expect(evaluate(h, '\$strip(\x02bold\x02 \x0304red\x03 plain)'), 'bold red plain');
    });
  });

  group('token identifiers', () {
    test(r'$gettok with delimiters and ranges', () {
      expect(evaluate(h, r'$gettok(one two three,2,32)'), 'two');
      expect(evaluate(h, r'$gettok(one two three,2-3,32)'), 'two three');
      expect(evaluate(h, r'$gettok(a.b.c.b,2,46)'), 'b');
    });

    test(r'$addtok, $remtok, $reptok and $sorttok', () {
      expect(evaluate(h, r'$addtok(a b,b,32)'), 'a b');
      expect(evaluate(h, r'$addtok(a b,c,32)'), 'a b c');
      expect(evaluate(h, r'$remtok(a b c,b,32)'), 'a c');
      expect(evaluate(h, r'$reptok(a b c,b,X,32)'), 'a X c');
      expect(evaluate(h, r'$sorttok(c a b,32)'), 'a b c');
      expect(evaluate(h, r'$sorttok(1 10 2,32,n)'), '1 2 10');
    });
  });

  group('context identifiers', () {
    test(r'$chan, $nick, $me and the network', () {
      expect(evaluate(h, r'$chan'), '#frek-irc');
      expect(evaluate(h, r'$nick'), 'bob');
      expect(evaluate(h, r'$me'), 'frek');
      expect(evaluate(h, r'$network'), 'Libera.Chat');
      expect(evaluate(h, r'$server'), 'irc.libera.chat');
      expect(evaluate(h, r'$port'), '6697');
    });

    test(r'$chan(n).topic, $topic and $mode', () {
      expect(evaluate(h, r'$chan(1).topic'), 'Phase 1 · IRCv3 engine');
      expect(evaluate(h, r'$chan(#frek-irc).topic'), 'Phase 1 · IRCv3 engine');
      expect(evaluate(h, r'$mode(#frek-irc)'), '+nt');
    });

    test(r'$nick().account and $ialchan', () {
      h.load('on *:TEXT:*:#frek-irc:msg \$chan \$nick().account');
      h.fire('TEXT', text: 'hello', nick: 'alice');
      expect(h.host.messages.last, '#frek-irc|alice');
      h.fire('TEXT', text: 'hello', nick: 'bob');
      expect(h.host.messages.last, '#frek-irc|');
      expect(evaluate(h, r'$ialchan(*,#flutter,1)'), 'frek!~frek@example.org');
      expect(evaluate(h, r'$ial(*,1)'), 'frek!~frek@example.org');
      expect(evaluate(h, r'$comchan(alice,1)'), '#frek-irc');
    });
  });

  group('time identifiers', () {
    test(r'$time, $date, $ctime and $duration', () {
      expect(evaluate(h, r'$time'), matches(RegExp(r'^\d{2}:\d{2}:\d{2}$')));
      expect(evaluate(h, r'$date'), isNotEmpty);
      expect(evaluate(h, r'$ctime'), matches(RegExp(r'^\d{9,}$')));
      expect(evaluate(h, r'$duration(3661)'), '1hr 1min 1sec');
      expect(evaluate(h, r'$duration(90061)'), '1day 1hr 1min 1sec');
    });
  });

  group('math and logic identifiers', () {
    test(r'$rand, $r, $chr, $asc and $abs', () {
      final value = int.parse(evaluate(h, r'$rand(5,7)'));
      expect(value, inInclusiveRange(5, 7));
      expect(evaluate(h, r'$r(42)'), anyOf('4', '2'));
      expect(evaluate(h, r'$chr(65)'), 'A');
      expect(evaluate(h, r'$asc(A)'), '65');
      expect(evaluate(h, r'$abs(-9)'), '9');
    });

    test(r'$calc evaluates arithmetic', () {
      expect(evaluate(h, r'$calc(2*3+4)'), '10');
      expect(evaluate(h, r'$calc((2+3)*4)'), '20');
      expect(evaluate(h, r'$calc(7 % 4)'), '3');
    });

    test(r'$iif picks a branch', () {
      expect(evaluate(h, r'$iif($1 == hello,yes,no)'), 'yes');
      expect(evaluate(h, r'$iif($1 == other,yes,no)'), 'no');
    });
  });

  group('regex identifiers', () {
    test(r'$regsub stores the replaced text in a variable', () {
      h.load(r'on *:TEXT:*:#frek-irc:{ msg $chan $regsub(abcabc,a,X,%out) %out }');
      h.fire('TEXT', text: 'hello');
      expect(h.host.messages, ['#frek-irc|2 XbcXbc']);
    });

    test(r'$regex returns the first match', () {
      expect(evaluate(h, r'$regex(^h.*o,hello there)'), 'hello');
      expect(evaluate(h, r'$regex(zzz,hello)'), '');
    });
  });

  group('concatenation and evaluation', () {
    test(r'$+ joins pieces', () {
      expect(evaluate(h, r'$+("a","b","c")'), 'abc');
      expect(evaluate(h, r'$+(pre,fix)'), 'prefix');
    });

    test(r'$eval expands a second level', () {
      h.load(r'''
on *:TEXT:*:#frek-irc:{
  set %name world
  msg $chan $eval(hello %name)
}
''');
      h.fire('TEXT', text: 'hello');
      expect(h.host.messages, ['#frek-irc|hello world']);
    });
  });

  group('formatting identifiers', () {
    test(r'$color and $style emit control codes', () {
      expect(evaluate(h, r'$color(4)'), '\x0304');
      expect(evaluate(h, r'$style(2)'), '\x1d');
      expect(evaluate(h, r'$style(0)'), '\x0f');
    });
  });

  group('files and nulls', () {
    test(r'$read returns what /write stored', () {
      h.load(r'''
on *:TEXT:!save:#frek-irc:{ write -c notes.txt hello file | msg $chan saved }
on *:TEXT:!load:#frek-irc:msg $chan [$read(notes.txt)]
''');
      h.fire('TEXT', text: '!save');
      h.fire('TEXT', text: '!load');
      expect(h.host.messages, ['#frek-irc|saved', '#frek-irc|[hello file]']);
    });

    test(r'$null, $true and $false', () {
      expect(evaluate(h, r'[$null]'), '[]');
      expect(evaluate(h, r'$true'), '1');
      expect(evaluate(h, r'$false'), '0');
    });

    test('an unknown identifier returns \$null and warns once', () {
      h.load(r'on *:TEXT:*:#frek-irc:msg $chan [$nosuchthing]');
      h.fire('TEXT', text: 'one');
      h.fire('TEXT', text: 'two');
      expect(h.host.messages, ['#frek-irc|[]', '#frek-irc|[]']);
      final warnings = h.log.entries
          .where((entry) => entry.level == MslLogLevel.warning)
          .where((entry) => entry.message.contains('nosuchthing'));
      expect(warnings, hasLength(1));
    });
  });
}
