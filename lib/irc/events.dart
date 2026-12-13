/// Typed event stream produced by [IrcClient].
///
/// The engine never touches widgets: everything the UI needs arrives here.
library;

/// Lifecycle of one connection attempt.
enum ConnectionPhase {
  idle,
  connecting,
  registering,
  authenticating,
  connected,
  reconnecting,
  disconnected,
  failed,
}

/// Kind of chat line persisted in the archive.
enum ChatKind {
  message,
  action,
  notice,
  server,
}

/// A channel member as known to the engine.
class IrcMember {
  const IrcMember({
    required this.nick,
    this.modes = const {},
    this.away = false,
    this.account,
    this.realName,
  });

  final String nick;
  final Set<String> modes;
  final bool away;
  final String? account;
  final String? realName;

  bool get isOperator => modes.contains('o') || modes.contains('a') || modes.contains('q');

  IrcMember copyWith({
    String? nick,
    Set<String>? modes,
    bool? away,
    String? account,
    String? realName,
  }) {
    return IrcMember(
      nick: nick ?? this.nick,
      modes: modes ?? this.modes,
      away: away ?? this.away,
      account: account ?? this.account,
      realName: realName ?? this.realName,
    );
  }
}

sealed class IrcEvent {
  const IrcEvent();
}

/// Every line the client writes or reads, for the protocol log.
class RawEvent extends IrcEvent {
  const RawEvent(this.line, {required this.outgoing});

  final String line;
  final bool outgoing;
}

class PhaseEvent extends IrcEvent {
  const PhaseEvent(this.phase, {this.detail, this.retryIn});

  final ConnectionPhase phase;
  final String? detail;
  final Duration? retryIn;
}

/// 001 succeeded: we are registered on the network.
class LoggedInEvent extends IrcEvent {
  const LoggedInEvent({
    required this.nick,
    required this.serverName,
    required this.networkName,
    required this.isupport,
    required this.enabledCapabilities,
  });

  final String nick;
  final String serverName;
  final String networkName;
  final Map<String, String?> isupport;
  final Set<String> enabledCapabilities;
}

class IsupportEvent extends IrcEvent {
  const IsupportEvent(this.tokens);

  final Map<String, String?> tokens;
}

class CapabilitiesEvent extends IrcEvent {
  const CapabilitiesEvent({required this.available, required this.enabled});

  final Set<String> available;
  final Set<String> enabled;
}

enum SaslOutcome { success, failed, aborted }

class SaslEvent extends IrcEvent {
  const SaslEvent(this.outcome, {this.account, this.detail});

  final SaslOutcome outcome;
  final String? account;
  final String? detail;
}

/// A chat line, either live or replayed from server history.
class ChatEvent extends IrcEvent {
  const ChatEvent({
    required this.target,
    required this.nick,
    required this.text,
    required this.time,
    required this.kind,
    this.msgid,
    this.replyTo,
    this.account,
    this.isHistory = false,
    this.isSelf = false,
    this.tags = const {},
  });

  final String target;
  final String nick;
  final String text;
  final DateTime time;
  final ChatKind kind;
  final String? msgid;
  final String? replyTo;
  final String? account;
  final bool isHistory;
  final bool isSelf;
  final Map<String, String?> tags;
}

class JoinEvent extends IrcEvent {
  const JoinEvent({
    required this.channel,
    required this.nick,
    required this.time,
    this.account,
    this.realName,
    this.isSelf = false,
  });

  final String channel;
  final String nick;
  final DateTime time;
  final String? account;
  final String? realName;
  final bool isSelf;
}

class PartEvent extends IrcEvent {
  const PartEvent({
    required this.channel,
    required this.nick,
    required this.time,
    this.reason = '',
    this.isSelf = false,
  });

  final String channel;
  final String nick;
  final DateTime time;
  final String reason;
  final bool isSelf;
}

class QuitEvent extends IrcEvent {
  const QuitEvent({required this.nick, required this.time, this.reason = '', this.isSelf = false});

  final String nick;
  final DateTime time;
  final String reason;
  final bool isSelf;
}

class KickEvent extends IrcEvent {
  const KickEvent({
    required this.channel,
    required this.nick,
    required this.by,
    required this.time,
    this.reason = '',
    this.isSelf = false,
  });

  final String channel;
  final String nick;
  final String by;
  final DateTime time;
  final String reason;
  final bool isSelf;
}

class NickChangeEvent extends IrcEvent {
  const NickChangeEvent({
    required this.oldNick,
    required this.newNick,
    required this.time,
    this.isSelf = false,
  });

  final String oldNick;
  final String newNick;
  final DateTime time;
  final bool isSelf;
}

class ModeChange {
  const ModeChange({required this.mode, required this.adding, this.argument});

  final String mode;
  final bool adding;
  final String? argument;

  @override
  String toString() =>
      '${adding ? '+' : '-'}$mode${argument == null ? '' : ' $argument'}';
}

class ModeEvent extends IrcEvent {
  const ModeEvent({
    required this.target,
    required this.by,
    required this.changes,
    required this.time,
  });

  final String target;
  final String by;
  final List<ModeChange> changes;
  final DateTime time;
}

class TopicEvent extends IrcEvent {
  const TopicEvent({
    required this.channel,
    required this.topic,
    required this.time,
    this.by,
    this.isInitial = false,
  });

  final String channel;
  final String topic;
  final DateTime time;
  final String? by;
  final bool isInitial;
}

class MembersEvent extends IrcEvent {
  const MembersEvent({required this.channel, required this.members, this.complete = true});

  final String channel;
  final List<IrcMember> members;
  final bool complete;
}

class AwayEvent extends IrcEvent {
  const AwayEvent({required this.nick, required this.away, this.message = ''});

  final String nick;
  final bool away;
  final String message;
}

/// Anything the server wants to tell us outside a channel: MOTD, numerics,
/// errors, monitor notifications.
/// A non-ACTION CTCP message, e.g. a DCC offer.
class CtcpEvent extends IrcEvent {
  const CtcpEvent({
    required this.nick,
    required this.target,
    required this.verb,
    this.argument = '',
  });

  final String nick;
  final String target;
  final String verb;
  final String argument;

  /// The full CTCP body, which is what the DCC parser expects.
  String get body => argument.isEmpty ? verb : '$verb $argument';
}

class ServerNoticeEvent extends IrcEvent {
  const ServerNoticeEvent(this.text, {this.numeric, this.target = '*server*'});

  final String text;
  final int? numeric;
  final String target;
}

/// TAGMSG that is not a recognised client-only extension.
class TagMessageEvent extends IrcEvent {
  const TagMessageEvent({required this.target, required this.nick, required this.tags});

  final String target;
  final String nick;
  final Map<String, String?> tags;
}

class ReactionEvent extends IrcEvent {
  const ReactionEvent({
    required this.target,
    required this.nick,
    required this.msgid,
    required this.reaction,
    this.removed = false,
  });

  final String target;
  final String nick;
  final String msgid;
  final String reaction;
  final bool removed;
}

class TypingEvent extends IrcEvent {
  const TypingEvent({required this.target, required this.nick, required this.state});

  final String target;
  final String nick;
  final String state;
}

class ReadMarkerEvent extends IrcEvent {
  const ReadMarkerEvent({required this.target, required this.nick, required this.at});

  final String target;
  final String nick;
  final DateTime at;
}
