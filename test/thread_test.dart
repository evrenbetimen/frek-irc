import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:frek_irc/data/database.dart';
import 'package:frek_irc/data/models.dart';

/// Threads are derived from `reply_to` alone: no extra table, and the pane
/// below is fed by the same archive that the search index sees.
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
    required String text,
    String target = '#frek-irc',
    String nick = 'ada',
    String? msgId,
    String replyTo = '',
    DateTime? time,
    bool isSelf = false,
    MessageKind kind = MessageKind.message,
  }) {
    return ChatMessage(
      networkId: 'net1',
      target: target,
      nick: nick,
      text: text,
      time: time ?? DateTime.utc(2026, 12, 13, 10),
      msgId: msgId,
      replyTo: replyTo,
      isSelf: isSelf,
      kind: kind,
    );
  }

  Future<void> seedConversation() async {
    await db.insertMessage(message(msgId: 'root-1', text: 'anyone using threads?'));
    await db.insertMessage(message(
      msgId: 'reply-1',
      replyTo: 'root-1',
      nick: 'bob',
      text: 'yes, over draft/reply',
      time: DateTime.utc(2026, 12, 13, 10, 1),
    ));
    await db.insertMessage(message(
      msgId: 'reply-2',
      replyTo: 'reply-1',
      nick: 'cleo',
      text: 'nested reply',
      time: DateTime.utc(2026, 12, 13, 10, 2),
    ));
    await db.insertMessage(message(
      msgId: 'reply-3',
      replyTo: 'root-1',
      nick: 'dana',
      text: 'me too',
      time: DateTime.utc(2026, 12, 13, 10, 3),
    ));
    await db.insertMessage(message(
      msgId: 'unrelated',
      text: 'off-topic aside',
      time: DateTime.utc(2026, 12, 13, 10, 4),
    ));
  }

  test('messageByMsgId finds the message a reply points at', () async {
    await seedConversation();
    final root = await db.messageByMsgId(networkId: 'net1', msgId: 'root-1');
    expect(root, isNotNull);
    expect(root!.text, 'anyone using threads?');
    expect(root.nick, 'ada');
    expect(await db.messageByMsgId(networkId: 'net1', msgId: 'nope'), isNull);
    expect(await db.messageByMsgId(networkId: 'net1', msgId: ''), isNull);
  });

  test('threadReplies collects direct replies and their descendants in time order', () async {
    await seedConversation();
    final replies = await db.threadReplies(networkId: 'net1', msgId: 'root-1');
    expect(replies.map((row) => row.msgId), ['reply-1', 'reply-2', 'reply-3']);
    expect(replies.every((row) => (row.replyTo ?? '').isNotEmpty), isTrue);
  });

  test('threadReplies never includes the root or unrelated traffic', () async {
    await seedConversation();
    final replies = await db.threadReplies(networkId: 'net1', msgId: 'root-1');
    expect(replies.any((row) => row.msgId == 'root-1'), isFalse);
    expect(replies.any((row) => row.msgId == 'unrelated'), isFalse);
  });

  test('a message with no replies returns an empty thread', () async {
    await seedConversation();
    expect(await db.threadReplies(networkId: 'net1', msgId: 'unrelated'), isEmpty);
    expect(await db.threadReplies(networkId: 'net1', msgId: ''), isEmpty);
  });

  test('the reply index survives a reopened archive and threads stay queryable', () async {
    final file = File('${Directory.systemTemp.path}/frek-thread-test.sqlite');
    if (file.existsSync()) file.deleteSync();
    await db.close();
    db = openArchiveDatabase(file: file);
    await seedConversation();
    await db.close();

    db = openArchiveDatabase(file: file);
    final replies = await db.threadReplies(networkId: 'net1', msgId: 'root-1');
    expect(replies, hasLength(3));
  });

  test('archived replies are visible to full-text search', () async {
    await seedConversation();
    final hits = await db.search('nested reply', limit: 20);
    expect(hits.map((hit) => hit.message.text), contains('nested reply'));
  });

  test('the reply index exists after the schema migration', () async {
    final indexes = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'index'")
        .get();
    expect(
      indexes.map((row) => row.read<String>('name')),
      contains('messages_reply'),
    );
  });
}
