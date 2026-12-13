import 'package:flutter_test/flutter_test.dart';
import 'package:frek_irc/script/msl_host.dart';

import 'fake_msl_host.dart';

void main() {
  late ScriptHarness h;

  tearDown(() {
    h.dispose();
  });

  group('events', () {
    test('TEXT auto-reply uses the channel and the message text', () {
      h = ScriptHarness(source: r'on *:TEXT:*:#frek-irc:msg $chan got: $1-');
      final result = h.fire('TEXT', text: 'hello world');
      expect(result.eventsRun, 1);
      expect(h.host.messages, ['#frek-irc|got: hello world']);
    });

    test('parameters are words and the count is available', () {
      h = ScriptHarness(source: r'on *:TEXT:*:#frek-irc:msg $chan $0 $1 $2');
      h.fire('TEXT', text: 'alpha beta');
      expect(h.host.messages, ['#frek-irc|2 alpha beta']);
    });

    test('ACTION fires its own event', () {
      h = ScriptHarness(source: r'on *:ACTION:*:#frek-irc:msg $chan * $nick $1-');
      h.fire('ACTION', text: 'waves', nick: 'alice');
      expect(h.host.messages, ['#frek-irc|* alice waves']);
    });

    test('NOTICE fires with notice target', () {
      h = ScriptHarness(source: r'on *:NOTICE:*:*:msg $chan notice from $nick');
      h.fire('NOTICE', text: 'ping');
      expect(h.host.messages, ['#frek-irc|notice from bob']);
    });

    test('JOIN greets the joiner', () {
      h = ScriptHarness(source: r'on *:JOIN:#frek-irc:msg $chan welcome $nick to $1');
      h.fire('JOIN', text: '#frek-irc', nick: 'carol');
      expect(h.host.messages, ['#frek-irc|welcome carol to #frek-irc']);
    });

    test('PART, QUIT and NICK expose their parameters', () {
      h = ScriptHarness(source: r'''
on *:PART:#frek-irc:echo $nick left $chan: $2-
on *:QUIT:echo quit $nick $1-
on *:NICK:echo $nick is now $1
''');
      h.fire('PART', text: 'bye now', nick: 'dave');
      h.fire('QUIT', text: 'connection reset', nick: 'dave', channel: null);
      h.fire('NICK', text: 'dave_', nick: 'dave', channel: null);
      expect(h.host.echoes, [
        'dave left #frek-irc: bye now',
        'quit dave connection reset',
        'dave is now dave_',
      ]);
    });

    test('KICK exposes channel, victim and reason', () {
      h = ScriptHarness(
        source: r'on *:KICK:#frek-irc:msg $chan $nick kicked $2 because $3-',
      );
      h.fire('KICK', text: 'flooding the channel', nick: 'alice',
          fields: const <String, String>{'kicked': 'bob'});
      expect(h.host.messages, ['#frek-irc|alice kicked bob because flooding the channel']);
    });

    test('MODE and TOPIC are scriptable', () {
      h = ScriptHarness(source: r'''
on *:MODE:#frek-irc:echo mode on $chan: $2-
on *:TOPIC:#frek-irc:echo topic is now $2-
''');
      h.fire('MODE', text: '+o bob', nick: 'alice');
      h.fire('TOPIC', text: 'New topic here', nick: 'alice');
      expect(h.host.echoes, ['mode on #frek-irc: +o bob', 'topic is now New topic here']);
    });

    test('CONNECT exposes server details', () {
      h = ScriptHarness(source: r'on *:CONNECT:echo connected to $1 on $network');
      h.fire('CONNECT', text: 'irc.libera.chat 6697', channel: null);
      expect(h.host.echoes, ['connected to irc.libera.chat on Libera.Chat']);
    });

    test('START runs on load and OPEN fires for the own join', () {
      h = ScriptHarness(source: r'''
on *:START:echo script loaded
on *:OPEN:#frek-irc:echo opened $chan
''');
      h.runtime.dispatch(const MslEvent(name: 'START', nick: 'frek'));
      h.fire('OPEN', text: '#frek-irc', nick: 'frek');
      expect(h.host.echoes, ['script loaded', 'opened #frek-irc']);
    });

    test('INPUT can halt the default so the composer stays quiet', () {
      h = ScriptHarness(source: r'on *:INPUT:*:{ if ($1 == !stop) { haltdef } }');
      expect(h.runtime.allowInput('#frek-irc', '!stop'), isFalse);
      expect(h.runtime.allowInput('#frek-irc', 'hello'), isTrue);
    });
  });

  group('matching', () {
    test('matchtext wildcards filter the event', () {
      h = ScriptHarness(source: r'on *:TEXT:hello*:#frek-irc:msg $chan matched');
      h.fire('TEXT', text: 'goodbye');
      expect(h.host.messages, isEmpty);
      h.fire('TEXT', text: 'hello there');
      expect(h.host.messages, ['#frek-irc|matched']);
    });

    test('channel patterns accept lists and wildcards', () {
      h = ScriptHarness(source: r'''
on *:TEXT:!hi *:#frek-irc,#flutter:msg $chan one
on *:TEXT:!yo *:#frek*:msg $chan two
''');
      h.fire('TEXT', text: '!hi there', channel: '#flutter');
      h.fire('TEXT', text: '!yo there', channel: '#frek-irc');
      h.fire('TEXT', text: '!hi there', channel: '#other');
      expect(h.host.messages, ['#flutter|one', '#frek-irc|two']);
    });

    test('a query window event uses the ? target', () {
      h = ScriptHarness(source: r'on *:TEXT:*:?:msg $nick you said $1-');
      h.fire('TEXT', text: 'ping', channel: null, target: 'frek');
      expect(h.host.messages, ['bob|you said ping']);
    });

    test('levels other than 1 are not fired', () {
      h = ScriptHarness(source: r'''
on 1:TEXT:*:#frek-irc:echo level one
on 2:TEXT:*:#frek-irc:echo level two
on *:TEXT:*:#frek-irc:echo catch all
''');
      h.fire('TEXT', text: 'hi');
      expect(h.host.echoes, ['level one', 'catch all']);
    });

    test('every matching event runs in declaration order', () {
      h = ScriptHarness(source: r'''
on *:TEXT:*:#frek-irc:echo first
on *:TEXT:hi*:#frek-irc:echo second
on *:TEXT:*:#frek-irc:echo third
''');
      final result = h.fire('TEXT', text: 'hi there');
      expect(result.eventsRun, 3);
      expect(h.host.echoes, ['first', 'second', 'third']);
    });

    test('disabled scripts never fire', () {
      h = ScriptHarness();
      h.load(r'on *:TEXT:*:#frek-irc:echo nope', name: 'off.mrc', enabled: false);
      h.fire('TEXT', text: 'hi');
      expect(h.host.echoes, isEmpty);
    });
  });

  group('aliases', () {
    test('aliases run as commands with parameters', () {
      h = ScriptHarness(source: r'''
alias shout { msg $chan $upper($1-) }
on *:TEXT:!shout *:#frek-irc:shout $2-
''');
      h.fire('TEXT', text: '!shout hello there');
      expect(h.host.messages, ['#frek-irc|HELLO THERE']);
    });

    test('aliases return values to identifiers', () {
      h = ScriptHarness(source: r'''
alias wrap { return [$1-] }
on *:TEXT:*:#frek-irc:msg $chan $wrap($1-)
''');
      h.fire('TEXT', text: 'hi there');
      expect(h.host.messages, ['#frek-irc|[hi there]']);
    });

    test('runaway alias recursion is caught by the depth budget', () {
      h = ScriptHarness(source: r'''
alias rloop { rloop }
on *:TEXT:*:#frek-irc:rloop
''');
      h.fire('TEXT', text: 'go');
      final errors = h.log.entries.where((entry) => entry.level == MslLogLevel.error);
      expect(errors, isNotEmpty);
    });
  });

  group('control flow', () {
    test('if / elseif / else picks one branch', () {
      h = ScriptHarness(source: r'''
on *:TEXT:*:#frek-irc:{
  if ($1 == a) { msg $chan A }
  elseif ($1 == b) { msg $chan B }
  else { msg $chan C }
}
''');
      h.fire('TEXT', text: 'a');
      h.fire('TEXT', text: 'b');
      h.fire('TEXT', text: 'z');
      expect(h.host.messages, ['#frek-irc|A', '#frek-irc|B', '#frek-irc|C']);
    });

    test('numeric and string comparisons', () {
      h = ScriptHarness(source: r'''
on *:TEXT:*:#frek-irc:{
  if ($1 > 5) { echo big }
  if ($1 < 5) { echo small }
  if ($1 == 5) { echo equal }
  if ($1 != 5) { echo different }
}
''');
      h.fire('TEXT', text: '9');
      h.fire('TEXT', text: '2');
      h.fire('TEXT', text: '5');
      expect(h.host.echoes, [
        'big', 'different',
        'small', 'different',
        'equal',
      ]);
    });

    test('is tests cover numbers, membership and wildcards', () {
      h = ScriptHarness(source: r'''
on *:TEXT:*:#frek-irc:{
  if ($1 isnum) { echo numeric }
  if ($1 isin hello) { echo inside }
  if ($1 iswm h*o) { echo wildcard }
  if ($1 isalpha) { echo alpha }
  if ($1 isletter) { echo letter }
  if (bob ison #frek-irc) { echo onchannel }
  if (alice isop #frek-irc) { echo isop }
}
''');
      h.fire('TEXT', text: 'hello');
      expect(h.host.echoes, ['inside', 'wildcard', 'alpha', 'onchannel', 'isop']);
    });

    test('while with /inc and /break', () {
      h = ScriptHarness(source: r'''
on *:TEXT:*:#frek-irc:{
  set %i 0
  while (%i < 10) {
    inc %i
    if (%i == 3) { break }
  }
  msg $chan stopped at %i
}
''');
      h.fire('TEXT', text: 'run');
      expect(h.host.messages, ['#frek-irc|stopped at 3']);
    });

    test('continue skips the rest of the body', () {
      h = ScriptHarness(source: r'''
on *:TEXT:*:#frek-irc:{
  set %i 0
  set %sum 0
  while (%i < 5) {
    inc %i
    if (%i == 2) { continue }
    inc %sum
  }
  msg $chan sum=%sum
}
''');
      h.fire('TEXT', text: 'run');
      expect(h.host.messages, ['#frek-irc|sum=4']);
    });

    test('goto jumps to a label', () {
      h = ScriptHarness(source: r'''
on *:TEXT:*:#frek-irc:{
  set %n 0
  :again
  inc %n
  if (%n < 3) { goto again }
  msg $chan n=%n
}
''');
      h.fire('TEXT', text: 'run');
      expect(h.host.messages, ['#frek-irc|n=3']);
    });

    test('halt stops later events for the same message', () {
      h = ScriptHarness(source: r'''
on *:TEXT:*:#frek-irc:{ echo mine | halt }
on *:TEXT:*:#frek-irc:echo later
''');
      final result = h.fire('TEXT', text: 'hi');
      expect(result.eventsRun, 1);
      expect(h.host.echoes, ['mine']);
    });
  });

  group('variables', () {
    test('/set, %var and /unset', () {
      h = ScriptHarness(source: r'''
on *:TEXT:!set *:#frek-irc:{ set %last $2- | msg $chan saved %last }
on *:TEXT:!get:#frek-irc:msg $chan last was %last
on *:TEXT:!clear:#frek-irc:{ unset %last | msg $chan cleared [%last] }
''');
      h.fire('TEXT', text: '!set something nice');
      h.fire('TEXT', text: '!get');
      h.fire('TEXT', text: '!clear');
      expect(h.host.messages, [
        '#frek-irc|saved something nice',
        '#frek-irc|last was something nice',
        '#frek-irc|cleared []',
      ]);
    });

    test('/var is local to the run', () {
      h = ScriptHarness(source: r'''
on *:TEXT:!local:#frek-irc:{ var %temp 7 | msg $chan temp=%temp }
on *:TEXT:!after:#frek-irc:msg $chan after=[%temp]
''');
      h.fire('TEXT', text: '!local');
      h.fire('TEXT', text: '!after');
      expect(h.host.messages, ['#frek-irc|temp=7', '#frek-irc|after=[]']);
    });
  });

  group('budgets', () {
    test('an endless while is stopped by the sandbox budget', () {
      h = ScriptHarness(source: r'on *:TEXT:*:#frek-irc:{ while (1) { } }');
      final result = h.fire('TEXT', text: 'spin');
      expect(result.errors, isNotEmpty);
      expect(h.log.entries.where((entry) => entry.level == MslLogLevel.error), isNotEmpty);
      h.load(r'on *:TEXT:*:#frek-irc:echo alive');
      h.fire('TEXT', text: 'hi');
      expect(h.host.echoes, contains('alive'));
    });
  });

  group('timers', () {
    test('/timer registers and /timer name off cancels', () {
      h = ScriptHarness(source: r'''
on *:TEXT:!t:#frek-irc:{ timer greet 1 60 msg $chan later }
on *:TEXT:!stop:#frek-irc:{ timer greet off }
''');
      h.fire('TEXT', text: '!t');
      expect(h.runtime.timerCount, 1);
      // Timers freeze their command at registration time, like mIRC.
      expect(h.runtime.timers.single.command, 'msg #frek-irc later');
      h.fire('TEXT', text: '!stop');
      expect(h.runtime.timerCount, 0);
    });
  });
}
