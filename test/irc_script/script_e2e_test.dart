import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:frek_irc/irc/client.dart';
import 'package:frek_irc/irc/events.dart';
import 'package:frek_irc/script/msl_ast.dart';
import 'package:frek_irc/script/msl_events.dart';
import 'package:frek_irc/script/msl_host.dart';
import 'package:frek_irc/script/msl_parser.dart';
import 'package:frek_irc/script/msl_runtime.dart';

import '../support/fake_transport.dart';

/// Minimal app-shaped host: it forwards script actions to the real client and
/// keeps just enough state for the identifiers the script touches.
class ClientMslHost implements MslHost {
  ClientMslHost(this.client);

  final IrcClient client;
  final List<String> echoed = <String>[];
  final Map<String, List<String>> channelMembers = <String, List<String>>{};
  final Map<String, String> channelTopics = <String, String>{};
  final Map<String, String> files = <String, String>{};

  @override
  String get myNick => client.nick;

  @override
  String get networkName => 'TestNet';

  @override
  String get serverName => client.config.host;

  @override
  int get serverPort => client.config.port;

  @override
  String? get activeWindow =>
      channelMembers.isEmpty ? null : channelMembers.keys.first;

  @override
  bool get activeWindowIsChannel => activeWindow != null;

  @override
  List<String> channels() => channelMembers.keys.toList();

  @override
  List<String> members(String channel) => channelMembers[channel] ?? const <String>[];

  @override
  bool isOnChannel(String channel, String nick) =>
      members(channel).contains(nick) || nick == myNick;

  @override
  bool isOp(String channel, String nick) =>
      members(channel).contains('@$nick');

  @override
  List<String> channelsWithNick(String nick) => channelMembers.entries
      .where((entry) => entry.value.contains(nick))
      .map((entry) => entry.key)
      .toList();

  @override
  String topic(String channel) => channelTopics[channel] ?? '';

  @override
  String channelModes(String channel) => '+nt';

  @override
  String? account(String nick) => null;

  @override
  String addressOf(String nick) => '$nick!~$nick@example.org';

  @override
  void sendRaw(String line) => client.raw(line);

  @override
  void sendMessage(String target, String text) => client.privmsg(target, text);

  @override
  void sendAction(String target, String text) => client.action(target, text);

  @override
  void sendNotice(String target, String text) => client.notice(target, text);

  @override
  void sendCtcp(String target, String type, [String? argument]) =>
      client.raw('PRIVMSG $target :\x01$type${argument == null ? '' : ' $argument'}\x01');

  @override
  void join(String channel) {
    channelMembers.putIfAbsent(channel, () => <String>[myNick]);
    client.join(channel);
  }

  @override
  void part(String channel, [String? reason]) {
    channelMembers.remove(channel);
    client.part(channel, reason: reason ?? '');
  }

  @override
  void kick(String channel, String nick, [String? reason]) =>
      client.kick(channel, nick, reason: reason ?? '');

  @override
  void setMode(String target, String modes) => client.setMode(target, modes);

  @override
  void setTopic(String channel, String topic) {
    channelTopics[channel] = topic;
    client.setTopic(channel, topic);
  }

  @override
  void changeNick(String nick) => client.setNick(nick);

  @override
  void setAway([String? message]) => client.away(message);

  @override
  void whois(String nick) => client.whois(nick);

  @override
  void quit([String? reason]) => client.quit(reason ?? 'Leaving');

  @override
  void hop(String channel) {}

  @override
  void echo(String text, {String? window}) => echoed.add(text);

  @override
  void clearWindow(String? window) {}

  @override
  void closeWindow(String? window) {}

  @override
  String? readScriptFile(String name, {int? line}) {
    final content = files[name];
    if (content == null) return null;
    if (line == null) return content;
    final lines = content.split('\n');
    if (line < 1 || line > lines.length) return '';
    return lines[line - 1];
  }

  @override
  bool writeScriptFile(String name, String text, {bool append = false, bool clear = false}) {
    if (name.contains('..')) return false;
    final existing = clear || !append ? '' : (files[name] ?? '');
    files[name] = existing.isEmpty ? text : '$existing\n$text';
    return true;
  }

  @override
  List<String> listScriptFiles() => files.keys.toList();

  @override
  String dccCommand(String action, List<String> arguments) => '';

  @override
  void debug(String script, String message) {}
}

/// Wires the client's typed events into the script runtime, the way the app
/// does, and keeps a light channel roster for identifiers.
class ScriptBridge {
  ScriptBridge(this.client, this.host, this.runtime) {
    subscription = client.events.listen((event) {
      final mapped = mslEventFromIrc(
        event,
        myNick: client.nick,
        networkName: host.networkName,
        serverName: host.serverName,
        serverPort: host.serverPort,
      );
      if (event is JoinEvent) {
        host.channelMembers.putIfAbsent(event.channel, () => <String>[]);
        if (!host.channelMembers[event.channel]!.contains(event.nick)) {
          host.channelMembers[event.channel]!.add(event.nick);
        }
      }
      if (event is PartEvent) {
        host.channelMembers[event.channel]?.remove(event.nick);
      }
      if (event is TopicEvent) {
        host.channelTopics[event.channel] = event.topic;
      }
      if (mapped != null) runtime.dispatch(mapped);
    });
  }

  final IrcClient client;
  final ClientMslHost host;
  final MslRuntime runtime;
  late final StreamSubscription<IrcEvent> subscription;

  void dispose() => subscription.cancel();
}

const _script = r'''
; A realistic little frek script: auto-reply, highlight watch and a greet.
alias helpText { return Commands: !time, !who, !seen }

on *:START:echo Script loaded for $me

on *:TEXT:!help:#frek-irc:msg $chan $helpText

on *:TEXT:!time:#frek-irc:msg $chan it is $time here

on *:TEXT:!who:#frek-irc:{
  set %i 1
  set %list
  while ($ialchan(*,#frek-irc,%i) != $null) {
    set %list $addtok(%list,$gettok($ialchan(*,#frek-irc,%i),1,33),32)
    inc %i
  }
  msg $chan members: %list
}

on *:TEXT:*:#frek-irc:{
  if ($istok($1-,$me,32)) { echo highlight from $nick in $chan: $1- }
}

on *:JOIN:#frek-irc:{
  if ($nick != $me) { msg $chan $+(welcome ,$nick,!) }
}

on *:INPUT:*:{
  if ($1 == !quit) { haltdef }
}
''';

Future<void> register(Harness harness) async {
  await harness.client.connect();
  await harness.pump();
  harness.transport.receive(':irc.test CAP * LS :server-time message-tags echo-message multi-prefix');
  await harness.pump();
  harness.transport.receive(':irc.test CAP * ACK :server-time message-tags echo-message');
  await harness.pump();
  harness.transport.receiveAll(<String>[
    ':irc.test 001 frek :Welcome to the Test Network, frek',
    ':irc.test 005 frek NETWORK=TestNet PREFIX=(ov)@+ CHANTYPES=# CASEMAPPING=rfc1459 '
        ':are supported by this server',
  ]);
  await harness.pump();
}

void main() {
  late Harness harness;
  late ClientMslHost host;
  late MslRuntime runtime;
  late ScriptBridge bridge;

  setUp(() async {
    harness = Harness();
    await register(harness);
    host = ClientMslHost(harness.client);
    final log = MslDebugLog();
    runtime = MslRuntime(host: host, log: log);
    bridge = ScriptBridge(harness.client, host, runtime);
    final parsed = MslParser(scriptId: 'frek.mrc', scriptName: 'frek.mrc').parse(_script);
    runtime.load(<MslScript>[
      MslScript(id: 'frek.mrc', name: 'frek.mrc', source: _script)
        ..events.addAll(parsed.events)
        ..aliases.addAll(parsed.aliases)
        ..issues.addAll(parsed.issues),
    ]);
    harness.transport.receive(':frek!frek@example.org JOIN #frek-irc');
    await harness.pump();
  });

  tearDown(() async {
    bridge.dispose();
    runtime.dispose();
    await harness.dispose();
  });

  test('an end-to-end script run drives real client traffic', () async {
    harness.transport.receive(':alice!alice@example.org JOIN #frek-irc');
    harness.transport.receive(':alice!alice@example.org PRIVMSG #frek-irc :!who');
    await harness.pump();
    expect(
      harness.transport.written('PRIVMSG #frek-irc :'),
      contains('PRIVMSG #frek-irc :members: frek alice'),
    );

    harness.transport.receive(':alice!alice@example.org PRIVMSG #frek-irc :!help');
    await harness.pump();
    expect(
      harness.transport.written('PRIVMSG #frek-irc :'),
      contains('PRIVMSG #frek-irc :Commands: !time, !who, !seen'),
    );

    harness.transport.receive(':alice!alice@example.org PRIVMSG #frek-irc :is frek around?');
    await harness.pump();
    expect(host.echoed, contains('highlight from alice in #frek-irc: is frek around?'));

    harness.transport.receive(':carol!carol@example.org JOIN #frek-irc');
    await harness.pump();
    expect(
      harness.transport.written('PRIVMSG #frek-irc :'),
      contains('PRIVMSG #frek-irc :welcome carol!'),
    );
  });

  test('a script can stop the composer from sending', () {
    expect(runtime.allowInput('#frek-irc', '!quit'), isFalse);
    expect(runtime.allowInput('#frek-irc', 'hello there'), isTrue);
  });

  test('a runaway script cannot flood the connection', () async {
    final runaway = MslParser(scriptId: 'bad.mrc', scriptName: 'bad.mrc').parse(r'''
on *:TEXT:!spin:*:{ while (1) { msg $chan spin } }
''');
    runtime.load(<MslScript>[
      MslScript(id: 'bad.mrc', name: 'bad.mrc', source: '')
        ..events.addAll(runaway.events),
    ]);
    harness.transport.receive(':bob!bob@example.org PRIVMSG #frek-irc :!spin');
    await harness.pump(const Duration(milliseconds: 60));
    final spun = harness.transport.written('PRIVMSG #frek-irc :spin');
    expect(spun.length, lessThan(200));
    expect(harness.transport.open, isTrue);
  });
}
