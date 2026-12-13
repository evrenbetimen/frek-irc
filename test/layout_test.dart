import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frek_irc/data/models.dart';
import 'package:frek_irc/data/settings.dart';
import 'package:frek_irc/irc/events.dart';
import 'package:frek_irc/media/media_cache.dart';
import 'package:frek_irc/state/app_controller.dart';
import 'package:frek_irc/ui/chat_view.dart';
import 'package:frek_irc/ui/thread_pane.dart';
import 'package:frek_irc/ui/theme.dart';
import 'package:frek_irc/ui/welcome_view.dart';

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

const _networkId = 'net1';

ChatMessage _message({
  required String nick,
  required String text,
  int minute = 0,
  String? msgId,
  String replyTo = '',
  bool isSelf = false,
}) {
  return ChatMessage(
    networkId: _networkId,
    target: '#frek-irc',
    nick: nick,
    text: text,
    time: DateTime.utc(2026, 12, 13, 10, minute),
    msgId: msgId,
    replyTo: replyTo,
    isSelf: isSelf,
  );
}

AppSnapshot _snapshot({
  ThreadView? thread,
  ReplyDraft? replyDraft,
  String? focusedMessageId,
}) {
  const record = NetworkRecord(
    id: _networkId,
    name: 'Libera.Chat',
    host: 'irc.libera.chat',
    nick: 'frek',
    autoConnect: true,
  );
  final messages = <ChatMessage>[
    _message(nick: 'ada', text: 'anyone using threads?', msgId: 'root-1'),
    _message(nick: 'bob', text: 'yes, over draft/reply', minute: 1, msgId: 'reply-1', replyTo: 'root-1'),
    _message(nick: 'cleo', text: 'and the local archive keeps them', minute: 2),
    _message(nick: 'frek', text: 'I can jump to the root', minute: 3, isSelf: true),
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
    selection: const Selection(networkId: _networkId, target: '#frek-irc'),
    ready: true,
    settings: const AppSettings(),
    thread: thread,
    replyDraft: replyDraft,
    focusedMessageId: focusedMessageId,
  );
}

Widget _app(AppSnapshot snapshot, {required Size size}) {
  return ProviderScope(
    overrides: [
      appControllerProvider.overrideWith(() => StubController(snapshot)),
    ],
    child: MaterialApp(
      theme: buildFrekTheme(),
      home: Scaffold(
        backgroundColor: FrekColors.background,
        drawer: const Drawer(width: 280, child: SizedBox.shrink()),
        body: const ChatView(),
      ),
    ),
  );
}

void main() {
  group('compact layout', () {
    testWidgets('a 390x844 phone-sized window lays out without overflow', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_app(_snapshot(), size: const Size(390, 844)));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('frek-irc'), findsOneWidget);
      expect(find.text('anyone using threads?'), findsOneWidget);
      expect(find.text('Message #frek-irc'), findsOneWidget);
    });

    testWidgets('the hamburger opens the sidebar drawer', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appControllerProvider.overrideWith(() => StubController(_snapshot())),
          ],
          child: MaterialApp(
            theme: buildFrekTheme(),
            home: Scaffold(
              drawer: const Drawer(width: 280, child: Text('sidebar here')),
              body: const ChatView(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Channels'));
      await tester.pumpAndSettle();
      expect(find.text('sidebar here'), findsOneWidget);
    });

    testWidgets('compact hides the nick list and the thread pane', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final thread = ThreadView(
        networkId: _networkId,
        target: '#frek-irc',
        root: _message(nick: 'ada', text: 'anyone using threads?', msgId: 'root-1'),
        replies: [
          _message(nick: 'bob', text: 'yes, over draft/reply', minute: 1, msgId: 'reply-1', replyTo: 'root-1'),
        ],
      );
      await tester.pumpWidget(_app(_snapshot(thread: thread), size: const Size(390, 844)));
      await tester.pumpAndSettle();

      expect(find.text('Thread'), findsNothing);
      expect(find.byType(ThreadPane), findsNothing);
      expect(find.text('ada'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a tablet window at 768 dp keeps the desktop affordances', (tester) async {
      await tester.binding.setSurfaceSize(const Size(768, 1024));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_app(_snapshot(), size: const Size(768, 1024)));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byTooltip('Channels'), findsNothing);
      expect(find.text('Message #frek-irc'), findsOneWidget);
    });

    testWidgets('a wide window shows the thread pane beside the log', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final thread = ThreadView(
        networkId: _networkId,
        target: '#frek-irc',
        root: _message(nick: 'ada', text: 'anyone using threads?', msgId: 'root-1'),
        replies: [
          _message(nick: 'bob', text: 'yes, over draft/reply', minute: 1, msgId: 'reply-1', replyTo: 'root-1'),
        ],
      );
      await tester.pumpWidget(_app(_snapshot(thread: thread), size: const Size(1400, 900)));
      await tester.pumpAndSettle();

      expect(find.byType(ThreadPane), findsOneWidget);
      expect(find.text('Thread'), findsOneWidget);
      expect(find.text('1 reply'), findsOneWidget);
      expect(find.text('yes, over draft/reply'), findsWidgets);
    });
  });

  group('compact affordances', () {
    testWidgets('the reply strip shows the original and cancels', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final stub = StubController(
        _snapshot(
          replyDraft: const ReplyDraft(
            networkId: _networkId,
            target: '#frek-irc',
            msgId: 'root-1',
            nick: 'ada',
            text: 'anyone using threads?',
          ),
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appControllerProvider.overrideWith(() => stub)],
          child: MaterialApp(
            theme: buildFrekTheme(),
            home: const Scaffold(body: ChatView()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ada'), findsWidgets);
      expect(find.textContaining('anyone using threads?'), findsWidgets);

      await tester.tap(find.byTooltip('Cancel reply (esc)'));
      await tester.pumpAndSettle();
      expect(stub.cancelReplyCalls, 1);
    });
  });

  group('thread pane', () {
    testWidgets('sending from the thread composer answers the root', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final stub = StubController(_snapshot());
      final thread = ThreadView(
        networkId: _networkId,
        target: '#frek-irc',
        root: _message(nick: 'ada', text: 'anyone using threads?', msgId: 'root-1'),
        replies: [
          _message(nick: 'bob', text: 'yes, over draft/reply', minute: 1, msgId: 'reply-1', replyTo: 'root-1'),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appControllerProvider.overrideWith(() => stub)],
          child: MaterialApp(
            theme: buildFrekTheme(),
            home: Scaffold(body: ThreadPane(thread: thread)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'count me in');
      await tester.tap(find.byTooltip('Send reply'));
      await tester.pumpAndSettle();

      expect(stub.sentReplies, ['count me in']);
    });

    testWidgets('closing the pane returns to the channel', (tester) async {
      final stub = StubController(_snapshot());
      final thread = ThreadView(
        networkId: _networkId,
        target: '#frek-irc',
        root: _message(nick: 'ada', text: 'root', msgId: 'root-1'),
        replies: const [],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appControllerProvider.overrideWith(() => stub)],
          child: MaterialApp(
            theme: buildFrekTheme(),
            home: Scaffold(body: ThreadPane(thread: thread)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close thread'));
      await tester.pumpAndSettle();
      expect(stub.closeThreadCalls, 1);
    });
  });

  group('welcome screen', () {
    testWidgets('offers Libera and the manual path, and fits a phone', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final stub = StubController(const AppSnapshot(ready: true));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appControllerProvider.overrideWith(() => stub)],
          child: MaterialApp(theme: buildFrekTheme(), home: const WelcomeView()),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Welcome to Frek IRC'), findsOneWidget);
      expect(find.text('Libera.Chat · #frek-irc'), findsOneWidget);
      expect(find.text('Add a network'), findsOneWidget);
    });
  });
}
