import 'package:flutter_test/flutter_test.dart';
import 'package:frek_irc/data/database.dart';
import 'package:frek_irc/data/models.dart';

void main() {
  late ArchiveDatabase db;

  setUp(() async {
    db = openArchiveDatabase();
    await db.saveNetwork(const NetworkRecord(
      id: 'net1',
      name: 'Libera',
      host: 'irc.libera.chat',
      nick: 'frek',
    ));
  });

  tearDown(() async {
    await db.close();
  });

  ChatMessage message({
    required String target,
    required String nick,
    required String text,
    DateTime? time,
    MessageKind kind = MessageKind.message,
    bool isSelf = false,
  }) {
    return ChatMessage(
      networkId: 'net1',
      target: target,
      nick: nick,
      text: text,
      time: time ?? DateTime.utc(2026, 12, 13, 10),
      kind: kind,
      isSelf: isSelf,
    );
  }

  test('stores and replays messages in order', () async {
    await db.insertMessage(message(
      target: '#frek-irc',
      nick: 'bob',
      text: 'first',
      time: DateTime.utc(2026, 12, 13, 10),
    ));
    await db.insertMessage(message(
      target: '#frek-irc',
      nick: 'alice',
      text: 'second',
      time: DateTime.utc(2026, 12, 13, 10, 1),
    ));

    final rows = await db.recentMessages(networkId: 'net1', targetKey: '#frek-irc');
    expect(rows.map((row) => row.text), ['first', 'second']);
    expect(rows.first.kind, MessageKind.message);
    expect(await db.messageCount(networkId: 'net1', targetKey: '#frek-irc'), 2);
  });

  test('pages backwards through unlimited scrollback', () async {
    for (var i = 0; i < 50; i++) {
      await db.insertMessage(message(
        target: '#frek-irc',
        nick: 'bob',
        text: 'line $i',
        time: DateTime.utc(2026, 12, 13, 10).add(Duration(minutes: i)),
      ));
    }
    final firstPage = await db.recentMessages(networkId: 'net1', targetKey: '#frek-irc', limit: 20);
    expect(firstPage, hasLength(20));
    expect(firstPage.last.text, 'line 49');
    final secondPage = await db.recentMessages(
      networkId: 'net1',
      targetKey: '#frek-irc',
      limit: 20,
      beforeTime: firstPage.first.time.millisecondsSinceEpoch,
    );
    expect(secondPage, hasLength(20));
    expect(secondPage.last.text, 'line 29');
  });

  test('full-text search finds prefix matches across the archive', () async {
    await db.insertMessage(message(target: '#frek-irc', nick: 'bob', text: 'the flutter release is out'));
    await db.insertMessage(message(target: '#flutter', nick: 'carol', text: 'flutter desktop is great'));
    await db.insertMessage(message(target: '#frek-irc', nick: 'dave', text: 'unrelated words'));

    final hits = await db.search('flut');
    expect(hits, hasLength(2));
    expect(hits.first.excerpt, contains('flutter'));

    final scoped = await db.search('flutter', networkId: 'net1');
    expect(scoped, hasLength(2));

    final empty = await db.search('   ');
    expect(empty, isEmpty);
  });

  test('search treats FTS operators as literal text', () async {
    await db.insertMessage(message(target: '#frek-irc', nick: 'bob', text: 'C++ and AND/OR notes'));
    final hits = await db.search('AND/OR');
    expect(hits, hasLength(1));
    expect(await db.search('"unterminated'), isEmpty);
  });

  test('tracks unread counts and read markers', () async {
    final start = DateTime.utc(2026, 12, 13, 9);
    await db.insertMessage(message(target: '#frek-irc', nick: 'bob', text: 'old', time: start));
    await db.markRead(networkId: 'net1', targetKey: '#frek-irc', at: start);

    await db.insertMessage(message(
      target: '#frek-irc',
      nick: 'bob',
      text: 'newer',
      time: start.add(const Duration(minutes: 1)),
    ));
    await db.insertMessage(message(
      target: '#frek-irc',
      nick: 'frek',
      text: 'self',
      time: start.add(const Duration(minutes: 2)),
      isSelf: true,
    ));
    await db.insertMessage(message(
      target: '#flutter',
      nick: 'carol',
      text: 'hello',
      time: start.add(const Duration(minutes: 2)),
    ));

    final counts = await db.unreadCounts('net1');
    expect(counts['#frek-irc'], 1);
    expect(counts['#flutter'], 1);

    final lines = await db.unreadLines('net1');
    expect(lines, hasLength(2));

    await db.markRead(
      networkId: 'net1',
      targetKey: '#frek-irc',
      at: start.add(const Duration(minutes: 5)),
    );
    expect((await db.unreadCounts('net1'))['#frek-irc'], isNull);
  });

  test('round-trips networks and channels, cascading deletes', () async {
    await db.saveChannel(const ChannelRecord(
      id: 'c1',
      networkId: 'net1',
      name: '#frek-irc',
    ));
    final networks = await db.loadNetworks();
    expect(networks.single.name, 'Libera');
    expect(networks.single.port, 6697);
    expect(networks.single.tls, isTrue);

    final channels = await db.loadChannels();
    expect(channels.single.name, '#frek-irc');
    expect(channels.single.autoJoin, isTrue);

    await db.insertMessage(message(target: '#frek-irc', nick: 'bob', text: 'gone soon'));
    await db.deleteNetwork('net1');
    expect(await db.loadNetworks(), isEmpty);
    expect(await db.loadChannels(), isEmpty);
    expect(await db.messageCount(networkId: 'net1', targetKey: '#frek-irc'), 0);
  });

  test('settings are durable key values', () async {
    expect(await db.getSetting('seeded'), isNull);
    await db.setSetting('seeded', '1');
    expect(await db.getSetting('seeded'), '1');
    await db.setSetting('seeded', '2');
    expect(await db.getSetting('seeded'), '2');
  });
}
