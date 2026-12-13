import 'package:flutter_test/flutter_test.dart';
import 'package:frek_irc/irc/client.dart';
import 'package:frek_irc/irc/events.dart';
import 'package:frek_irc/irc/sasl.dart';

import 'support/fake_transport.dart';

const _lsCaps =
    'server-time message-tags echo-message multi-prefix away-notify account-tag '
    'extended-join batch sasl chathistory monitor setname draft/reply';

Future<void> _register(Harness harness) async {
  await harness.client.connect();
  await harness.pump();
  harness.transport.receive(':irc.test CAP * LS :$_lsCaps');
  await harness.pump();
  harness.transport.receive(':irc.test CAP * ACK :server-time message-tags echo-message '
      'multi-prefix away-notify account-tag extended-join batch chathistory monitor setname draft/reply');
  await harness.pump();
  harness.transport.receiveAll([
    ':irc.test 001 frek :Welcome to the Test Network, frek',
    ':irc.test 005 frek NETWORK=TestNet PREFIX=(ov)@+ CHANTYPES=# CASEMAPPING=rfc1459 '
        ':are supported by this server',
  ]);
  await harness.pump();
}

void main() {
  group('IrcClient over a fake transport', () {
    late Harness harness;

    tearDown(() async {
      await harness.dispose();
    });

    test('connects, negotiates CAP and registers', () async {
      harness = Harness();
      await harness.client.connect();
      await harness.pump();

      expect(harness.transport.endpoint!.host, 'irc.example.test');
      expect(harness.transport.endpoint!.port, 6697);
      expect(harness.transport.endpoint!.useTls, isTrue);
      expect(harness.transport.wrote('CAP LS 302'), isTrue);
      expect(harness.transport.wrote('NICK frek'), isTrue);
      expect(harness.transport.wrote('USER frek 0 * :Frek User'), isTrue);

      harness.transport.receive(':irc.test CAP * LS :$_lsCaps');
      await harness.pump();
      final requests = harness.transport.written('CAP REQ :');
      expect(requests, isNotEmpty);
      final requested = requests
          .expand((line) => line.substring('CAP REQ :'.length).split(' '))
          .toSet();
      expect(requested, containsAll(['server-time', 'echo-message', 'batch', 'chathistory']));
      expect(requested, isNot(contains('sasl')));

      harness.transport.receive(
        ':irc.test CAP * ACK :server-time echo-message batch chathistory',
      );
      await harness.pump();
      expect(harness.transport.wrote('CAP END'), isTrue);

      harness.transport.receiveAll([
        ':irc.test 001 frek :Welcome to the Test Network, frek',
        ':irc.test 005 frek NETWORK=TestNet PREFIX=(ov)@+ CHANTYPES=# :are supported by this server',
      ]);
      await harness.pump();

      final loggedIn = harness.lastOf<LoggedInEvent>();
      expect(loggedIn, isNotNull);
      expect(loggedIn!.nick, 'frek');
      expect(loggedIn.enabledCapabilities, contains('server-time'));
      expect(harness.client.phase, ConnectionPhase.connected);
      expect(harness.client.hasCapability('echo-message'), isTrue);

      final isupport = harness.lastOf<IsupportEvent>();
      expect(isupport, isNotNull);
      expect(isupport!.tokens['NETWORK'], 'TestNet');
      expect(harness.client.isupport.network, 'TestNet');
    });

    test('joins a channel, tracks members with prefixes and away state', () async {
      harness = Harness();
      await _register(harness);

      harness.client.join('#frek-irc');
      expect(harness.transport.wrote('JOIN #frek-irc'), isTrue);

      harness.transport.receiveAll([
        ':frek!frek@example.test JOIN #frek-irc',
        ':irc.test 353 frek = #frek-irc :@frek +bob alice',
        ':irc.test 366 frek #frek-irc :End of /NAMES list.',
      ]);
      await harness.pump();

      final members = harness.waitFor<MembersEvent>(
        where: (event) => event.channel == '#frek-irc' && event.members.length == 3,
      );
      final list = (await members).members;
      expect(list.map((m) => m.nick).toList(), ['frek', 'bob', 'alice']);
      expect(list[0].modes, contains('o'));
      expect(list[1].modes, contains('v'));
      expect(harness.client.channel('#frek-irc')!.joined, isTrue);

      harness.transport.receiveAll([
        ':bob!bob@example.org AWAY :out for coffee',
        ':frek!frek@example.test MODE #frek-irc +o alice',
      ]);
      await harness.pump();

      expect(harness.lastOf<AwayEvent>()?.away, isTrue);
      final updated = harness.client.channel('#frek-irc')!;
      expect(updated.members['bob']!.away, isTrue);
      expect(updated.members['alice']!.modes, contains('o'));
      expect(harness.lastOf<ModeEvent>()?.changes.single.mode, 'o');
    });

    test('routes channel, action, direct and notice traffic', () async {
      harness = Harness();
      await _register(harness);
      harness.transport.receive(':frek!frek@example.test JOIN #frek-irc');
      await harness.pump();

      harness.transport.receive(
        '@time=2026-12-13T10:00:00.000Z;msgid=abc;account=bob '
        ':bob!bob@example.org PRIVMSG #frek-irc :hello \x02frek\x02!',
      );
      await harness.pump();

      final chat = harness.waitFor<ChatEvent>(
        where: (event) => event.msgid == 'abc',
      );
      final message = await chat;
      expect(message.target, '#frek-irc');
      expect(message.nick, 'bob');
      expect(message.text, contains('\x02frek\x02'));
      expect(message.kind, ChatKind.message);
      expect(message.account, 'bob');
      expect(message.time, DateTime.utc(2026, 12, 13, 10));

      harness.transport.receive(
        ':bob!bob@example.org PRIVMSG #frek-irc :\x01ACTION waves at everyone\x01',
      );
      harness.transport.receive(':bob!bob@example.org PRIVMSG frek :private note');
      harness.transport.receive(':irc.test NOTICE * :*** Looking up your hostname');
      await harness.pump();

      final action = harness.waitFor<ChatEvent>(
        where: (event) => event.kind == ChatKind.action,
      );
      expect((await action).text, 'waves at everyone');

      final direct = harness.waitFor<ChatEvent>(where: (event) => event.target == 'bob');
      expect((await direct).text, 'private note');

      expect(harness.lastOf<ServerNoticeEvent>()?.text, contains('Looking up your hostname'));
      expect(harness.lastOf<ChatEvent>()!.isSelf, isFalse);
    });

    test('sends with echo-message and tags the reply when asked', () async {
      harness = Harness();
      await _register(harness);
      harness.transport.receive(':frek!frek@example.test JOIN #frek-irc');
      await harness.pump();

      harness.client.privmsg('#frek-irc', 'hi there');
      expect(harness.transport.wrote('PRIVMSG #frek-irc :hi there'), isTrue);

      harness.client.privmsg('#frek-irc', 'threaded', replyTo: 'abc');
      expect(
        harness.transport.wrote('@+draft/reply=abc PRIVMSG #frek-irc :threaded'),
        isTrue,
      );

      harness.transport.receive(
        '@msgid=self1 :frek!frek@example.test PRIVMSG #frek-irc :hi there',
      );
      await harness.pump();
      final echoed = harness.waitFor<ChatEvent>(where: (event) => event.msgid == 'self1');
      expect((await echoed).isSelf, isTrue);
    });

    test('replays a chathistory batch with server-time timestamps', () async {
      harness = Harness();
      await _register(harness);
      harness.transport.receive(':frek!frek@example.test JOIN #frek-irc');
      await harness.pump();

      harness.transport.receiveAll([
        ':irc.test BATCH +hist1 chathistory #frek-irc',
        '@batch=hist1;time=2026-12-12T08:00:00.000Z;msgid=h1 '
            ':bob!bob@example.org PRIVMSG #frek-irc :old line one',
        '@batch=hist1;time=2026-12-12T08:01:00.000Z;msgid=h2 '
            ':bob!bob@example.org PRIVMSG #frek-irc :old line two',
        ':irc.test BATCH -hist1',
      ]);
      await harness.pump();

      final history = harness.allOf<ChatEvent>().where((event) => event.isHistory).toList();
      expect(history, hasLength(2));
      expect(history.first.time, DateTime.utc(2026, 12, 12, 8));
      expect(history.last.msgid, 'h2');
    });

    test('handles nick changes, kicks and quits in channel state', () async {
      harness = Harness();
      await _register(harness);
      harness.transport.receiveAll([
        ':frek!frek@example.test JOIN #frek-irc',
        ':bob!bob@example.org JOIN #frek-irc',
        ':carol!carol@example.org JOIN #frek-irc',
      ]);
      await harness.pump();

      harness.transport.receive(':bob!bob@example.org NICK :robert');
      await harness.pump();
      expect(harness.lastOf<NickChangeEvent>()?.newNick, 'robert');
      expect(harness.client.channel('#frek-irc')!.members.containsKey('robert'), isTrue);
      expect(harness.client.channel('#frek-irc')!.members.containsKey('bob'), isFalse);

      harness.transport.receive(':frek!frek@example.test KICK #frek-irc robert :be nice');
      await harness.pump();
      expect(harness.lastOf<KickEvent>()?.nick, 'robert');
      expect(harness.client.channel('#frek-irc')!.members.containsKey('robert'), isFalse);

      harness.transport.receive(':carol!carol@example.org QUIT :gone');
      await harness.pump();
      expect(harness.lastOf<QuitEvent>()?.nick, 'carol');
      expect(harness.client.channel('#frek-irc')!.members, hasLength(1));
    });

    test('answers PING and keeps the link alive', () async {
      harness = Harness();
      await _register(harness);
      harness.transport.receive(':irc.test PING :token-42');
      await harness.pump();
      expect(harness.transport.wrote('PONG :token-42'), isTrue);
    });

    test('runs SASL PLAIN when credentials are configured', () async {
      harness = Harness(
        config: const IrcClientConfig(
          host: 'irc.example.test',
          nick: 'frek',
          sasl: SaslCredentials(
            mechanism: SaslMechanism.plain,
            account: 'frek',
            password: 'hunter2',
          ),
          requestedCapabilities: ['server-time', 'sasl'],
        ),
      );
      await harness.client.connect();
      await harness.pump();
      harness.transport.receive(':irc.test CAP * LS :server-time sasl');
      await harness.pump();
      expect(harness.transport.wrote('CAP REQ :server-time sasl'), isTrue);

      harness.transport.receive(':irc.test CAP * ACK :server-time sasl');
      await harness.pump();
      expect(harness.transport.wrote('AUTHENTICATE PLAIN'), isTrue);

      harness.transport.receive(':irc.test AUTHENTICATE +');
      await harness.pump();
      final line = harness.transport.written('AUTHENTICATE ').last;
      expect(line, isNot('AUTHENTICATE PLAIN'));
      expect(line.length, greaterThan('AUTHENTICATE '.length + 8));

      harness.transport.receive(':irc.test 903 frek :SASL authentication successful');
      await harness.pump();
      expect(harness.transport.wrote('CAP END'), isTrue);
      expect(harness.lastOf<SaslEvent>()?.outcome, SaslOutcome.success);
    });

    test('reconnects with backoff after the socket drops', () async {
      harness = Harness();
      await _register(harness);
      expect(harness.transports, hasLength(1));

      harness.transport.dropConnection();
      await harness.pump(const Duration(milliseconds: 5));
      expect(harness.client.phase, ConnectionPhase.reconnecting);
      expect(harness.lastOf<PhaseEvent>()?.retryIn, isNotNull);

      await harness.pump(const Duration(milliseconds: 120));
      expect(harness.transports, hasLength(2));
      expect(harness.transport.wrote('CAP LS 302'), isTrue);
    });

    test('falls back through alternate nicks when the first is taken', () async {
      harness = Harness();
      await harness.client.connect();
      await harness.pump();
      harness.transport.receiveAll([
        ':irc.test 433 * frek :Nickname is already in use',
        ':irc.test 433 * frek_ :Nickname is already in use',
      ]);
      await harness.pump();
      expect(harness.transport.wrote('NICK frek_'), isTrue);
      expect(harness.transport.written('NICK ').last, startsWith('NICK frek_'));
    });

    test('survives unknown numerics and unknown commands', () async {
      harness = Harness();
      await _register(harness);
      harness.transport.receiveAll([
        ':irc.test 999 frek :something new',
        ':irc.test WEIRDCMD a b :c',
      ]);
      await harness.pump();
      final notices = harness.allOf<ServerNoticeEvent>();
      expect(notices.any((n) => n.text.contains('something new')), isTrue);
      expect(notices.any((n) => n.text.contains('WEIRDCMD')), isTrue);
    });
  });
}
