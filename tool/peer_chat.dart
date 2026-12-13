/// Dev helper: drives a second connection so the desktop app has a live
/// conversation to render (used for renders and manual QA). Not shipped in the
/// app bundle.
///
/// `dart run` builds native-asset hooks for the whole package graph, which is
/// slow for a throwaway script; the same conversation runs from
/// `test/live/peer_conversation_test.dart` under `flutter test`.
library;

import 'dart:async';

import 'package:frek_irc/irc/client.dart';
import 'package:frek_irc/irc/events.dart';

Future<void> main(List<String> args) async {
  final channel = args.isNotEmpty ? args.first : '#frek-irc';
  final client = IrcClient(
    config: IrcClientConfig(
      host: 'irc.libera.chat',
      port: 6697,
      nick: 'mira',
      altNick: 'mira_',
      realName: 'Mira (peer for Frek renders)',
    ),
  );
  final events = <String>[];
  client.events.listen((event) {
    if (event is RawEvent) events.add('${event.outgoing ? '>>' : '<<'} ${event.line}');
  });
  await client.connect();
  await Future<void>.delayed(const Duration(seconds: 3));
  client.join(channel);
  await Future<void>.delayed(const Duration(seconds: 2));

  final lines = <(String, bool)>[
    ('evening — did the new build land?', false),
    ('just pulled it. the \x02server-time\x02 handling finally looks right on reconnects', false),
    ('nice. does ⌘K search the archive or just channel names?', false),
    ('both — it hits the FTS5 index and jumps straight to the message', false),
    ('wraps the topic in \x034mint\x03 when someone sets it', true),
    ('still want SASL EXTERNAL wired to a client cert before we call it done', false),
    ('agreed. phase 2 list: history on join, more bouncer caps, then scripting', false),
  ];

  for (final (text, action) in lines) {
    if (action) {
      client.action(channel, text);
    } else {
      client.privmsg(channel, text);
    }
    await Future<void>.delayed(const Duration(milliseconds: 1400));
  }

  await Future<void>.delayed(const Duration(seconds: 2));
  client.part(channel, reason: 'back later');
  await Future<void>.delayed(const Duration(seconds: 1));
  await client.disconnect(message: 'done');
  await client.dispose();
  for (final line in events) {
    // ignore: avoid_print
    print(line);
  }
}
