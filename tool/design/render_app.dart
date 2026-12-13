import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frek_irc/data/models.dart';
import 'package:frek_irc/state/app_controller.dart';
import 'package:frek_irc/ui/design/tokens.dart';
import 'package:frek_irc/ui/shell.dart';

import '../../test/support/stub_controller.dart';

/// Renders the real Shell — the actual widgets, not the design mocks — so the
/// approved design can be compared against what ships.
///
///     flutter test tool/design/render_app.dart --update-goldens
///
/// Images land in `tool/design/app-goldens/`.
void main() {
  setUpAll(_loadFonts);

  // A channel with enough history that the log reads the way the design does:
  // grouping, a reply, a day divider, an event line and a run of chatter.
  AppSnapshot busyChannel() {
    final base = fixtureSnapshot();
    final network = base.networks.first;
    final target = network.targets.first;
    final start = DateTime.now().subtract(const Duration(hours: 3));
    ChatMessage line(String nick, String text, int minute,
            {bool self = false, String? replyTo, String? msgId, MessageKind kind = MessageKind.message}) =>
        ChatMessage(
          networkId: network.record.id,
          target: target.name,
          nick: nick,
          text: text,
          time: start.add(Duration(minutes: minute)),
          isSelf: self,
          replyTo: replyTo,
          msgId: msgId,
          kind: kind,
        );
    final messages = <ChatMessage>[
      line('grain', 'grain joined #frek-irc', 0, kind: MessageKind.event),
      line('ada', 'morning. the phase 6 PR is green on all three runners', 2, msgId: 'm1'),
      line('ada', 'windows found two real bugs, which is the whole reason we added it', 2),
      line('koray', 'the DCC file lock? that one would have bitten us on a real machine', 4),
      line('mira', 'did the linux job need anything beyond gtk and libsecret?', 9,
          replyTo: 'm1'),
      line('ada', 'just libjsoncpp and liblzma on top of the standard desktop toolchain', 10),
      line('evren', 'and the release now ships a .deb, a tarball and a zip', 12, self: true),
      line('jules', 'one thing before the redesign: keep the log dense.', 14),
      line('jules', 'the 13.5/1.5 body reads well at a thousand lines, anything airier loses the thread', 14),
      line('grain', 'agreed — and tabular timestamps, otherwise the gutter shimmers', 15),
      line('mira', 'the member list should stay out of the way below ~780px', 18),
      line('evren', 'it does now — the header keeps a member chip instead', 19, self: true),
      line('koray', 'nice. and Esc still closes the thread before the palette?', 21),
      line('ada', 'draft, then thread, then palette. the last thing you opened closes first', 22),
      line('jules', 'that ordering is the whole interaction model in one sentence', 24),
    ];
    return AppSnapshot(
      networks: [
        NetworkView(
          record: network.record,
          phase: network.phase,
          currentNick: network.currentNick,
          serverName: network.serverName,
          networkName: network.networkName,
          targets: [
            TargetView(
              name: target.name,
              messages: messages,
              members: [
                const IrcMemberSnapshot(nick: 'ada', modes: {'o'}, account: 'ada'),
                const IrcMemberSnapshot(nick: 'grain', modes: {'o'}),
                const IrcMemberSnapshot(nick: 'evren', modes: {'o'}, account: 'evren'),
                const IrcMemberSnapshot(nick: 'mira', modes: {'v'}, account: 'mira'),
                const IrcMemberSnapshot(nick: 'koray', modes: {'v'}),
                const IrcMemberSnapshot(nick: 'jules', away: true),
                const IrcMemberSnapshot(nick: 'nadia', account: 'nadia'),
                const IrcMemberSnapshot(nick: 'peter'),
                const IrcMemberSnapshot(nick: 'rin', away: true),
                const IrcMemberSnapshot(nick: 'sam'),
                const IrcMemberSnapshot(nick: 'tavi', away: true),
                const IrcMemberSnapshot(nick: 'zed'),
              ],
              topic: 'Frek IRC — a client with an archive, not a shopping list',
              joined: true,
            ),
          ],
          enabledCaps: network.enabledCaps,
        ),
      ],
      selection: base.selection,
      ready: base.ready,
      settings: base.settings,
      nickListVisible: true,
    );
  }

  Future<void> capture(WidgetTester tester, String name, Size size, AppSnapshot snapshot) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = size * 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appControllerProvider.overrideWith(() => StubController(snapshot))],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildFrekDesignTheme(),
          home: RepaintBoundary(
            key: const ValueKey('shot'),
            child: const Shell(),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    await expectLater(
      find.byKey(const ValueKey('shot')),
      matchesGoldenFile('app-goldens/$name.png'),
    );
  }

  AppSnapshot busySnapshotWithThread(ThreadView thread) {
    final base = busyChannel();
    return AppSnapshot(
      networks: base.networks,
      selection: base.selection,
      ready: base.ready,
      settings: base.settings,
      nickListVisible: true,
      thread: thread,
    );
  }

  testWidgets('desktop workspace', (tester) async {
    await capture(tester, '07-app-desktop', const Size(1180, 760), busyChannel());
  });

  testWidgets('desktop with a thread open', (tester) async {
    await capture(
      tester,
      '08-app-thread',
      const Size(1320, 820),
      busySnapshotWithThread(
        ThreadView(
          networkId: kFixtureNetworkId,
          target: '#frek-irc',
          root: fixtureMessage(nick: 'ada', text: 'anyone using threads?', msgId: 'root-1'),
          replies: [
            fixtureMessage(
              nick: 'bob',
              text: 'yes, over draft/reply',
              minute: 1,
              msgId: 'reply-1',
              replyTo: 'root-1',
            ),
          ],
        ),
      ),
    );
  });

  testWidgets('compact workspace', (tester) async {
    await capture(tester, '09-app-compact', const Size(390, 844), fixtureSnapshot());
  });
}

Future<void> _loadFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'] ??
      Platform.resolvedExecutable.split('/bin/cache/').first;
  final faces = <String, String>{
    '/System/Library/Fonts/SFNS.ttf': '.AppleSystemUIFont',
    '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf': 'MaterialIcons',
  };
  for (final face in faces.entries) {
    final file = File(face.key);
    if (!file.existsSync()) continue;
    final loader = FontLoader(face.value)
      ..addFont(Future<ByteData>.value(ByteData.sublistView(file.readAsBytesSync())));
    await loader.load();
  }
}
