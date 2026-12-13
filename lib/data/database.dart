/// Local archive: drift + SQLite with an FTS5 index over every message.
///
/// The schema is hand written (no build_runner step) but runs through drift's
/// [GeneratedDatabase], so statements are prepared, typed rows are mapped and
/// transactions are real.
library;

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

import 'package:frek_irc/irc/sasl.dart';

import 'models.dart';

class SearchHit {
  const SearchHit({required this.message, required this.excerpt});

  final ChatMessage message;
  final String excerpt;
}

class UnreadLine {
  const UnreadLine({required this.targetKey, required this.nick, required this.text});

  final String targetKey;
  final String nick;
  final String text;
}

class ArchiveDatabase extends GeneratedDatabase {
  ArchiveDatabase(super.executor);

  static const int _schema = 2;

  @override
  int get schemaVersion => _schema;

  @override
  Iterable<TableInfo> get allTables => const <TableInfo>[];

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          for (final statement in _ddl) {
            await customStatement(statement);
          }
        },
      );

  static const List<String> _ddl = <String>[
    '''
    CREATE TABLE networks (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      host TEXT NOT NULL,
      port INTEGER NOT NULL,
      tls INTEGER NOT NULL DEFAULT 1,
      allow_invalid_cert INTEGER NOT NULL DEFAULT 0,
      nick TEXT NOT NULL,
      alt_nick TEXT,
      username TEXT,
      real_name TEXT,
      sasl_account TEXT,
      sasl_mechanism TEXT,
      auto_connect INTEGER NOT NULL DEFAULT 1,
      sort_order INTEGER NOT NULL DEFAULT 0
    )
    ''',
    '''
    CREATE TABLE channels (
      id TEXT PRIMARY KEY,
      network_id TEXT NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
      name TEXT NOT NULL,
      auto_join INTEGER NOT NULL DEFAULT 1,
      sort_order INTEGER NOT NULL DEFAULT 0,
      UNIQUE(network_id, name)
    )
    ''',
    '''
    CREATE TABLE messages (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      network_id TEXT NOT NULL,
      target TEXT NOT NULL,
      target_key TEXT NOT NULL,
      nick TEXT NOT NULL,
      text TEXT NOT NULL,
      kind TEXT NOT NULL,
      event TEXT,
      time INTEGER NOT NULL,
      msg_id TEXT,
      reply_to TEXT,
      account TEXT,
      is_history INTEGER NOT NULL DEFAULT 0,
      is_self INTEGER NOT NULL DEFAULT 0,
      tags TEXT
    )
    ''',
    'CREATE INDEX messages_target_time ON messages(network_id, target_key, time)',
    'CREATE INDEX messages_time ON messages(time)',
    'CREATE INDEX messages_reply ON messages(network_id, reply_to)',
    '''
    CREATE VIRTUAL TABLE messages_fts USING fts5(
      text,
      nick,
      target,
      content='messages',
      content_rowid='id',
      tokenize='unicode61 remove_diacritics 2'
    )
    ''',
    '''
    CREATE TRIGGER messages_ai AFTER INSERT ON messages BEGIN
      INSERT INTO messages_fts(rowid, text, nick, target)
      VALUES (new.id, new.text, new.nick, new.target);
    END
    ''',
    '''
    CREATE TRIGGER messages_ad AFTER DELETE ON messages BEGIN
      INSERT INTO messages_fts(messages_fts, rowid, text, nick, target)
      VALUES ('delete', old.id, old.text, old.nick, old.target);
    END
    ''',
    '''
    CREATE TRIGGER messages_au AFTER UPDATE ON messages BEGIN
      INSERT INTO messages_fts(messages_fts, rowid, text, nick, target)
      VALUES ('delete', old.id, old.text, old.nick, old.target);
      INSERT INTO messages_fts(rowid, text, nick, target)
      VALUES (new.id, new.text, new.nick, new.target);
    END
    ''',
    '''
    CREATE TABLE read_state (
      network_id TEXT NOT NULL,
      target_key TEXT NOT NULL,
      last_read_time INTEGER NOT NULL DEFAULT 0,
      PRIMARY KEY (network_id, target_key)
    )
    ''',
    '''
    CREATE TABLE settings (
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL
    )
    ''',
  ];

  // ---------------------------------------------------------------------------
  // Networks and channels
  // ---------------------------------------------------------------------------

  Future<List<NetworkRecord>> loadNetworks() async {
    final rows = await customSelect(
      'SELECT * FROM networks ORDER BY sort_order, name',
    ).get();
    return rows.map(_networkFromRow).toList();
  }

  Future<void> saveNetwork(NetworkRecord network) async {
    await customStatement(
      '''
      INSERT INTO networks (id, name, host, port, tls, allow_invalid_cert, nick, alt_nick,
        username, real_name, sasl_account, sasl_mechanism, auto_connect, sort_order)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        name = excluded.name, host = excluded.host, port = excluded.port, tls = excluded.tls,
        allow_invalid_cert = excluded.allow_invalid_cert, nick = excluded.nick,
        alt_nick = excluded.alt_nick, username = excluded.username, real_name = excluded.real_name,
        sasl_account = excluded.sasl_account, sasl_mechanism = excluded.sasl_mechanism,
        auto_connect = excluded.auto_connect, sort_order = excluded.sort_order
      ''',
      [
        network.id,
        network.name,
        network.host,
        network.port,
        network.tls ? 1 : 0,
        network.allowInvalidCertificate ? 1 : 0,
        network.nick,
        network.altNick,
        network.username,
        network.realName,
        network.saslAccount,
        network.saslMechanism?.name,
        network.autoConnect ? 1 : 0,
        network.sortOrder,
      ],
    );
  }

  Future<void> deleteNetwork(String id) async {
    await transaction(() async {
      await customStatement('DELETE FROM messages WHERE network_id = ?', [id]);
      await customStatement('DELETE FROM read_state WHERE network_id = ?', [id]);
      await customStatement('DELETE FROM channels WHERE network_id = ?', [id]);
      await customStatement('DELETE FROM networks WHERE id = ?', [id]);
    });
  }

  Future<List<ChannelRecord>> loadChannels() async {
    final rows = await customSelect(
      'SELECT * FROM channels ORDER BY sort_order, name',
    ).get();
    return rows.map(_channelFromRow).toList();
  }

  Future<void> saveChannel(ChannelRecord channel) async {
    await customStatement(
      '''
      INSERT INTO channels (id, network_id, name, auto_join, sort_order)
      VALUES (?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        name = excluded.name, auto_join = excluded.auto_join, sort_order = excluded.sort_order
      ''',
      [channel.id, channel.networkId, channel.name, channel.autoJoin ? 1 : 0, channel.sortOrder],
    );
  }

  Future<void> deleteChannel(String id) async {
    await customStatement('DELETE FROM channels WHERE id = ?', [id]);
  }

  // ---------------------------------------------------------------------------
  // Messages
  // ---------------------------------------------------------------------------

  static const String _messageColumns =
      'id, network_id, target, nick, text, kind, event, time, msg_id, reply_to, '
      'account, is_history, is_self, tags';

  Future<int> insertMessage(ChatMessage message) {
    return customInsert(
      '''
      INSERT INTO messages (network_id, target, target_key, nick, text, kind, event, time,
        msg_id, reply_to, account, is_history, is_self, tags)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''',
      variables: [
        Variable.withString(message.networkId),
        Variable.withString(message.target),
        Variable.withString(message.targetKey),
        Variable.withString(message.nick),
        Variable.withString(message.text),
        Variable.withString(message.kind.name),
        message.event == null ? const Variable(null) : Variable.withString(message.event!),
        Variable.withInt(message.time.millisecondsSinceEpoch),
        message.msgId == null ? const Variable(null) : Variable.withString(message.msgId!),
        message.replyTo == null ? const Variable(null) : Variable.withString(message.replyTo!),
        message.account == null ? const Variable(null) : Variable.withString(message.account!),
        Variable.withInt(message.isHistory ? 1 : 0),
        Variable.withInt(message.isSelf ? 1 : 0),
        Variable.withString(jsonEncode(message.tags)),
      ],
    );
  }

  Future<List<ChatMessage>> recentMessages({
    required String networkId,
    required String targetKey,
    int limit = 300,
    int? beforeTime,
  }) async {
    final rows = await customSelect(
      'SELECT $_messageColumns FROM messages '
      'WHERE network_id = ? AND target_key = ? ${beforeTime == null ? '' : 'AND time < ?'} '
      'ORDER BY time DESC, id DESC LIMIT ?',
      variables: [
        Variable.withString(networkId),
        Variable.withString(targetKey.toLowerCase()),
        if (beforeTime != null) Variable.withInt(beforeTime),
        Variable.withInt(limit),
      ],
    ).get();
    return rows.reversed.map(_messageFromRow).toList();
  }

  Future<List<ChatMessage>> recentActivity({int limit = 8}) async {
    final rows = await customSelect(
      'SELECT $_messageColumns FROM messages '
      "WHERE kind IN ('message', 'action') "
      'ORDER BY time DESC, id DESC LIMIT ?',
      variables: [Variable.withInt(limit)],
    ).get();
    return rows.map(_messageFromRow).toList();
  }

  /// One message by its IRCv3 msgid, if the archive has it.
  Future<ChatMessage?> messageByMsgId({
    required String networkId,
    required String msgId,
  }) async {
    if (msgId.isEmpty) return null;
    final rows = await customSelect(
      '''
      SELECT id, network_id, target, nick, text, kind, event, time, msg_id, reply_to,
             account, is_history, is_self, tags
      FROM messages WHERE network_id = ? AND msg_id = ? ORDER BY time LIMIT 1
      ''',
      variables: [Variable.withString(networkId), Variable.withString(msgId)],
    ).get();
    return rows.isEmpty ? null : _messageFromRow(rows.first);
  }

  /// Everything that replies to [msgId], including replies to those replies.
  Future<List<ChatMessage>> threadReplies({
    required String networkId,
    required String msgId,
    int limit = 400,
  }) async {
    if (msgId.isEmpty) return const <ChatMessage>[];
    final collected = <ChatMessage>[];
    final seen = <String>{msgId};
    var frontier = <String>[msgId];
    while (frontier.isNotEmpty && collected.length < limit) {
      final rows = await customSelect(
        '''
        SELECT id, network_id, target, nick, text, kind, event, time, msg_id, reply_to,
               account, is_history, is_self, tags
        FROM messages
        WHERE network_id = ? AND reply_to IN (${List<String>.filled(frontier.length, '?').join(', ')})
        ORDER BY time
        LIMIT ?
        ''',
        variables: [
          Variable.withString(networkId),
          ...frontier.map(Variable.withString),
          Variable.withInt(limit - collected.length),
        ],
      ).get();
      frontier = <String>[];
      for (final row in rows) {
        final message = _messageFromRow(row);
        final id = message.msgId;
        if (id == null || seen.add(id)) {
          collected.add(message);
          if (id != null) frontier.add(id);
        }
      }
    }
    collected.sort((a, b) => a.time.compareTo(b.time));
    return collected;
  }

  Future<int> messageCount({required String networkId, required String targetKey}) async {
    final row = await customSelect(
      'SELECT COUNT(*) AS c FROM messages WHERE network_id = ? AND target_key = ?',
      variables: [Variable.withString(networkId), Variable.withString(targetKey.toLowerCase())],
    ).getSingle();
    return row.read<int>('c');
  }

  Future<List<SearchHit>> search(String query, {String? networkId, int limit = 60}) async {
    final match = FtsQuery.build(query);
    if (match.isEmpty) return const [];
    final rows = await customSelect(
      '''
      SELECT m.id, m.network_id, m.target, m.nick, m.text, m.kind, m.event, m.time,
             m.msg_id, m.reply_to, m.account, m.is_history, m.is_self, m.tags,
             snippet(messages_fts, 0, '\u0002', '\u0002', '…', 12) AS excerpt
      FROM messages_fts
      JOIN messages m ON m.id = messages_fts.rowid
      WHERE messages_fts MATCH ? ${networkId == null ? '' : 'AND m.network_id = ?'}
      ORDER BY m.time DESC
      LIMIT ?
      ''',
      variables: [
        Variable.withString(match),
        if (networkId != null) Variable.withString(networkId),
        Variable.withInt(limit),
      ],
    ).get();
    return rows
        .map((row) => SearchHit(
              message: _messageFromRow(row),
              excerpt: row.read<String>('excerpt'),
            ))
        .toList();
  }

  // ---------------------------------------------------------------------------
  // Read state
  // ---------------------------------------------------------------------------

  Future<void> markRead({
    required String networkId,
    required String targetKey,
    required DateTime at,
  }) async {
    await customStatement(
      '''
      INSERT INTO read_state (network_id, target_key, last_read_time)
      VALUES (?, ?, ?)
      ON CONFLICT(network_id, target_key) DO UPDATE SET last_read_time = excluded.last_read_time
      ''',
      [networkId, targetKey.toLowerCase(), at.millisecondsSinceEpoch],
    );
  }

  Future<Map<String, int>> unreadCounts(String networkId) async {
    final rows = await customSelect(
      '''
      SELECT m.target_key AS target_key, COUNT(*) AS c
      FROM messages m
      WHERE m.network_id = ?
        AND m.kind IN ('message', 'action', 'notice')
        AND m.is_self = 0
        AND m.time > COALESCE((
          SELECT r.last_read_time FROM read_state r
          WHERE r.network_id = m.network_id AND r.target_key = m.target_key
        ), 0)
      GROUP BY m.target_key
      ''',
      variables: [Variable.withString(networkId)],
    ).get();
    return {
      for (final row in rows) row.read<String>('target_key'): row.read<int>('c'),
    };
  }

  Future<List<UnreadLine>> unreadLines(String networkId) async {
    final rows = await customSelect(
      '''
      SELECT m.target_key AS target_key, m.nick AS nick, m.text AS text
      FROM messages m
      WHERE m.network_id = ?
        AND m.kind IN ('message', 'action', 'notice')
        AND m.is_self = 0
        AND m.time > COALESCE((
          SELECT r.last_read_time FROM read_state r
          WHERE r.network_id = m.network_id AND r.target_key = m.target_key
        ), 0)
      ''',
      variables: [Variable.withString(networkId)],
    ).get();
    return rows
        .map((row) => UnreadLine(
              targetKey: row.read<String>('target_key'),
              nick: row.read<String>('nick'),
              text: row.read<String>('text'),
            ))
        .toList();
  }

  // ---------------------------------------------------------------------------
  // Settings
  // ---------------------------------------------------------------------------

  Future<String?> getSetting(String key) async {
    final rows = await customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: [Variable.withString(key)],
    ).get();
    return rows.isEmpty ? null : rows.single.read<String>('value');
  }

  Future<void> setSetting(String key, String value) async {
    await customStatement(
      'INSERT INTO settings (key, value) VALUES (?, ?) '
      'ON CONFLICT(key) DO UPDATE SET value = excluded.value',
      [key, value],
    );
  }

  // ---------------------------------------------------------------------------
  // Row mapping
  // ---------------------------------------------------------------------------

  NetworkRecord _networkFromRow(QueryRow row) {
    final mechanism = row.readNullable<String>('sasl_mechanism');
    return NetworkRecord(
      id: row.read<String>('id'),
      name: row.read<String>('name'),
      host: row.read<String>('host'),
      port: row.read<int>('port'),
      tls: row.read<int>('tls') == 1,
      allowInvalidCertificate: row.read<int>('allow_invalid_cert') == 1,
      nick: row.read<String>('nick'),
      altNick: row.readNullable<String>('alt_nick'),
      username: row.readNullable<String>('username'),
      realName: row.readNullable<String>('real_name'),
      saslAccount: row.readNullable<String>('sasl_account'),
      saslMechanism: mechanism == null
          ? null
          : SaslMechanism.values.firstWhere(
              (value) => value.name == mechanism,
              orElse: () => SaslMechanism.plain,
            ),
      autoConnect: row.read<int>('auto_connect') == 1,
      sortOrder: row.read<int>('sort_order'),
    );
  }

  ChannelRecord _channelFromRow(QueryRow row) => ChannelRecord(
        id: row.read<String>('id'),
        networkId: row.read<String>('network_id'),
        name: row.read<String>('name'),
        autoJoin: row.read<int>('auto_join') == 1,
        sortOrder: row.read<int>('sort_order'),
      );

  ChatMessage _messageFromRow(QueryRow row) {
    final tags = row.readNullable<String>('tags');
    return ChatMessage(
      id: row.read<int>('id'),
      networkId: row.read<String>('network_id'),
      target: row.read<String>('target'),
      nick: row.read<String>('nick'),
      text: row.read<String>('text'),
      kind: MessageKind.values.firstWhere(
        (value) => value.name == row.read<String>('kind'),
        orElse: () => MessageKind.message,
      ),
      event: row.readNullable<String>('event'),
      time: DateTime.fromMillisecondsSinceEpoch(row.read<int>('time'), isUtc: true),
      msgId: row.readNullable<String>('msg_id'),
      replyTo: row.readNullable<String>('reply_to'),
      account: row.readNullable<String>('account'),
      isHistory: row.read<int>('is_history') == 1,
      isSelf: row.read<int>('is_self') == 1,
      tags: tags == null
          ? const {}
          : Map<String, String?>.from(jsonDecode(tags) as Map<String, dynamic>),
    );
  }
}

/// Turns user input into a safe FTS5 prefix query.
class FtsQuery {
  const FtsQuery._();

  static String build(String input) {
    final tokens = input
        .replaceAll(RegExp(r'''["*^:()\-]'''), ' ')
        .split(RegExp(r'\s+'))
        .where((token) => token.isNotEmpty)
        .take(8)
        .map((token) => '"${token.replaceAll('"', '""')}"*');
    return tokens.join(' ');
  }
}

/// Opens the archive on disk, or in memory for tests.
ArchiveDatabase openArchiveDatabase({File? file}) {
  if (file == null) {
    return ArchiveDatabase(NativeDatabase.memory());
  }
  return ArchiveDatabase(NativeDatabase(file));
}
