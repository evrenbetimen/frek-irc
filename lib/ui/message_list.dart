import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:frek_irc/data/models.dart';
import 'package:frek_irc/state/app_controller.dart';
import 'package:frek_irc/ui/message_media.dart';
import 'package:frek_irc/ui/theme.dart';
import 'package:frek_irc/ui/widgets/irc_text.dart';

class MessageList extends ConsumerWidget {
  const MessageList({
    super.key,
    required this.network,
    required this.target,
    required this.myNick,
  });

  final NetworkView network;
  final TargetView target;
  final String myNick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(appControllerProvider.notifier);
    final rows = _buildRows(target.messages);

    if (rows.isEmpty) {
      return _EmptyConversation(network: network, target: target);
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.axis == Axis.vertical &&
            notification.metrics.extentAfter < 260 &&
            target.hasMoreHistory) {
          controller.loadOlder();
        }
        return false;
      },
      child: ListView.builder(
        reverse: true,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        itemCount: rows.length,
        itemBuilder: (context, index) {
          final row = rows[rows.length - 1 - index];
          return _MessageRowWidget(
            key: ValueKey('msg-${row.message.time.microsecondsSinceEpoch}-$index'),
            row: row,
            network: network,
            target: target,
            myNick: myNick,
            onNickTap: (nick) => controller.openDirectMessage(network.record.id, nick),
          );
        },
      ),
    );
  }

  static List<_Row> _buildRows(List<ChatMessage> messages) {
    final rows = <_Row>[];
    DateTime? lastDay;
    ChatMessage? previous;
    for (final message in messages) {
      final day = DateUtils.dateOnly(message.time.toLocal());
      final newDay = lastDay == null || day != lastDay;
      final grouped = !newDay &&
          previous != null &&
          previous.nick == message.nick &&
          previous.kind == message.kind &&
          previous.kind != MessageKind.event &&
          previous.kind != MessageKind.server &&
          message.time.difference(previous.time).inMinutes < 5;
      rows.add(_Row(message: message, showDay: newDay, grouped: grouped));
      lastDay = day;
      previous = message;
    }
    return rows;
  }
}

class _Row {
  const _Row({required this.message, required this.showDay, required this.grouped});

  final ChatMessage message;
  final bool showDay;
  final bool grouped;
}

class _MessageRowWidget extends StatelessWidget {
  const _MessageRowWidget({
    super.key,
    required this.row,
    required this.network,
    required this.target,
    required this.myNick,
    required this.onNickTap,
  });

  final _Row row;
  final NetworkView network;
  final TargetView target;
  final String myNick;
  final ValueChanged<String> onNickTap;

  @override
  Widget build(BuildContext context) {
    final message = row.message;
    final children = <Widget>[
      if (row.showDay) _DayDivider(time: message.time),
      switch (message.kind) {
        MessageKind.event => _EventLine(message: message),
        MessageKind.server => _ServerLine(message: message),
        MessageKind.action => _ActionLine(
            message: message,
            grouped: row.grouped,
            myNick: myNick,
            onNickTap: onNickTap,
          ),
        MessageKind.notice => _NoticeLine(
            message: message,
            grouped: row.grouped,
            myNick: myNick,
            onNickTap: onNickTap,
          ),
        MessageKind.message => _ChatLine(
            message: message,
            grouped: row.grouped,
            myNick: myNick,
            onNickTap: onNickTap,
          ),
      },
      if (message.kind == MessageKind.message ||
          message.kind == MessageKind.notice ||
          message.kind == MessageKind.action)
        Padding(
          padding: const EdgeInsets.only(left: 58),
          child: MessageAttachments(text: message.text),
        ),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }
}

class _ChatLine extends StatelessWidget {
  const _ChatLine({
    required this.message,
    required this.grouped,
    required this.myNick,
    required this.onNickTap,
  });

  final ChatMessage message;
  final bool grouped;
  final String myNick;
  final ValueChanged<String> onNickTap;

  @override
  Widget build(BuildContext context) {
    final mention = _mentions(message, myNick);
    final color = nickColor(message.nick);
    return Container(
      decoration: mention
          ? BoxDecoration(
              color: FrekColors.mention.withValues(alpha: 0.055),
              border: const Border(
                left: BorderSide(color: FrekColors.mention, width: 2),
              ),
            )
          : null,
      padding: EdgeInsets.only(left: mention ? 8 : 0),
      child: Padding(
        padding: EdgeInsets.only(top: grouped ? 1 : 5, bottom: 1),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 54,
              child: grouped
                  ? null
                  : Text(
                      _timeFormat.format(message.time.toLocal()),
                      style: FrekText.faint.copyWith(
                        fontSize: 10.5,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        height: 1.45,
                      ),
                    ),
            ),
            SizedBox(
              width: 118,
              child: grouped
                  ? null
                  : MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        onTap: () => onNickTap(message.nick),
                        child: Row(
                          children: [
                            if (message.isSelf)
                              const Padding(
                                padding: EdgeInsets.only(right: 4, top: 2),
                                child: Icon(Icons.chevron_right_rounded, size: 11, color: FrekColors.textTertiary),
                              ),
                            Flexible(
                              child: Text(
                                message.nick,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.45,
                                  fontWeight: FontWeight.w600,
                                  color: mention ? FrekColors.mention : color,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
            ),
            Expanded(
              child: SelectionArea(
                child: IrcText(
                  message.text,
                  baseStyle: FrekText.base.copyWith(
                    color: message.isSelf ? FrekColors.text : const Color(0xFFDDE2EA),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionLine extends StatelessWidget {
  const _ActionLine({
    required this.message,
    required this.grouped,
    required this.myNick,
    required this.onNickTap,
  });

  final ChatMessage message;
  final bool grouped;
  final String myNick;
  final ValueChanged<String> onNickTap;

  @override
  Widget build(BuildContext context) {
    final color = nickColor(message.nick);
    return Padding(
      padding: EdgeInsets.only(top: grouped ? 1 : 5, bottom: 1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(width: 54),
          const SizedBox(
            width: 118,
            child: Text(
              '*',
              style: TextStyle(fontSize: 12.5, height: 1.45, color: FrekColors.textTertiary),
            ),
          ),
          Expanded(
            child: SelectionArea(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: message.nick,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.45,
                        fontWeight: FontWeight.w600,
                        color: color,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                    const TextSpan(text: ' '),
                    ...ircSpans(
                      message.text,
                      FrekText.base.copyWith(
                        color: FrekColors.textSecondary,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NoticeLine extends StatelessWidget {
  const _NoticeLine({
    required this.message,
    required this.grouped,
    required this.myNick,
    required this.onNickTap,
  });

  final ChatMessage message;
  final bool grouped;
  final String myNick;
  final ValueChanged<String> onNickTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: grouped ? 1 : 5, bottom: 1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 54,
            child: grouped
                ? null
                : Text(
                    _timeFormat.format(message.time.toLocal()),
                    style: FrekText.faint.copyWith(fontSize: 10.5, height: 1.45),
                  ),
          ),
          SizedBox(
            width: 118,
            child: grouped
                ? null
                : Text(
                    '-${message.nick}-',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.45,
                      fontWeight: FontWeight.w500,
                      color: FrekColors.textTertiary,
                    ),
                  ),
          ),
          Expanded(
            child: SelectionArea(
              child: IrcText(
                message.text,
                baseStyle: FrekText.base.copyWith(
                  color: FrekColors.textSecondary,
                  fontSize: 12.5,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EventLine extends StatelessWidget {
  const _EventLine({required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final glyph = _glyph(message.event);
    final color = _eventColor(message.event);
    return Padding(
      padding: const EdgeInsets.only(top: 3, bottom: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(width: 54),
          SizedBox(
            width: 118,
            child: Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  glyph,
                  style: TextStyle(fontSize: 10, height: 1.6, color: color.withValues(alpha: 0.8)),
                ),
              ),
            ),
          ),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: message.nick,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.45,
                      fontWeight: FontWeight.w600,
                      color: FrekColors.textSecondary,
                    ),
                  ),
                  TextSpan(
                    text: ' ${message.text}',
                    style: TextStyle(fontSize: 12, height: 1.45, color: color),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _glyph(String? event) {
    switch (event) {
      case 'join':
        return '+';
      case 'part':
        return '−';
      case 'quit':
        return '×';
      case 'kick':
        return '!';
      case 'nick':
        return '→';
      case 'mode':
        return '±';
      case 'topic':
        return '§';
      default:
        return '·';
    }
  }

  Color _eventColor(String? event) {
    switch (event) {
      case 'join':
        return FrekColors.online.withValues(alpha: 0.75);
      case 'part':
      case 'quit':
        return FrekColors.textTertiary;
      case 'kick':
        return FrekColors.danger.withValues(alpha: 0.85);
      default:
        return FrekColors.textTertiary;
    }
  }
}

class _ServerLine extends StatelessWidget {
  const _ServerLine({required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(width: 54),
          const SizedBox(
            width: 118,
            child: Padding(
              padding: EdgeInsets.only(right: 8),
              child: Align(
                alignment: Alignment.centerRight,
                child: Text(
                  '—',
                  style: TextStyle(fontSize: 10, height: 1.6, color: FrekColors.textTertiary),
                ),
              ),
            ),
          ),
          Expanded(
            child: Text(
              message.text,
              style: FrekText.mono.copyWith(fontSize: 11, color: FrekColors.textTertiary, height: 1.5),
            ),
          ),
        ],
      ),
    );
  }
}

class _DayDivider extends StatelessWidget {
  const _DayDivider({required this.time});

  final DateTime time;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          const Expanded(child: Divider()),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              _dayLabel(time.toLocal()),
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.3,
                color: FrekColors.textTertiary,
              ),
            ),
          ),
          const Expanded(child: Divider()),
        ],
      ),
    );
  }

  static String _dayLabel(DateTime date) {
    final now = DateTime.now();
    final today = DateUtils.dateOnly(now);
    final day = DateUtils.dateOnly(date);
    final difference = today.difference(day).inDays;
    if (difference == 0) return 'Today';
    if (difference == 1) return 'Yesterday';
    if (difference < 7) return DateFormat('EEEE').format(date);
    if (date.year == now.year) return DateFormat('d MMMM').format(date);
    return DateFormat('d MMMM y').format(date);
  }
}

class _EmptyConversation extends StatelessWidget {
  const _EmptyConversation({required this.network, required this.target});

  final NetworkView network;
  final TargetView target;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              target.isChannel ? Icons.tag_rounded : Icons.alternate_email_rounded,
              size: 24,
              color: FrekColors.textTertiary,
            ),
            const SizedBox(height: 14),
            Text(
              target.isChannel ? 'The start of ${target.name}' : 'Direct messages with ${target.name}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              network.isConnected
                  ? 'Messages are archived locally with full-text search. Press ⌘K to find anything.'
                  : 'Not connected yet — the connection is starting in the background.',
              textAlign: TextAlign.center,
              style: FrekText.faint.copyWith(height: 1.45),
            ),
          ],
        ),
      ),
    );
  }
}

final DateFormat _timeFormat = DateFormat('HH:mm');

bool _mentions(ChatMessage message, String myNick) {
  if (myNick.isEmpty) return false;
  if (!message.isChannelLike) {
    return !message.isSelf;
  }
  final plain = message.plainText;
  try {
    return RegExp(
      '(^|[^A-Za-z0-9_\\[\\]\\\\`^{}|-])${RegExp.escape(myNick)}([^A-Za-z0-9_\\[\\]\\\\`^{}|-]|\$)',
      caseSensitive: false,
    ).hasMatch(plain);
  } catch (_) {
    return plain.toLowerCase().contains(myNick.toLowerCase());
  }
}

extension on ChatMessage {
  bool get isChannelLike => target.startsWith('#') || target.startsWith('&');
}
