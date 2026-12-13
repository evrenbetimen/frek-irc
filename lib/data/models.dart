/// Domain models shared by the archive, the controller and the UI.
library;

import 'package:frek_irc/data/settings.dart';
import 'package:frek_irc/irc/client.dart';
import 'package:frek_irc/irc/events.dart';
import 'package:frek_irc/irc/formatting.dart';
import 'package:frek_irc/irc/sasl.dart';
import 'package:frek_irc/script/msl_gui.dart';
import 'package:frek_irc/script/msl_sockets.dart';

enum MessageKind { message, action, notice, event, server }

/// One line in the archive.
class ChatMessage {
  const ChatMessage({
    this.id,
    required this.networkId,
    required this.target,
    required this.nick,
    required this.text,
    required this.time,
    this.kind = MessageKind.message,
    this.event,
    this.msgId,
    this.replyTo,
    this.account,
    this.isHistory = false,
    this.isSelf = false,
    this.tags = const {},
  });

  final int? id;
  final String networkId;
  final String target;
  final String nick;
  final String text;
  final MessageKind kind;

  /// For [MessageKind.event]: join, part, quit, kick, nick, mode, topic, away.
  final String? event;
  final DateTime time;
  final String? msgId;
  final String? replyTo;
  final String? account;
  final bool isHistory;
  final bool isSelf;
  final Map<String, String?> tags;

  String get plainText => IrcFormatting.strip(text);

  ChatMessage copyWith({int? id, bool? isHistory}) => ChatMessage(
        id: id ?? this.id,
        networkId: networkId,
        target: target,
        nick: nick,
        text: text,
        time: time,
        kind: kind,
        event: event,
        msgId: msgId,
        replyTo: replyTo,
        account: account,
        isHistory: isHistory ?? this.isHistory,
        isSelf: isSelf,
        tags: tags,
      );

  String get targetKey => target.toLowerCase();
}

class NetworkRecord {
  const NetworkRecord({
    required this.id,
    required this.name,
    required this.host,
    this.port = 6697,
    this.tls = true,
    this.allowInvalidCertificate = false,
    required this.nick,
    this.altNick,
    this.username,
    this.realName,
    this.saslAccount,
    this.saslMechanism,
    this.autoConnect = true,
    this.sortOrder = 0,
  });

  final String id;
  final String name;
  final String host;
  final int port;
  final bool tls;
  final bool allowInvalidCertificate;
  final String nick;
  final String? altNick;
  final String? username;
  final String? realName;
  final String? saslAccount;
  final SaslMechanism? saslMechanism;
  final bool autoConnect;
  final int sortOrder;

  String get endpointLabel => '${tls ? 'TLS' : 'plain'} · $host:$port';

  IrcClientConfig toClientConfig({String? password}) => IrcClientConfig(
        host: host,
        port: port,
        useTls: tls,
        allowInvalidCertificate: allowInvalidCertificate,
        nick: nick,
        altNick: altNick,
        username: username,
        realName: realName,
        sasl: saslAccount == null || saslAccount!.isEmpty
            ? null
            : SaslCredentials(
                mechanism: saslMechanism ?? SaslMechanism.plain,
                account: saslAccount!,
                password: password ?? '',
              ),
      );

  NetworkRecord copyWith({
    String? name,
    String? host,
    int? port,
    bool? tls,
    bool? allowInvalidCertificate,
    String? nick,
    String? altNick,
    String? username,
    String? realName,
    String? saslAccount,
    SaslMechanism? saslMechanism,
    bool? autoConnect,
    int? sortOrder,
  }) {
    return NetworkRecord(
      id: id,
      name: name ?? this.name,
      host: host ?? this.host,
      port: port ?? this.port,
      tls: tls ?? this.tls,
      allowInvalidCertificate: allowInvalidCertificate ?? this.allowInvalidCertificate,
      nick: nick ?? this.nick,
      altNick: altNick ?? this.altNick,
      username: username ?? this.username,
      realName: realName ?? this.realName,
      saslAccount: saslAccount ?? this.saslAccount,
      saslMechanism: saslMechanism ?? this.saslMechanism,
      autoConnect: autoConnect ?? this.autoConnect,
      sortOrder: sortOrder ?? this.sortOrder,
    );
  }
}

class ChannelRecord {
  const ChannelRecord({
    required this.id,
    required this.networkId,
    required this.name,
    this.autoJoin = true,
    this.sortOrder = 0,
  });

  final String id;
  final String networkId;
  final String name;
  final bool autoJoin;
  final int sortOrder;

  ChannelRecord copyWith({String? name, bool? autoJoin, int? sortOrder}) => ChannelRecord(
        id: id,
        networkId: networkId,
        name: name ?? this.name,
        autoJoin: autoJoin ?? this.autoJoin,
        sortOrder: sortOrder ?? this.sortOrder,
      );
}

/// A view of one chat surface inside the running app.
class TargetView {
  const TargetView({
    required this.name,
    required this.messages,
    this.members = const [],
    this.topic = '',
    this.topicSetBy,
    this.unread = 0,
    this.mentions = 0,
    this.joined = false,
    this.isChannel = true,
    this.hasMoreHistory = false,
    this.typing = const [],
  });

  final String name;
  final List<ChatMessage> messages;
  final List<IrcMemberSnapshot> members;
  final String topic;
  final String? topicSetBy;
  final int unread;
  final int mentions;
  final bool joined;
  final bool isChannel;
  final bool hasMoreHistory;
  final List<String> typing;

  String get key => name.toLowerCase();

  TargetView copyWith({
    String? name,
    List<ChatMessage>? messages,
    List<IrcMemberSnapshot>? members,
    String? topic,
    String? topicSetBy,
    int? unread,
    int? mentions,
    bool? joined,
    bool? isChannel,
    bool? hasMoreHistory,
    List<String>? typing,
  }) {
    return TargetView(
      name: name ?? this.name,
      messages: messages ?? this.messages,
      members: members ?? this.members,
      topic: topic ?? this.topic,
      topicSetBy: topicSetBy ?? this.topicSetBy,
      unread: unread ?? this.unread,
      mentions: mentions ?? this.mentions,
      joined: joined ?? this.joined,
      isChannel: isChannel ?? this.isChannel,
      hasMoreHistory: hasMoreHistory ?? this.hasMoreHistory,
      typing: typing ?? this.typing,
    );
  }
}

class IrcMemberSnapshot {
  const IrcMemberSnapshot({
    required this.nick,
    this.modes = const {},
    this.away = false,
    this.account,
  });

  final String nick;
  final Set<String> modes;
  final bool away;
  final String? account;

  bool get isOp => modes.contains('o') || modes.contains('a') || modes.contains('q');
  bool get isVoiced => modes.contains('v');
}

class NetworkView {
  const NetworkView({
    required this.record,
    required this.phase,
    this.currentNick = '',
    this.serverName = '',
    this.networkName,
    this.error,
    this.retryIn,
    this.targets = const [],
    this.enabledCaps = const {},
    this.serverMessages = const [],
  });

  final NetworkRecord record;
  final ConnectionPhase phase;
  final String currentNick;
  final String serverName;
  final String? networkName;
  final String? error;
  final Duration? retryIn;
  final List<TargetView> targets;
  final Set<String> enabledCaps;
  final List<ChatMessage> serverMessages;

  bool get isConnected => phase == ConnectionPhase.connected;

  int get unreadTotal => targets.fold(0, (sum, target) => sum + target.unread);
  int get mentionTotal => targets.fold(0, (sum, target) => sum + target.mentions);
}

class Selection {
  const Selection({required this.networkId, required this.target});

  final String networkId;
  final String target;

  String get key => '$networkId/${target.toLowerCase()}';

  @override
  bool operator ==(Object other) =>
      other is Selection && other.networkId == networkId && other.target.toLowerCase() == target.toLowerCase();

  @override
  int get hashCode => Object.hash(networkId, target.toLowerCase());
}

class TransferView {
  const TransferView({
    required this.networkId,
    required this.id,
    required this.direction,
    required this.peer,
    required this.fileName,
    required this.path,
    required this.size,
    required this.transferred,
    required this.state,
    required this.speed,
    required this.label,
    this.error,
  });

  final String networkId;
  final String id;

  /// 'send' or 'receive'.
  final String direction;
  final String peer;
  final String fileName;
  final String path;
  final int size;
  final int transferred;

  /// Offering, connecting, transferring, completed, failed, cancelled.
  final String state;
  final double speed;
  final String label;
  final String? error;

  bool get active => state == 'offering' || state == 'connecting' || state == 'transferring';
  double get progress => size <= 0 ? 0 : (transferred / size).clamp(0.0, 1.0);
}

/// The message the composer is answering.
class ReplyDraft {
  const ReplyDraft({
    required this.networkId,
    required this.target,
    required this.msgId,
    required this.nick,
    required this.text,
  });

  final String networkId;
  final String target;
  final String msgId;
  final String nick;
  final String text;

  String get preview {
    final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return flat.length > 120 ? '${flat.substring(0, 120)}…' : flat;
  }

  /// The reply body for servers without `draft/reply`: a one-line quote so the
  /// conversation still reads as a thread.
  String quote(String body) => '> $nick: $preview\n$body';
}

/// A message and every reply underneath it, for the thread pane.
class ThreadView {
  const ThreadView({
    required this.networkId,
    required this.target,
    required this.root,
    required this.replies,
    this.loading = false,
    this.available = true,
  });

  final String networkId;
  final String target;
  final ChatMessage root;
  final List<ChatMessage> replies;
  final bool loading;

  /// False when the referenced message is not in the archive.
  final bool available;

  int get replyCount => replies.length;
}

class AppSnapshot {
  const AppSnapshot({
    this.networks = const [],
    this.selection,
    this.ready = false,
    this.paletteOpen = false,
    this.secureStorageAvailable = true,
    this.searchResults = const [],
    this.searchQuery = '',
    this.searching = false,
    this.nickListVisible = true,
    this.recentActivity = const [],
    this.transfers = const [],
    this.settings,
    this.replyDraft,
    this.thread,
    this.focusedMessageId,
    this.scriptWindows = const [],
    this.scriptDialogs = const [],
    this.activeScriptWindow,
    this.scriptSockets = const [],
    this.socketPrompt,
    this.notice,
  });

  final List<NetworkView> networks;
  final Selection? selection;
  final bool ready;
  final bool paletteOpen;
  final bool secureStorageAvailable;
  final List<ChatMessage> searchResults;
  final String searchQuery;
  final bool searching;
  final bool nickListVisible;

  /// Last archived chat lines, shown by the palette before a query is typed.
  final List<ChatMessage> recentActivity;

  /// DCC transfers across every network, newest first.
  final List<TransferView> transfers;

  /// Media, DCC and notification preferences.
  final AppSettings? settings;

  /// The message the composer is answering, if any.
  final ReplyDraft? replyDraft;

  /// The thread pane contents, when open.
  final ThreadView? thread;

  /// A msgid the log should scroll to and flash.
  final String? focusedMessageId;

  /// Custom windows a script created with `/window`.
  final List<MslScriptWindow> scriptWindows;

  /// Dialogs currently on screen, in the order they were opened.
  final List<MslDialogInstance> scriptDialogs;

  /// The custom window the person is looking at, if any.
  final String? activeScriptWindow;

  /// Every script socket that is open, for the live list in Preferences.
  final List<MslSocketInfo> scriptSockets;

  /// A script's request to open network connections, awaiting an answer.
  final ScriptSocketPrompt? socketPrompt;

  /// The in-app banner shown when the OS will not deliver a notification.
  final AppNotice? notice;

  NetworkView? get selectedNetwork {
    final current = selection;
    if (current == null) return null;
    for (final network in networks) {
      if (network.record.id == current.networkId) return network;
    }
    return null;
  }

  TargetView? get selectedTarget {
    final current = selection;
    final network = selectedNetwork;
    if (current == null || network == null) return null;
    for (final target in network.targets) {
      if (target.key == current.target.toLowerCase()) return target;
    }
    return null;
  }

  AppSnapshot copyWith({
    List<NetworkView>? networks,
    Selection? selection,
    bool clearSelection = false,
    bool? ready,
    bool? paletteOpen,
    bool? secureStorageAvailable,
    List<ChatMessage>? searchResults,
    String? searchQuery,
    bool? searching,
    bool? nickListVisible,
    List<ChatMessage>? recentActivity,
    AppNotice? notice,
  }) {
    return AppSnapshot(
      networks: networks ?? this.networks,
      selection: clearSelection ? null : (selection ?? this.selection),
      ready: ready ?? this.ready,
      paletteOpen: paletteOpen ?? this.paletteOpen,
      secureStorageAvailable: secureStorageAvailable ?? this.secureStorageAvailable,
      searchResults: searchResults ?? this.searchResults,
      searchQuery: searchQuery ?? this.searchQuery,
      searching: searching ?? this.searching,
      nickListVisible: nickListVisible ?? this.nickListVisible,
      recentActivity: recentActivity ?? this.recentActivity,
      notice: notice ?? this.notice,
    );
  }
}

/// A script asking, once, whether it may open network connections.
class ScriptSocketPrompt {
  const ScriptSocketPrompt({
    required this.scriptName,
    required this.networkId,
    required this.purpose,
  });

  final String scriptName;
  final String networkId;

  /// The socket name or host the script tried to reach, shown in the prompt.
  final String purpose;
}

/// A notification the platform could not deliver, shown inside the window
/// instead so a mention is never silently lost.
class AppNotice {
  const AppNotice({
    required this.id,
    required this.title,
    required this.body,
    this.payload = '',
  });

  final int id;
  final String title;
  final String body;

  /// `networkId|target`, the same payload a native banner carries.
  final String payload;
}
