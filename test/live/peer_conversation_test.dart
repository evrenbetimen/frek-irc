/// Live two-client conversation test. Also used to fill the desktop app with a
/// realistic conversation for renders. Run with:
///
///   flutter test --tags live --run-skipped test/live/peer_conversation_test.dart
@Tags(['live'])
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:frek_irc/irc/client.dart';
import 'package:frek_irc/irc/events.dart';

void main() {
  test('two live clients exchange a formatted conversation', () async {
    final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
    final channel = '#frek-irc';
    final listener = IrcClient(
      config: IrcClientConfig(
        host: 'irc.libera.chat',
        port: 6697,
        nick: 'frek_l$stamp',
        altNick: 'frek_l${stamp}_',
        realName: 'Frek listener',
      ),
    );
    final speaker = IrcClient(
      config: IrcClientConfig(
        host: 'irc.libera.chat',
        port: 6697,
        nick: 'mira$stamp',
        altNick: 'mira${stamp}_',
        realName: 'Mira',
      ),
    );
    final listenerEvents = <IrcEvent>[];
    final speakerEvents = <IrcEvent>[];
    listener.events.listen(listenerEvents.add);
    speaker.events.listen(speakerEvents.add);

    try {
      await listener.connect();
      await _waitFor<LoggedInEvent>(listenerEvents, const Duration(seconds: 60));
      listener.join(channel);
      await _waitFor<JoinEvent>(
        listenerEvents,
        const Duration(seconds: 45),
        where: (event) => event.isSelf,
      );

      await speaker.connect();
      await _waitFor<LoggedInEvent>(speakerEvents, const Duration(seconds: 60));
      speaker.join(channel);
      await _waitFor<JoinEvent>(
        speakerEvents,
        const Duration(seconds: 45),
        where: (event) => event.isSelf,
      );
      speaker.setTopic(
        channel,
        'Phase 1 · IRCv3 engine, FTS5 archive, ⌘K — the 2027 successor to mIRC',
      );
      await Future<void>.delayed(const Duration(seconds: 2));

      final lines = <String>[
        'evening — did the new build land?',
        'just pulled it. the \x02server-time\x02 handling finally looks right on reconnects',
        'nice. does ⌘K search the archive or just channel names?',
        'both — it hits the FTS5 index and jumps straight to the message',
        'wraps the topic in \x034mint\x03 when someone sets it',
        'still want SASL EXTERNAL wired to a client cert before we call it done',
        'agreed. phase 2 list: history on join, more bouncer caps, then scripting',
      ];

      for (var i = 0; i < lines.length; i++) {
        if (i == 4) {
          speaker.action(channel, 'sets the topic to “phase 1 shipping”');
        } else {
          speaker.privmsg(channel, lines[i]);
        }
        await Future<void>.delayed(const Duration(milliseconds: 2200));
      }
      await Future<void>.delayed(const Duration(seconds: 2));
      speaker.part(channel, reason: 'back later');

      final received = listenerEvents
          .whereType<ChatEvent>()
          .where((event) => !event.isSelf && event.target == channel)
          .toList();
      // ignore: avoid_print
      print('LISTENER SAW ${received.length} lines:');
      for (final event in received) {
        // ignore: avoid_print
        print('  <${event.nick}> ${event.kind.name}: ${event.text}');
      }
      expect(received.length, greaterThanOrEqualTo(7));
      expect(received.any((event) => event.kind == ChatKind.action), isTrue);
      expect(received.map((event) => event.nick).toSet(), hasLength(1));
      final times = received.map((event) => event.time).toList();
      for (var i = 1; i < times.length; i++) {
        expect(times[i].isBefore(times[i - 1]), isFalse);
      }

      final part = await _waitFor<PartEvent>(
        listenerEvents,
        const Duration(seconds: 20),
        where: (event) => !event.isSelf,
      );
      // ignore: avoid_print
      print('PART: ${part.nick} left ${part.channel} (${part.reason})');
    } finally {
      await listener.disconnect();
      await listener.dispose();
      await speaker.disconnect();
      await speaker.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 4)));
}

Future<T> _waitFor<T extends IrcEvent>(
  List<IrcEvent> events,
  Duration timeout, {
  bool Function(T event)? where,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    for (final event in events) {
      if (event is T && (where == null || where(event))) return event;
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  throw TimeoutException('No matching $T within $timeout');
}
