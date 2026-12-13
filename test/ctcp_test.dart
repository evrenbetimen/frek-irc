import 'package:flutter_test/flutter_test.dart';
import 'package:frek_irc/irc/events.dart';

import 'support/fake_transport.dart';

const _caps = 'server-time message-tags echo-message';

Future<void> _register(Harness harness) async {
  await harness.client.connect();
  await harness.pump();
  harness.transport.receive(':irc.test CAP * LS :$_caps');
  await harness.pump();
  harness.transport.receive(':irc.test CAP * ACK :$_caps');
  await harness.pump();
  harness.transport.receiveAll(<String>[
    ':irc.test 001 frek :Welcome',
    ':irc.test 005 frek PREFIX=(ov)@+ CHANTYPES=# :are supported by this server',
  ]);
  await harness.pump();
}

void main() {
  late Harness harness;

  setUp(() async {
    harness = Harness();
    await _register(harness);
  });

  tearDown(() async {
    await harness.dispose();
  });

  test('a DCC offer arrives as a CtcpEvent without server-notice noise', () async {
    harness.transport.receive(
      ':alice!a@example.org PRIVMSG frek :\x01DCC SEND "mix final.mp3" 3232235777 5000 4096\x01',
    );
    await harness.pump();

    final ctcp = harness.lastOf<CtcpEvent>();
    expect(ctcp, isNotNull);
    expect(ctcp!.verb, 'DCC');
    expect(ctcp.nick, 'alice');
    expect(ctcp.body, contains('DCC SEND'));
    expect(harness.events.whereType<ServerNoticeEvent>(), isEmpty);
  });

  test('ACTION is still a chat action, not a CTCP event', () async {
    harness.transport.receive(':bob!b@example.org PRIVMSG #frek-irc :\x01ACTION waves\x01');
    await harness.pump();
    expect(harness.events.whereType<CtcpEvent>(), isEmpty);
    final chat = harness.lastOf<ChatEvent>();
    expect(chat!.kind, ChatKind.action);
    expect(chat.text, 'waves');
  });

  test('VERSION answers and stays quiet on the event stream', () async {
    harness.transport.receive(':carol!c@example.org PRIVMSG frek :\x01VERSION\x01');
    await harness.pump();
    expect(harness.transport.written('NOTICE carol'), isNotEmpty);
    expect(harness.events.whereType<CtcpEvent>(), isEmpty);
  });
}
