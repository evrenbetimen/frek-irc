import 'package:frek_irc/data/models.dart';
import 'package:frek_irc/data/settings.dart';
import 'package:frek_irc/irc/events.dart';
import 'package:frek_irc/media/media_cache.dart';
import 'package:frek_irc/state/app_controller.dart';

export 'package:frek_irc/data/models.dart' show AppNotice, AppSnapshot, ChatMessage, NetworkView, ReplyDraft, Selection, TargetView, ThreadView;
export 'package:frek_irc/data/settings.dart' show AppSettings;
export 'package:frek_irc/irc/events.dart' show ConnectionPhase;

/// A controller with a fixed snapshot, so layout tests never touch a database,
/// a socket or a socket-adjacent timer.
class StubController extends AppController {
  StubController(this.fixture);

  final AppSnapshot fixture;
  final List<String> sentReplies = <String>[];
  int closeThreadCalls = 0;
  int cancelReplyCalls = 0;

  @override
  AppSnapshot build() => fixture;

  @override
  MediaCache? get mediaCache => null;

  @override
  Future<void> consumeJump() async {}

  @override
  void composerChanged() {}

  @override
  Future<void> sendMessage(String raw) async {}

  @override
  Future<void> sendThreadReply(String text) async => sentReplies.add(text);

  @override
  ChatMessage? messageByMsgId(String networkId, String targetName, String msgId) => null;

  @override
  Future<void> openThread(ChatMessage message) async {}

  @override
  void closeThread() {
    closeThreadCalls++;
  }

  @override
  void startReply(ChatMessage message) {}

  @override
  void cancelReply() {
    cancelReplyCalls++;
  }

  @override
  void requestJump(String msgId) {}

  @override
  Future<void> loadOlder() async {}

  @override
  void toggleNickList() {}

  @override
  void openPalette() {}

  @override
  Future<void> openDirectMessage(String networkId, String nick) async {}
}

const kFixtureNetworkId = 'net1';

ChatMessage fixtureMessage({
  required String nick,
  required String text,
  int minute = 0,
  String? msgId,
  String replyTo = '',
  bool isSelf = false,
}) {
  return ChatMessage(
    networkId: kFixtureNetworkId,
    target: '#frek-irc',
    nick: nick,
    text: text,
    time: DateTime.utc(2026, 12, 13, 10, minute),
    msgId: msgId,
    replyTo: replyTo,
    isSelf: isSelf,
  );
}

AppSnapshot fixtureSnapshot({
  ThreadView? thread,
  ReplyDraft? replyDraft,
  String? focusedMessageId,
}) {
  const record = NetworkRecord(
    id: kFixtureNetworkId,
    name: 'Libera.Chat',
    host: 'irc.libera.chat',
    nick: 'frek',
    autoConnect: true,
  );
  final messages = <ChatMessage>[
    fixtureMessage(nick: 'ada', text: 'anyone using threads?', msgId: 'root-1'),
    fixtureMessage(nick: 'bob', text: 'yes, over draft/reply', minute: 1, msgId: 'reply-1', replyTo: 'root-1'),
    fixtureMessage(nick: 'cleo', text: 'and the local archive keeps them', minute: 2),
    fixtureMessage(nick: 'frek', text: 'I can jump to the root', minute: 3, isSelf: true),
  ];
  return AppSnapshot(
    networks: [
      NetworkView(
        record: record,
        phase: ConnectionPhase.connected,
        currentNick: 'frek',
        serverName: 'libera.chat',
        networkName: 'Libera.Chat',
        targets: [
          TargetView(
            name: '#frek-irc',
            messages: messages,
            members: const [
              IrcMemberSnapshot(nick: 'ada'),
              IrcMemberSnapshot(nick: 'bob', modes: {'o'}),
              IrcMemberSnapshot(nick: 'cleo', away: true),
              IrcMemberSnapshot(nick: 'frek'),
            ],
            topic: 'Frek IRC — a client with an archive',
            joined: true,
          ),
        ],
        enabledCaps: const {'draft/reply', 'echo-message', 'server-time'},
      ),
    ],
    selection: const Selection(networkId: kFixtureNetworkId, target: '#frek-irc'),
    ready: true,
    settings: const AppSettings(),
    thread: thread,
    replyDraft: replyDraft,
    focusedMessageId: focusedMessageId,
  );
}

