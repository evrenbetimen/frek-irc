/// Live network smoke test. Excluded from the default run by the `live` tag in
/// `dart_test.yaml`; run it with:
///
///   flutter test --tags live --run-skipped test/live/live_connect_test.dart
///
/// It registers two clients on irc.libera.chat over TLS so both directions are
/// deterministic: client A joins, sends, and asserts its own echo-message; the
/// second client proves delivery by receiving the line over the wire.
@Tags(['live'])
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:frek_irc/irc/client.dart';
import 'package:frek_irc/irc/events.dart';

void main() {
  test('connects to irc.libera.chat over TLS, joins, sends and receives', () async {
    final tag = Random().nextInt(9000) + 1000;
    final nick = 'frek$tag';
    final peerNick = 'frek${tag}b';

    final first = _LiveClient(nick, altNick: 'frek${tag}_');
    final second = _LiveClient(peerNick, altNick: 'frek${tag}b_');

    try {
      // --- Client A: register, negotiate caps, join channels -----------------
      final login = await first.login();
      // ignore: avoid_print
      print('\nLOGIN: nick=${login.nick} server=${login.serverName} '
          'caps=${login.enabledCapabilities.join(',')}');
      expect(login.nick, isNotEmpty);
      expect(login.enabledCapabilities, contains('server-time'));
      expect(login.enabledCapabilities, contains('echo-message'));
      expect(login.enabledCapabilities, contains('multi-prefix'));

      first.client.join('#frek-irc');
      final joined = await first.waitFor<JoinEvent>(
        where: (event) => event.isSelf && event.channel.toLowerCase() == '#frek-irc',
        timeout: const Duration(seconds: 45),
      );
      // ignore: avoid_print
      print('JOINED: ${joined.channel} as ${joined.nick}');

      first.client.join('#flutter');
      await first.waitFor<JoinEvent>(
        where: (event) => event.isSelf && event.channel.toLowerCase() == '#flutter',
        timeout: const Duration(seconds: 45),
      );
      // ignore: avoid_print
      print('JOINED: #flutter as ${first.client.nick}');

      // --- Client B: second connection so receive is deterministic -----------
      final peerLogin = await second.login();
      second.client.join('#frek-irc');
      await second.waitFor<JoinEvent>(
        where: (event) => event.isSelf && event.channel.toLowerCase() == '#frek-irc',
        timeout: const Duration(seconds: 45),
      );

      // B sees A in the channel's member list.
      await second.waitFor<MembersEvent>(
        where: (event) =>
            event.channel.toLowerCase() == '#frek-irc' &&
            event.members.any((member) => member.nick == first.client.nick),
        timeout: const Duration(seconds: 20),
      );

      // --- A sends; assert the echo and B's delivery -------------------------
      final text = 'frek phase 1 smoke test ${DateTime.now().millisecondsSinceEpoch}';
      first.client.privmsg('#frek-irc', text);
      final echo = await first.waitFor<ChatEvent>(
        where: (event) => event.isSelf && event.text == text,
        timeout: const Duration(seconds: 30),
      );
      // ignore: avoid_print
      print('ECHO from server: <${echo.nick}> ${echo.text} msgid=${echo.msgid} '
          'time=${echo.time.toIso8601String()}');
      expect(echo.msgid, isNotNull);
      expect(echo.kind, ChatKind.message);

      final delivered = await second.waitFor<ChatEvent>(
        where: (event) => !event.isSelf && event.text == text,
        timeout: const Duration(seconds: 30),
      );
      // ignore: avoid_print
      print('DELIVERED to ${peerLogin.nick}: <${delivered.nick}> ${delivered.text}');

      // --- B replies with formatting; A receives it --------------------------
      final reply = 'reply from the edge \x02bold\x02 \x034mint\x03';
      second.client.privmsg('#frek-irc', reply);
      final received = await first.waitFor<ChatEvent>(
        where: (event) => !event.isSelf && event.text.contains('reply from the edge'),
        timeout: const Duration(seconds: 30),
      );
      // ignore: avoid_print
      print('RECEIVED by ${first.client.nick}: <${received.nick}> ${received.text}');
      expect(received.nick, peerLogin.nick);

      // Ambient traffic from #flutter, if any is flowing, is a bonus proof.
      final ambient = first.events.whereType<ChatEvent>().where(
            (event) => event.target.toLowerCase() == '#flutter' && !event.isSelf,
          );
      if (ambient.isNotEmpty) {
        // ignore: avoid_print
        print('AMBIENT in #flutter: <${ambient.first.nick}> ${ambient.first.text}');
      }

      // ignore: avoid_print
      print('\n--- PROTOCOL LOG (A) ---');
      for (final line in first.protocolLog) {
        // ignore: avoid_print
        print(line);
      }
    } finally {
      await first.dispose(message: 'frek phase 1 test complete');
      await second.dispose(message: 'frek phase 1 test complete');
    }
  }, timeout: const Timeout(Duration(minutes: 4)));
}

class _LiveClient {
  _LiveClient(String nick, {String? altNick})
      : client = IrcClient(
          config: IrcClientConfig(
            host: 'irc.libera.chat',
            port: 6697,
            nick: nick,
            altNick: altNick,
            realName: 'Frek IRC phase 1 smoke test',
          ),
        ) {
    client.events.listen((event) {
      events.add(event);
      if (event is RawEvent) {
        protocolLog.add('${event.outgoing ? '>>' : '<<'} ${event.line}');
      }
    });
  }

  final IrcClient client;
  final List<IrcEvent> events = <IrcEvent>[];
  final List<String> protocolLog = <String>[];

  Future<LoggedInEvent> login() async {
    await client.connect();
    return waitFor<LoggedInEvent>(timeout: const Duration(seconds: 60));
  }

  Future<T> waitFor<T extends IrcEvent>({
    bool Function(T event)? where,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      for (final event in events) {
        if (event is T && (where == null || where(event))) return event;
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    throw TimeoutException(
      'No matching $T within $timeout; saw ${events.map((e) => e.runtimeType).toSet()}',
    );
  }

  Future<void> dispose({String message = 'bye'}) async {
    await client.disconnect(message: message);
    await client.dispose();
  }
}
