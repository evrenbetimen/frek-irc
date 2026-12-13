/// Maps the IRC engine's typed events onto mSL events.
library;

import 'package:frek_irc/irc/events.dart';

import 'msl_host.dart';

MslEvent? mslEventFromIrc(
  IrcEvent event, {
  required String myNick,
  required String networkName,
  required String serverName,
  required int serverPort,
}) {
  switch (event) {
    case ChatEvent():
      if (event.isSelf) return null;
      final channel = event.target.startsWith('#') || event.target.startsWith('&')
          ? event.target
          : null;
      final name = switch (event.kind) {
        ChatKind.action => 'ACTION',
        ChatKind.notice => 'NOTICE',
        ChatKind.message => 'TEXT',
        ChatKind.server => 'NOTICE',
      };
      return MslEvent(
        name: name,
        nick: event.nick,
        text: event.text,
        channel: channel,
        target: event.target,
        account: event.account,
      );
    case JoinEvent():
      if (event.isSelf) {
        return MslEvent(
          name: 'OPEN',
          nick: event.nick,
          text: event.channel,
          channel: event.channel,
          target: event.channel,
          isSelf: true,
        );
      }
      return MslEvent(
        name: 'JOIN',
        nick: event.nick,
        text: event.channel,
        channel: event.channel,
        target: event.channel,
        account: event.account,
      );
    case PartEvent():
      if (event.isSelf) return null;
      return MslEvent(
        name: 'PART',
        nick: event.nick,
        text: event.reason,
        channel: event.channel,
        target: event.channel,
      );
    case QuitEvent():
      if (event.isSelf) return null;
      return MslEvent(name: 'QUIT', nick: event.nick, text: event.reason);
    case KickEvent():
      return MslEvent(
        name: 'KICK',
        nick: event.by,
        text: event.reason,
        channel: event.channel,
        target: event.channel,
        fields: <String, String>{'kicked': event.nick},
      );
    case NickChangeEvent():
      if (event.isSelf) return null;
      return MslEvent(name: 'NICK', nick: event.oldNick, text: event.newNick);
    case ModeEvent():
      if (!event.target.startsWith('#') && !event.target.startsWith('&')) return null;
      return MslEvent(
        name: 'MODE',
        nick: event.by,
        text: event.changes.map((change) => change.toString()).join(' '),
        channel: event.target,
        target: event.target,
      );
    case TopicEvent():
      if (event.isInitial) return null;
      return MslEvent(
        name: 'TOPIC',
        nick: event.by ?? serverName,
        text: event.topic,
        channel: event.channel,
        target: event.channel,
      );
    case PhaseEvent():
      if (event.phase == ConnectionPhase.connected) {
        return MslEvent(
          name: 'CONNECT',
          nick: myNick,
          text: '$serverName $serverPort',
          fields: <String, String>{'network': networkName},
        );
      }
      if (event.phase == ConnectionPhase.disconnected) {
        return MslEvent(name: 'DISCONNECT', nick: myNick, text: event.detail ?? '');
      }
      return null;
    default:
      return null;
  }
}
