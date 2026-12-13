import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frek_irc/state/app_controller.dart';
import 'package:frek_irc/ui/chat_view.dart';
import 'package:frek_irc/ui/thread_pane.dart';
import 'package:frek_irc/ui/theme.dart';
import 'package:frek_irc/ui/welcome_view.dart';

import 'package:frek_irc/ui/network_rail.dart';
import 'package:frek_irc/ui/shell.dart';

import 'support/stub_controller.dart';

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

      await tester.pumpWidget(_app(fixtureSnapshot(), size: const Size(390, 844)));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('frek-irc'), findsOneWidget);
      // The log line plus the quote above bob's reply.
      expect(find.text('anyone using threads?'), findsNWidgets(2));
      expect(find.textContaining('anyone using threads?'), findsWidgets);
      expect(find.text('Message #frek-irc'), findsOneWidget);
    });

    testWidgets('the hamburger opens the sidebar drawer', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appControllerProvider.overrideWith(() => StubController(fixtureSnapshot())),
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
        networkId: kFixtureNetworkId,
        target: '#frek-irc',
        root: fixtureMessage(nick: 'ada', text: 'anyone using threads?', msgId: 'root-1'),
        replies: [
          fixtureMessage(nick: 'bob', text: 'yes, over draft/reply', minute: 1, msgId: 'reply-1', replyTo: 'root-1'),
        ],
      );
      await tester.pumpWidget(_app(fixtureSnapshot(thread: thread), size: const Size(390, 844)));
      await tester.pumpAndSettle();

      expect(find.text('Thread'), findsNothing);
      expect(find.byType(ThreadPane), findsNothing);
      expect(find.text('ada'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a notification the OS will not deliver still shows in-app', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appControllerProvider.overrideWith(
              () => StubController(fixtureSnapshot().copyWith(
                notice: const AppNotice(
                  id: 1,
                  title: 'ada in #frek-irc',
                  body: 'the toast fallback works',
                  payload: 'net1|#frek-irc',
                ),
              )),
            ),
          ],
          child: MaterialApp(theme: buildFrekTheme(), home: const Shell()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ada in #frek-irc'), findsOneWidget);
      expect(find.text('the toast fallback works'), findsOneWidget);
      expect(find.byTooltip('Dismiss'), findsOneWidget);
    });

    testWidgets('a tablet window at 768 dp keeps the desktop affordances', (tester) async {
      await tester.binding.setSurfaceSize(const Size(768, 1024));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_app(fixtureSnapshot(), size: const Size(768, 1024)));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byTooltip('Channels'), findsNothing);
      expect(find.text('Message #frek-irc'), findsOneWidget);
    });

    testWidgets('a wide window shows the thread pane beside the log', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final thread = ThreadView(
        networkId: kFixtureNetworkId,
        target: '#frek-irc',
        root: fixtureMessage(nick: 'ada', text: 'anyone using threads?', msgId: 'root-1'),
        replies: [
          fixtureMessage(nick: 'bob', text: 'yes, over draft/reply', minute: 1, msgId: 'reply-1', replyTo: 'root-1'),
        ],
      );
      await tester.pumpWidget(_app(fixtureSnapshot(thread: thread), size: const Size(1400, 900)));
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
        fixtureSnapshot(
          replyDraft: const ReplyDraft(
            networkId: kFixtureNetworkId,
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

      final stub = StubController(fixtureSnapshot());
      final thread = ThreadView(
        networkId: kFixtureNetworkId,
        target: '#frek-irc',
        root: fixtureMessage(nick: 'ada', text: 'anyone using threads?', msgId: 'root-1'),
        replies: [
          fixtureMessage(nick: 'bob', text: 'yes, over draft/reply', minute: 1, msgId: 'reply-1', replyTo: 'root-1'),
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
      final stub = StubController(fixtureSnapshot());
      final thread = ThreadView(
        networkId: kFixtureNetworkId,
        target: '#frek-irc',
        root: fixtureMessage(nick: 'ada', text: 'root', msgId: 'root-1'),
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

  group('phase 7 workspace', () {
    Future<void> pumpShell(WidgetTester tester, Size size, AppSnapshot snapshot) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appControllerProvider.overrideWith(() => StubController(snapshot))],
          child: MaterialApp(
            theme: buildFrekTheme(),
            home: const Scaffold(body: Shell()),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('the rail and the channel column frame the workspace', (tester) async {
      await pumpShell(tester, const Size(1180, 760), fixtureSnapshot());

      expect(tester.takeException(), isNull);
      expect(find.byType(NetworkRail), findsOneWidget);
      // The column is titled by the network, not by the app.
      expect(find.text('Libera.Chat'), findsOneWidget);
      expect(find.text('CHANNELS'), findsOneWidget);
      expect(find.text('Search or jump to…'), findsOneWidget);
      // One row per open target, and the channel name without its hash.
      expect(find.text('frek-irc'), findsWidgets);
    });

    testWidgets('the member list groups by prefix', (tester) async {
      await pumpShell(tester, const Size(1400, 860), fixtureSnapshot());

      expect(tester.takeException(), isNull);
      expect(find.text('OPS — 1'), findsOneWidget);
      expect(find.text('MEMBERS — 3'), findsOneWidget);
    });

    testWidgets('the compact log keeps its avatar gutter and starts at the top', (tester) async {
      await pumpShell(tester, const Size(390, 844), fixtureSnapshot());

      expect(tester.takeException(), isNull);
      // The avatar is what anchors a row at 390 dp; without it the log reads as
      // a wall of coloured nicknames.
      expect(find.byKey(const ValueKey('avatar-root-1')), findsOneWidget);
      // A short log fills from the top instead of floating above the composer.
      final firstLine = tester.getTopLeft(find.text('anyone using threads?').first).dy;
      expect(firstLine, lessThan(240));
    });

    testWidgets('the compact composer collapses formatting into one affordance', (tester) async {
      await pumpShell(tester, const Size(390, 844), fixtureSnapshot());

      expect(tester.takeException(), isNull);
      expect(find.byIcon(Icons.text_format_rounded), findsOneWidget);
      // The desktop format buttons are gone at this width, and the composer
      // still shows its target hint.
      expect(find.text('ab'), findsNothing);
      expect(find.byIcon(Icons.palette_outlined), findsNothing);
      expect(find.text('Message #frek-irc'), findsOneWidget);
    });

    testWidgets('a narrow pane hides the topic and the member chip', (tester) async {
      await pumpShell(tester, const Size(820, 700), fixtureSnapshot());

      expect(tester.takeException(), isNull);
      // 820 - rail - column leaves a pane too narrow for a topic line and a
      // member chip; the log keeps the space instead.
      expect(find.textContaining('Frek IRC — a client with an archive'), findsNothing);
    });
  });
}
