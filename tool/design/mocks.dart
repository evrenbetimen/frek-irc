import 'package:flutter/material.dart';

import 'package:frek_irc/ui/design/tokens.dart';

// Static mocks for Phase 7. They are built from the real design tokens and from
// no production widgets on purpose: the point of this pass is to fix the look
// before any existing screen is touched. Every value here comes from
// lib/ui/design/tokens.dart.

const _hair = FrekTokens.hairline;
const _hairStrong = FrekTokens.hairlineStrong;

const BorderSide _side = BorderSide(color: _hair, width: FrekTokens.hairlineWidth);

class MockNet {
  const MockNet(this.label, this.hue, {this.unread = false, this.mentions = 0, this.connected = true});

  final String label;
  final Color hue;
  final bool unread;
  final int mentions;
  final bool connected;
}

class MockChannel {
  const MockChannel(
    this.name, {
    this.unread = false,
    this.mentions = 0,
    this.private = false,
    this.hovered = false,
    this.selected = false,
  });

  final String name;
  final bool unread;
  final int mentions;
  final bool private;
  final bool hovered;
  final bool selected;
}

class MockMessage {
  const MockMessage({
    required this.nick,
    required this.time,
    required this.lines,
    this.replyTo,
    this.hovered = false,
    this.self = false,
    this.grouped = false,
  });

  final String nick;
  final String time;
  final List<String> lines;
  final String? replyTo;
  final bool hovered;
  final bool self;
  final bool grouped;
}

/// One screen of the workspace at a fixed logical size.
class MockScene extends StatelessWidget {
  const MockScene({
    super.key,
    required this.child,
    this.width = 1180,
    this.height = 760,
  });

  final Widget child;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Material(
        color: FrekTokens.canvas,
        child: SizedBox(width: width, height: height, child: child),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Rail
// ---------------------------------------------------------------------------

class MockRail extends StatelessWidget {
  const MockRail({super.key, required this.networks, required this.selected});

  final List<MockNet> networks;
  final int selected;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: FrekTokens.railWidth,
      decoration: const BoxDecoration(
        color: FrekTokens.rail,
        border: Border(right: _side),
      ),
      child: Column(
        children: [
          const SizedBox(height: FrekTokens.space5),
          _railHome(),
          const SizedBox(height: FrekTokens.space5),
          Container(width: 28, height: 1, color: _hair),
          const SizedBox(height: FrekTokens.space5),
          for (var i = 0; i < networks.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: FrekTokens.space3),
              child: _RailTile(net: networks[i], selected: i == selected),
            ),
          const Spacer(),
          _railAction(Icons.add_rounded, 'Add network'),
          const SizedBox(height: FrekTokens.space2),
          _railAction(Icons.settings_outlined, 'Preferences'),
          const SizedBox(height: FrekTokens.space5),
        ],
      ),
    );
  }

  Widget _railHome() {
    return Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0x1A5EEAD4),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0x665EEAD4), width: FrekTokens.hairlineWidth),
        ),
        child: Text(
          'F',
          style: FrekType.heading.copyWith(
            fontSize: 17,
            color: FrekTokens.accent,
            height: 1,
            letterSpacing: -0.3,
          ),
        ),
    );
  }

  Widget _railAction(IconData icon, String label) {
    return Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: FrekTokens.raised,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: _hair, width: FrekTokens.hairlineWidth),
        ),
      child: Icon(icon, size: 18, color: FrekTokens.textSecondary),
    );
  }
}

class _RailTile extends StatelessWidget {
  const _RailTile({required this.net, required this.selected});

  final MockNet net;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final tile = Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Color.alphaBlend(net.hue.withValues(alpha: selected ? 0.22 : 0.13), FrekTokens.raised),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: selected ? net.hue.withValues(alpha: 0.55) : _hair,
          width: FrekTokens.hairlineWidth,
        ),
      ),
      child: Text(
        net.label.characters.first.toUpperCase(),
        style: FrekType.subtitle.copyWith(color: net.hue, height: 1, letterSpacing: -0.2),
      ),
    );

    return SizedBox(
      width: FrekTokens.railWidth,
      height: 44,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          if (selected)
            Positioned(
              left: 0,
              child: Container(
                width: 3,
                height: 22,
                decoration: const BoxDecoration(
                  color: FrekTokens.text,
                  borderRadius: BorderRadius.horizontal(right: Radius.circular(2)),
                ),
              ),
            ),
          tile,
          if (net.unread && net.mentions == 0)
            Positioned(
              left: 8,
              bottom: 6,
              child: Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: FrekTokens.text,
                  shape: BoxShape.circle,
                  border: Border.all(color: FrekTokens.rail, width: 1),
                ),
              ),
            ),
          if (net.mentions > 0)
            Positioned(
              left: 4,
              bottom: 4,
              child: _Badge(count: net.mentions),
            ),
          if (!net.connected)
            Positioned(
              right: 8,
              top: 8,
              child: Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: FrekTokens.danger,
                  shape: BoxShape.circle,
                  border: Border.all(color: FrekTokens.rail, width: 1.5),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.count, this.muted = false});

  final int count;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 16),
      height: 16,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: muted ? const Color(0xFF2A313A) : FrekTokens.mention,
        borderRadius: BorderRadius.circular(FrekTokens.radiusPill),
        border: Border.all(color: FrekTokens.canvas, width: 2),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: FrekType.badge.copyWith(
          color: muted ? FrekTokens.text : const Color(0xFF241703),
          fontSize: 10.5,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Channel column
// ---------------------------------------------------------------------------

class MockChannelColumn extends StatelessWidget {
  const MockChannelColumn({
    super.key,
    required this.network,
    required this.hue,
    required this.channels,
    required this.threads,
    required this.scripts,
    this.dms = const <MockChannel>[],
    this.search = 'Search or jump to…',
  });

  final String network;
  final Color hue;
  final List<MockChannel> channels;
  final List<MockChannel> threads;
  final List<MockChannel> scripts;
  final List<MockChannel> dms;
  final String search;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: FrekTokens.channelColumnWidth,
      decoration: const BoxDecoration(
        color: FrekTokens.panel,
        border: Border(right: _side),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(context),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              FrekTokens.space5,
              0,
              FrekTokens.space5,
              FrekTokens.space4,
            ),
            child: _searchField(),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: FrekTokens.space6),
              children: [
                _section('CHANNELS', count: channels.length),
                if (channels.isEmpty)
                  _emptyHint('Press ⌘K to join a channel')
                else
                  for (final channel in channels) _row(channel, Icons.tag_rounded),
                const SizedBox(height: FrekTokens.space5),
                _section('THREADS', count: threads.length),
                if (threads.isEmpty)
                  _emptyHint('Replies you start appear here')
                else
                  for (final thread in threads) _row(thread, Icons.forum_outlined),
                const SizedBox(height: FrekTokens.space5),
                _section('SCRIPT WINDOWS', count: scripts.length),
                for (final script in scripts) _row(script, Icons.code_rounded),
                if (dms.isNotEmpty) ...[
                  const SizedBox(height: FrekTokens.space5),
                  _section('DIRECT MESSAGES', count: dms.length),
                  for (final dm in dms) _row(dm, Icons.chat_bubble_outline_rounded),
                ],
              ],
            ),
          ),
          Container(height: 1, color: _hair),
          _footer(),
        ],
      ),
    );
  }

  Widget _header(BuildContext context) {
    return SizedBox(
      height: FrekTokens.headerHeight,
      child: InkWell(
        onTap: () {},
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: FrekTokens.space5),
          child: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: FrekTokens.online,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: FrekTokens.space4),
              Expanded(
                child: Text(
                  network,
                  overflow: TextOverflow.ellipsis,
                  style: FrekType.subtitle.copyWith(fontSize: 14.5),
                ),
              ),
              Icon(Icons.unfold_more_rounded, size: 16, color: FrekTokens.textTertiary),
            ],
          ),
        ),
      ),
    );
  }

  Widget _searchField() {
    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: FrekTokens.space4),
      decoration: BoxDecoration(
        color: FrekTokens.raised,
        borderRadius: BorderRadius.circular(FrekTokens.radiusControl),
        border: Border.all(color: _hair, width: FrekTokens.hairlineWidth),
      ),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 15, color: FrekTokens.textTertiary),
          const SizedBox(width: FrekTokens.space3),
          Expanded(
            child: Text(
              search,
              overflow: TextOverflow.ellipsis,
              style: FrekType.meta.copyWith(fontSize: 12, color: FrekTokens.textTertiary),
            ),
          ),
          _Kbd('⌘K'),
        ],
      ),
    );
  }

  Widget _section(String title, {required int count}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        FrekTokens.space5,
        FrekTokens.space4,
        FrekTokens.space4,
        FrekTokens.space1,
      ),
      child: Row(
        children: [
          Icon(Icons.keyboard_arrow_down_rounded, size: 14, color: FrekTokens.textTertiary),
          const SizedBox(width: FrekTokens.space1),
          Text(title, style: FrekType.caption),
          const SizedBox(width: FrekTokens.space2),
          Text('$count', style: FrekType.meta.copyWith(fontSize: 10.5, color: FrekTokens.textTertiary)),
        ],
      ),
    );
  }

  Widget _emptyHint(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        FrekTokens.space5 + 16,
        FrekTokens.space1,
        FrekTokens.space5,
        FrekTokens.space2,
      ),
      child: Text(
        text,
        style: FrekType.meta.copyWith(fontSize: 11, color: FrekTokens.textTertiary),
      ),
    );
  }

  Widget _row(MockChannel channel, IconData icon) {
    final background = channel.selected
        ? FrekTokens.selected
        : channel.hovered
            ? FrekTokens.raised
            : Colors.transparent;
    return Container(
      height: 30,
      margin: const EdgeInsets.symmetric(horizontal: FrekTokens.space3),
      padding: const EdgeInsets.symmetric(horizontal: FrekTokens.space3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(FrekTokens.radiusControl),
      ),
      child: Row(
        children: [
          Icon(
            icon,
            size: 15,
            color: channel.unread || channel.selected
                ? FrekTokens.textSecondary
                : FrekTokens.textTertiary,
          ),
          const SizedBox(width: FrekTokens.space3),
          Expanded(
            child: Text(
              channel.name,
              overflow: TextOverflow.ellipsis,
              style: channel.unread || channel.selected
                  ? FrekType.label.copyWith(fontSize: 13.5)
                  : FrekType.label.copyWith(fontSize: 13.5, color: FrekTokens.textSecondary),
            ),
          ),
          if (channel.hovered && channel.mentions == 0 && !channel.selected)
            Icon(Icons.more_horiz_rounded, size: 15, color: FrekTokens.textSecondary),
          if (channel.unread && channel.mentions == 0 && !channel.hovered)
            Container(
              width: 6,
              height: 6,
              decoration: const BoxDecoration(color: FrekTokens.text, shape: BoxShape.circle),
            ),
          if (channel.mentions > 0) ...[
            const SizedBox(width: FrekTokens.space2),
            _Badge(count: channel.mentions, muted: !channel.selected),
          ],
        ],
      ),
    );
  }

  Widget _footer() {
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: FrekTokens.space4),
      color: FrekTokens.panel,
      child: Row(
        children: [
          _Avatar(nick: 'evren', size: 26),
          const SizedBox(width: FrekTokens.space4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('evren', style: FrekType.label.copyWith(fontSize: 12.5)),
                Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: FrekTokens.online,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text('connected', style: FrekType.meta.copyWith(fontSize: 10.5)),
                  ],
                ),
              ],
            ),
          ),
          Icon(Icons.mic_off_outlined, size: 16, color: FrekTokens.textTertiary),
          const SizedBox(width: FrekTokens.space4),
          Icon(Icons.headphones_outlined, size: 16, color: FrekTokens.textTertiary),
        ],
      ),
    );
  }
}

class _Kbd extends StatelessWidget {
  const _Kbd(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: FrekTokens.panel,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: _hairStrong, width: FrekTokens.hairlineWidth),
      ),
      child: Text(
        label,
        style: FrekType.meta.copyWith(fontSize: 10, color: FrekTokens.textSecondary, height: 1.2),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Message view
// ---------------------------------------------------------------------------

class MockMessageView extends StatelessWidget {
  const MockMessageView({
    super.key,
    required this.channel,
    required this.topic,
    required this.members,
    required this.children,
    this.composerHint = 'Message #frek-irc',
    this.theme = false,
    this.showThreadPane = false,
  });

  final String channel;
  final String topic;
  final int members;
  final List<Widget> children;
  final String composerHint;
  final bool theme;
  final bool showThreadPane;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Row(
        children: [
          Expanded(
            child: Column(
              children: [
                _header(),
                Expanded(
                  child: Stack(
                    children: [
                      ListView(padding: const EdgeInsets.only(top: FrekTokens.space4), children: children),
                      // A fade at the top is the only "gradient" in the system:
                      // it tells you the log scrolls, it is 24px tall, and it
                      // disappears the moment you reach the top.
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: IgnorePointer(
                          child: Container(
                            height: 24,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  FrekTokens.canvas,
                                  FrekTokens.canvas.withValues(alpha: 0),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                _composer(),
              ],
            ),
          ),
          if (showThreadPane) const MockThreadPane(),
        ],
      ),
    );
  }

  Widget _header() {
    return Container(
      height: FrekTokens.headerHeight,
      decoration: const BoxDecoration(
        color: FrekTokens.raised,
        border: Border(bottom: _side),
      ),
      padding: const EdgeInsets.symmetric(horizontal: FrekTokens.space5),
      child: Row(
        children: [
          Icon(Icons.tag_rounded, size: 17, color: FrekTokens.textTertiary),
          const SizedBox(width: FrekTokens.space3),
          Text(channel, style: FrekType.subtitle),
          const SizedBox(width: FrekTokens.space5),
          Container(width: 1, height: 16, color: _hairStrong),
          const SizedBox(width: FrekTokens.space5),
          Flexible(
            child: Text(
              topic,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: FrekType.body.copyWith(fontSize: 12.5, color: FrekTokens.textSecondary),
            ),
          ),
          const SizedBox(width: FrekTokens.space5),
          _headerAction(Icons.people_outline_rounded, '$members'),
          _headerAction(Icons.search_rounded, null),
          _headerAction(Icons.push_pin_outlined, '3'),
          _headerAction(Icons.more_horiz_rounded, null),
        ],
      ),
    );
  }

  Widget _headerAction(IconData icon, String? count) {
    return Padding(
      padding: const EdgeInsets.only(left: FrekTokens.space5),
      child: Row(
        children: [
          Icon(icon, size: 16, color: FrekTokens.textSecondary),
          if (count != null) ...[
            const SizedBox(width: 4),
            Text(count, style: FrekType.meta.copyWith(color: FrekTokens.textSecondary)),
          ],
        ],
      ),
    );
  }

  Widget _composer() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        FrekTokens.space5,
        FrekTokens.space4,
        FrekTokens.space5,
        FrekTokens.space5,
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: FrekTokens.space4,
          vertical: FrekTokens.space3,
        ),
        decoration: BoxDecoration(
          color: FrekTokens.raised,
          borderRadius: BorderRadius.circular(FrekTokens.radiusPanel),
          border: Border.all(
            color: theme ? FrekTokens.accent.withValues(alpha: 0.5) : _hair,
            width: FrekTokens.hairlineWidth,
          ),
        ),
        child: Row(
          children: [
            Icon(Icons.add_circle_outline_rounded, size: 18, color: FrekTokens.textSecondary),
            const SizedBox(width: FrekTokens.space4),
            Expanded(
              child: Text(
                composerHint,
                style: FrekType.body.copyWith(
                  fontSize: 13.5,
                  color: theme ? FrekTokens.text : FrekTokens.textTertiary,
                ),
              ),
            ),
            Icon(Icons.format_size_rounded, size: 17, color: FrekTokens.textSecondary),
            const SizedBox(width: FrekTokens.space5),
            Text(
              '⏎ send',
              style: FrekType.meta.copyWith(fontSize: 10.5, color: FrekTokens.textTertiary),
            ),
          ],
        ),
      ),
    );
  }
}

class MockDayDivider extends StatelessWidget {
  const MockDayDivider(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        FrekTokens.space5,
        FrekTokens.space5,
        FrekTokens.space5,
        FrekTokens.space3,
      ),
      child: Row(
        children: [
          Text(label, style: FrekType.caption.copyWith(color: FrekTokens.textSecondary)),
          const SizedBox(width: FrekTokens.space4),
          const Expanded(child: Divider(height: 1)),
        ],
      ),
    );
  }
}

class MockUnreadBoundary extends StatelessWidget {
  const MockUnreadBoundary({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: FrekTokens.space2),
      child: Row(
        children: [
          Expanded(
            child: Container(height: 1, color: FrekTokens.mention.withValues(alpha: 0.45)),
          ),
          const SizedBox(width: FrekTokens.space3),
          Text(
            'NEW',
            style: FrekType.caption.copyWith(color: FrekTokens.mention, fontSize: 10),
          ),
          const SizedBox(width: FrekTokens.space3),
          Expanded(
            child: Container(height: 1, color: FrekTokens.mention.withValues(alpha: 0.45)),
          ),
        ],
      ),
    );
  }
}

class MockEventLine extends StatelessWidget {
  const MockEventLine(this.text, {super.key, this.time});

  final String text;
  final String? time;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        FrekTokens.space6 + 32 + FrekTokens.space4,
        2,
        FrekTokens.space5,
        2,
      ),
      child: Row(
        children: [
          if (time != null) ...[
            Text(time!, style: FrekType.timestamp.copyWith(fontSize: 10.5)),
            const SizedBox(width: FrekTokens.space4),
          ],
          Flexible(
            child: Text(
              text,
              style: FrekType.meta.copyWith(fontSize: 11.5, color: FrekTokens.textTertiary),
            ),
          ),
        ],
      ),
    );
  }
}

class MockMessageRow extends StatelessWidget {
  const MockMessageRow(this.message, {super.key, this.highlight = false});

  final MockMessage message;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final nickColour = message.self ? FrekTokens.accent : _hue(message.nick);
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (message.replyTo != null) _replyContext(),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              message.nick,
              style: FrekType.label.copyWith(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: nickColour,
                height: 1.5,
              ),
            ),
            const SizedBox(width: FrekTokens.space4),
            Text(message.time, style: FrekType.timestamp.copyWith(fontSize: 11, height: 1.75)),
          ],
        ),
        for (final line in message.lines)
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Text(line, style: FrekType.body),
          ),
      ],
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          padding: EdgeInsets.fromLTRB(
            FrekTokens.space6,
            message.grouped ? 1 : FrekTokens.space2,
            FrekTokens.space5,
            1,
          ),
          color: message.hovered || highlight ? FrekTokens.raised : Colors.transparent,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 32,
                child: message.grouped
                    ? null
                    : _Avatar(nick: message.nick, size: 32, hue: nickColour),
              ),
              const SizedBox(width: FrekTokens.space4),
              Expanded(child: body),
            ],
          ),
        ),
        if (message.hovered)
          Positioned(
            top: -6,
            right: FrekTokens.space5,
            child: Container(
              height: 26,
              padding: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                color: FrekTokens.overlay,
                borderRadius: BorderRadius.circular(FrekTokens.radiusControl),
                border: Border.all(color: _hairStrong, width: FrekTokens.hairlineWidth),
              ),
              child: Row(
                children: [
                  _hoverAction(Icons.emoji_emotions_outlined, 'React'),
                  _hoverAction(Icons.reply_rounded, 'Reply'),
                  _hoverAction(Icons.forum_outlined, 'Thread'),
                  _hoverAction(Icons.more_horiz_rounded, 'More'),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _hoverAction(IconData icon, String label) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Icon(icon, size: 15, color: FrekTokens.textSecondary),
    );
  }

  Widget _replyContext() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 1),
      child: Row(
        children: [
          Container(
            width: 14,
            height: 12,
            decoration: const BoxDecoration(
              border: Border(
                left: BorderSide(color: _hairStrong, width: 2),
                top: BorderSide(color: _hairStrong, width: 2),
              ),
              borderRadius: BorderRadius.only(topLeft: Radius.circular(4)),
            ),
          ),
          const SizedBox(width: FrekTokens.space3),
          Text(
            message.replyTo!.split(':').first,
            style: FrekType.meta.copyWith(fontSize: 11.5, color: FrekTokens.textSecondary),
          ),
          const SizedBox(width: FrekTokens.space2),
          Flexible(
            child: Text(
              message.replyTo!.split(':').last,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: FrekType.meta.copyWith(fontSize: 11.5),
            ),
          ),
        ],
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.nick, this.size = 32, this.hue});

  final String nick;
  final double size;
  final Color? hue;

  @override
  Widget build(BuildContext context) {
    final colour = hue ?? _hue(nick);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Color.alphaBlend(colour.withValues(alpha: 0.18), FrekTokens.raised),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: colour.withValues(alpha: 0.22), width: FrekTokens.hairlineWidth),
      ),
      child: Text(
        nick.characters.first.toUpperCase(),
        style: FrekType.label.copyWith(
          fontSize: size * 0.42,
          height: 1,
          fontWeight: FontWeight.w600,
          color: colour,
        ),
      ),
    );
  }
}

Color _hue(String nick) => networkHue(nick);

// ---------------------------------------------------------------------------
// Member list
// ---------------------------------------------------------------------------

class MockMember {
  const MockMember(this.nick, {this.role = 'member', this.away = false, this.account});
  final String nick;
  final String role;
  final bool away;
  final String? account;
}

class MockMemberList extends StatelessWidget {
  const MockMemberList({super.key, required this.members});

  final List<MockMember> members;

  @override
  Widget build(BuildContext context) {
    final ops = members.where((m) => m.role == 'op').toList();
    final voice = members.where((m) => m.role == 'voice').toList();
    final rest = members.where((m) => m.role == 'member').toList();
    return Container(
      width: FrekTokens.memberListWidth,
      decoration: const BoxDecoration(
        color: FrekTokens.panel,
        border: Border(left: _side),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(0, FrekTokens.space4, 0, FrekTokens.space6),
        children: [
          if (ops.isNotEmpty) _section('OPS — ${ops.length}', ops),
          if (voice.isNotEmpty) _section('VOICE — ${voice.length}', voice),
          if (rest.isNotEmpty) _section('MEMBERS — ${rest.length}', rest),
        ],
      ),
    );
  }

  Widget _section(String title, List<MockMember> list) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            FrekTokens.space4,
            FrekTokens.space4,
            FrekTokens.space4,
            FrekTokens.space2,
          ),
          child: Text(title, style: FrekType.caption.copyWith(fontSize: 10.5)),
        ),
        for (final member in list) _row(member),
      ],
    );
  }

  Widget _row(MockMember member) {
    final colour = member.away ? FrekTokens.textTertiary : _hue(member.nick);
    return Container(
      height: 32,
      margin: const EdgeInsets.symmetric(horizontal: FrekTokens.space3),
      padding: const EdgeInsets.symmetric(horizontal: FrekTokens.space3),
      child: Row(
        children: [
          _Avatar(nick: member.nick, size: 24, hue: colour),
          const SizedBox(width: FrekTokens.space4),
          Expanded(
            child: Text(
              member.nick,
              overflow: TextOverflow.ellipsis,
              style: FrekType.label.copyWith(
                fontSize: 12.5,
                color: member.away ? FrekTokens.textTertiary : colour,
              ),
            ),
          ),
          if (member.role == 'op')
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(3),
                border: Border.all(color: FrekTokens.mention.withValues(alpha: 0.5)),
              ),
              child: Text(
                'op',
                style: FrekType.meta.copyWith(fontSize: 9.5, color: FrekTokens.mention, height: 1.2),
              ),
            ),
          if (member.account != null) ...[
            const SizedBox(width: 4),
            Icon(Icons.verified_rounded, size: 12, color: FrekTokens.textTertiary),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Thread pane
// ---------------------------------------------------------------------------

class MockThreadPane extends StatelessWidget {
  const MockThreadPane({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: FrekTokens.threadPaneWidth,
      decoration: const BoxDecoration(
        color: FrekTokens.panel,
        border: Border(left: _side),
      ),
      child: Column(
        children: [
          Container(
            height: FrekTokens.headerHeight,
            padding: const EdgeInsets.symmetric(horizontal: FrekTokens.space5),
            decoration: const BoxDecoration(border: Border(bottom: _side)),
            child: Row(
              children: [
                Text('Thread', style: FrekType.subtitle.copyWith(fontSize: 14)),
                const SizedBox(width: FrekTokens.space3),
                Text('3 replies', style: FrekType.meta),
                const Spacer(),
                Icon(Icons.more_horiz_rounded, size: 16, color: FrekTokens.textTertiary),
                const SizedBox(width: FrekTokens.space5),
                Icon(Icons.close_rounded, size: 16, color: FrekTokens.textTertiary),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                FrekTokens.space5,
                FrekTokens.space5,
                FrekTokens.space5,
                0,
              ),
              children: [
                // The root never scrolls out of the thread: it is pinned above
                // the replies, separated by a hairline rather than a card.
                _threadRoot(),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: FrekTokens.space4),
                  child: Row(
                    children: [
                      Text('3 REPLIES', style: FrekType.caption.copyWith(fontSize: 10)),
                      const SizedBox(width: FrekTokens.space4),
                      const Expanded(child: Divider(height: 1)),
                    ],
                  ),
                ),
                _threadReply('mira', '09:11', 'Same for me — a modal would have lost my place in the log.'),
                _threadReply('koray', '09:13', 'The pane is 340px, so the channel keeps most of its width.'),
                _threadReply('evren', '09:15', 'And Esc closes the pane before it touches the draft.', self: true),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(FrekTokens.space4),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: FrekTokens.space4,
                vertical: FrekTokens.space3,
              ),
              decoration: BoxDecoration(
                color: FrekTokens.raised,
                borderRadius: BorderRadius.circular(FrekTokens.radiusControl),
                border: Border.all(color: _hair, width: FrekTokens.hairlineWidth),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Reply in thread',
                      style: FrekType.body.copyWith(fontSize: 12.5, color: FrekTokens.textTertiary),
                    ),
                  ),
                  Icon(Icons.send_rounded, size: 15, color: FrekTokens.accent),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _threadRoot() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Avatar(nick: 'ada', size: 28),
        const SizedBox(width: FrekTokens.space4),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'ada',
                    style: FrekType.label.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: _hue('ada'),
                    ),
                  ),
                  const SizedBox(width: FrekTokens.space3),
                  Text('09:04', style: FrekType.timestamp.copyWith(fontSize: 10.5)),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                'threads should feel like a side conversation, not a modal detour',
                style: FrekType.body.copyWith(fontSize: 13),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _threadReply(String nick, String time, String text, {bool self = false}) {
    final colour = self ? FrekTokens.accent : _hue(nick);
    return Padding(
      padding: const EdgeInsets.only(bottom: FrekTokens.space5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Avatar(nick: nick, size: 24, hue: colour),
          const SizedBox(width: FrekTokens.space4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      nick,
                      style: FrekType.label.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: colour,
                      ),
                    ),
                    const SizedBox(width: FrekTokens.space3),
                    Text(time, style: FrekType.timestamp.copyWith(fontSize: 10)),
                  ],
                ),
                const SizedBox(height: 1),
                Text(text, style: FrekType.body.copyWith(fontSize: 12.5)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Palette
// ---------------------------------------------------------------------------

class MockPalette extends StatelessWidget {
  const MockPalette({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 620,
      decoration: BoxDecoration(
        color: FrekTokens.overlay,
        borderRadius: BorderRadius.circular(FrekTokens.radiusPanel),
        border: Border.all(color: _hairStrong, width: FrekTokens.hairlineWidth),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.all(FrekTokens.space4),
            child: Container(
              height: 38,
              padding: const EdgeInsets.symmetric(horizontal: FrekTokens.space4),
              decoration: BoxDecoration(
                color: FrekTokens.raised,
                borderRadius: BorderRadius.circular(FrekTokens.radiusControl),
                border: Border.all(color: FrekTokens.accent.withValues(alpha: 0.5)),
              ),
              child: Row(
                children: [
                  Icon(Icons.search_rounded, size: 17, color: FrekTokens.textSecondary),
                  const SizedBox(width: FrekTokens.space4),
                  Text(
                    'flu',
                    style: FrekType.body.copyWith(fontSize: 14),
                  ),
                  Container(
                    width: 1,
                    height: 16,
                    color: FrekTokens.accent,
                    margin: const EdgeInsets.only(left: 1),
                  ),
                  const Spacer(),
                  const _Kbd('esc'),
                ],
              ),
            ),
          ),
          Container(height: 1, color: _hair),
          _group('CHANNELS'),
          _result(Icons.tag_rounded, '#flutter', 'libera.chat · 812 members', selected: true),
          _result(Icons.tag_rounded, '#flutter-dev', 'libera.chat · 340 members'),
          _result(Icons.tag_rounded, '#flutter-tools', 'libera.chat · 96 members'),
          _group('MESSAGES'),
          _result(Icons.chat_bubble_outline_rounded, 'ada in #dart-lang · 3 days ago',
              'The Flutter team just posted the 2027 roadmap…'),
          _group('COMMANDS'),
          _result(Icons.terminal_rounded, '/flush', 'Clear the local media cache'),
          Container(height: 1, color: _hair),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: FrekTokens.space5,
              vertical: FrekTokens.space3,
            ),
            child: Row(
              children: [
                _hint('↑↓', 'select'),
                const SizedBox(width: FrekTokens.space5),
                _hint('⏎', 'open'),
                const SizedBox(width: FrekTokens.space5),
                _hint('⌘⏎', 'new window'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _group(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        FrekTokens.space5,
        FrekTokens.space4,
        FrekTokens.space5,
        FrekTokens.space2,
      ),
      child: Row(
        children: [Text(title, style: FrekType.caption.copyWith(fontSize: 10.5))],
      ),
    );
  }

  Widget _result(IconData icon, String title, String? subtitle, {bool selected = false}) {
    return Container(
      height: subtitle == null ? 34 : 44,
      margin: const EdgeInsets.symmetric(horizontal: FrekTokens.space3, vertical: 1),
      padding: const EdgeInsets.symmetric(horizontal: FrekTokens.space4),
      decoration: BoxDecoration(
        color: selected ? FrekTokens.selected : Colors.transparent,
        borderRadius: BorderRadius.circular(FrekTokens.radiusControl),
        border: Border.all(
          color: selected ? _hairStrong : Colors.transparent,
          width: FrekTokens.hairlineWidth,
        ),
      ),
      child: Row(
        children: [
          Icon(icon, size: 15, color: selected ? FrekTokens.accent : FrekTokens.textTertiary),
          const SizedBox(width: FrekTokens.space4),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(title, style: FrekType.label.copyWith(fontSize: 13)),
              if (subtitle != null)
                Text(
                  subtitle,
                  style: FrekType.meta.copyWith(fontSize: 11, color: FrekTokens.textTertiary),
                ),
            ],
          ),
          const Spacer(),
          if (selected) const _Kbd('⏎'),
        ],
      ),
    );
  }

  Widget _hint(String key, String label) {
    return Row(
      children: [
        _Kbd(key),
        const SizedBox(width: 5),
        Text(label, style: FrekType.meta.copyWith(fontSize: 10.5)),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Screens
// ---------------------------------------------------------------------------

const _networks = <MockNet>[
  MockNet('L', Color(0xFF5EEAD4)),
  MockNet('F', Color(0xFF7DD3FC), unread: true, mentions: 3),
  MockNet('O', Color(0xFFF0ABFC), unread: true),
  MockNet('Q', Color(0xFFFDBA74), connected: false),
  MockNet('E', Color(0xFF86EFAC)),
];

const _emptyChannels = <MockChannel>[];

const _busyChannels = <MockChannel>[
  MockChannel('frek-irc', selected: true),
  MockChannel('flutter', unread: true, mentions: 2),
  MockChannel('dart-lang', unread: true),
  MockChannel('flutter-dev'),
  MockChannel('tooling'),
  MockChannel('random', hovered: true),
  MockChannel('ops'),
  MockChannel('tk', private: true),
];

const _threads = <MockChannel>[
  MockChannel('Release plan for 0.7', unread: true, mentions: 1),
  MockChannel('macOS title bar', unread: true),
  MockChannel('DCC resume bug'),
];

const _scripts = <MockChannel>[
  MockChannel('frek.mrc'),
  MockChannel('weather.mrc'),
];

const _members = <MockMember>[
  MockMember('ada', role: 'op', account: 'ada'),
  MockMember('grain', role: 'op'),
  MockMember('evren', role: 'op', account: 'evren'),
  MockMember('mira', role: 'voice', account: 'mira'),
  MockMember('koray', role: 'voice'),
  MockMember('jules', away: true),
  MockMember('nadia', account: 'nadia'),
  MockMember('peter'),
  MockMember('rin', away: true),
  MockMember('sam'),
  MockMember('tavi', away: true),
  MockMember('zed'),
];

/// 1 — cold start: no network yet, so the middle pane teaches the next action.
class ColdStartScreen extends StatelessWidget {
  const ColdStartScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return MockScene(
      child: Row(
        children: [
          MockRail(networks: const [MockNet('L', Color(0xFF5EEAD4))], selected: 0),
          const MockChannelColumn(
            network: 'Libera.Chat',
            hue: Color(0xFF5EEAD4),
            channels: _emptyChannels,
            threads: _emptyChannels,
            scripts: _scripts,
            search: 'Search channels…',
          ),
          Expanded(
            child: Column(
              children: [
                Container(
                  height: FrekTokens.headerHeight,
                  decoration: const BoxDecoration(
                    color: FrekTokens.raised,
                    border: Border(bottom: _side),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: FrekTokens.space5),
                  child: Row(
                    children: [
                      Text('Libera.Chat', style: FrekType.subtitle),
                      const SizedBox(width: FrekTokens.space5),
                      Container(width: 1, height: 16, color: _hairStrong),
                      const SizedBox(width: FrekTokens.space5),
                      Text(
                        'connected · signed in as evren',
                        style: FrekType.meta.copyWith(fontSize: 11.5, color: FrekTokens.textSecondary),
                      ),
                      const Spacer(),
                      _ghostButton(Icons.add_rounded, 'New channel'),
                    ],
                  ),
                ),
                const Expanded(child: _EmptyState()),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _ghostButton(IconData icon, String label) {
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: FrekTokens.space4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(FrekTokens.radiusControl),
        border: Border.all(color: _hairStrong, width: FrekTokens.hairlineWidth),
      ),
      child: Row(
        children: [
          Icon(icon, size: 14, color: FrekTokens.textSecondary),
          const SizedBox(width: FrekTokens.space3),
          Text(label, style: FrekType.label.copyWith(fontSize: 12, color: FrekTokens.textSecondary)),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: FrekTokens.raised,
                borderRadius: BorderRadius.circular(FrekTokens.radiusPanel),
                border: Border.all(color: _hairStrong, width: FrekTokens.hairlineWidth),
              ),
              child: Icon(Icons.tag_rounded, size: 20, color: FrekTokens.textSecondary),
            ),
            const SizedBox(height: FrekTokens.space6),
            Text('Nothing open yet', style: FrekType.title.copyWith(fontSize: 20)),
            const SizedBox(height: FrekTokens.space3),
            Text(
              'Join #frek-irc to meet the people building this client, or open the '
              'palette with ⌘K to jump anywhere.',
              style: FrekType.body.copyWith(color: FrekTokens.textSecondary),
            ),
            const SizedBox(height: FrekTokens.space6),
            Row(
              children: [
                Container(
                  height: 30,
                  padding: const EdgeInsets.symmetric(horizontal: FrekTokens.space5),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: FrekTokens.accent,
                    borderRadius: BorderRadius.circular(FrekTokens.radiusControl),
                  ),
                  child: Text(
                    'Join #frek-irc',
                    style: FrekType.label.copyWith(
                      fontSize: 12.5,
                      color: FrekTokens.accentInk,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: FrekTokens.space4),
                Container(
                  height: 30,
                  padding: const EdgeInsets.symmetric(horizontal: FrekTokens.space5),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(FrekTokens.radiusControl),
                    border: Border.all(color: _hairStrong, width: FrekTokens.hairlineWidth),
                  ),
                  child: Text(
                    'Browse channels',
                    style: FrekType.label.copyWith(fontSize: 12.5, color: FrekTokens.textSecondary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: FrekTokens.space7),
            Divider(color: _hair, height: 1),
            const SizedBox(height: FrekTokens.space5),
            _tip('⌘K', 'jump to any channel, thread or message'),
            const SizedBox(height: FrekTokens.space3),
            _tip('⌥⇧↓', 'next unread'),
            const SizedBox(height: FrekTokens.space3),
            _tip('⌘⇧S', 'open the script editor'),
          ],
        ),
      ),
    );
  }

  Widget _tip(String key, String label) {
    return Row(
      children: [
        SizedBox(
          width: 64,
          child: Align(alignment: Alignment.centerLeft, child: _Kbd(key)),
        ),
        const SizedBox(width: FrekTokens.space4),
        Text(label, style: FrekType.meta.copyWith(fontSize: 11.5, color: FrekTokens.textSecondary)),
      ],
    );
  }
}

/// 2 — a busy channel: grouping, a reply, the unread boundary and the hover
/// toolbar on the last message.
class BusyChannelScreen extends StatelessWidget {
  const BusyChannelScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return MockScene(
      child: Row(
        children: [
          const MockRail(networks: _networks, selected: 0),
          const MockChannelColumn(
            network: 'Libera.Chat',
            hue: Color(0xFF5EEAD4),
            channels: _busyChannels,
            threads: _threads,
            scripts: _scripts,
          ),
          MockMessageView(
            channel: 'frek-irc',
            topic: 'Building the 2027 IRC client — be kind, no slop',
            members: 812,
            children: const [
              MockDayDivider('Today'),
              MockEventLine('grain joined #frek-irc', time: '09:02'),
              MockMessageRow(MockMessage(
                nick: 'ada',
                time: '09:04',
                lines: ['morning. the phase 6 PR is green on all three runners'],
              )),
              MockMessageRow(MockMessage(
                nick: 'ada',
                time: '09:04',
                grouped: true,
                lines: ['windows found two real bugs, which is the whole reason we added it'],
              )),
              MockMessageRow(MockMessage(
                nick: 'koray',
                time: '09:06',
                lines: ['the DCC file lock? that one would have bitten us on a real machine'],
              )),
              MockUnreadBoundary(),
              MockMessageRow(MockMessage(
                nick: 'mira',
                time: '09:11',
                replyTo: 'ada: the phase 6 PR is green on all three runners',
                lines: ['nice. did the linux job need anything beyond gtk and libsecret?'],
              )),
              MockMessageRow(MockMessage(
                nick: 'ada',
                time: '09:12',
                grouped: true,
                lines: ['just libjsoncpp and liblzma on top of the standard desktop toolchain'],
              )),
              MockMessageRow(MockMessage(
                nick: 'evren',
                time: '09:14',
                self: true,
                lines: ['and the release now ships a .deb, a tarball and a zip'],
              )),
              MockMessageRow(MockMessage(
                nick: 'jules',
                time: '09:16',
                lines: [
                  'one thing before we start on the redesign: keep the log dense.',
                  'the 13.5/1.5 body reads well at a thousand lines, anything airier loses the thread of a conversation.',
                ],
              )),
              MockMessageRow(MockMessage(
                nick: 'grain',
                time: '09:17',
                hovered: true,
                lines: ['agreed — and tabular timestamps, otherwise the gutter shimmers'],
              )),
            ],
          ),
        ],
      ),
    );
  }
}

/// 3 — members grouped by prefix, with a thread open beside the log.
class ThreadAndMembersScreen extends StatelessWidget {
  const ThreadAndMembersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return MockScene(
      width: 1320,
      height: 820,
      child: Row(
        children: [
          const MockRail(networks: _networks, selected: 0),
          const MockChannelColumn(
            network: 'Libera.Chat',
            hue: Color(0xFF5EEAD4),
            channels: _busyChannels,
            threads: _threads,
            scripts: _scripts,
          ),
          MockMessageView(
            channel: 'frek-irc',
            topic: 'Building the 2027 IRC client — be kind, no slop',
            members: 812,
            showThreadPane: true,
            children: const [
              MockDayDivider('Today'),
              MockMessageRow(MockMessage(
                nick: 'ada',
                time: '09:04',
                lines: ['threads should feel like a side conversation, not a modal detour'],
              )),
              MockMessageRow(MockMessage(
                nick: 'mira',
                time: '09:11',
                lines: ['so the pane stays open while you keep reading the channel?'],
              )),
              MockMessageRow(MockMessage(
                nick: 'koray',
                time: '09:13',
                lines: ['yes — and the root never scrolls away from you'],
              )),
              MockMessageRow(MockMessage(
                nick: 'evren',
                time: '09:14',
                self: true,
                lines: ['that is what phase 4 already does, the redesign just makes it quieter'],
              )),
            ],
          ),
          MockMemberList(members: _members),
        ],
      ),
    );
  }
}

/// 4 — the ⌘K palette over a dimmed workspace.
class PaletteScreen extends StatelessWidget {
  const PaletteScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return MockScene(
      child: Stack(
        children: [
          const Row(
            children: [
              MockRail(networks: _networks, selected: 0),
              MockChannelColumn(
                network: 'Libera.Chat',
                hue: Color(0xFF5EEAD4),
                channels: _busyChannels,
                threads: _threads,
                scripts: _scripts,
              ),
              MockMessageView(
                channel: 'frek-irc',
                topic: 'Building the 2027 IRC client — be kind, no slop',
                members: 812,
                children: [
                  MockDayDivider('Today'),
                  MockMessageRow(MockMessage(
                    nick: 'ada',
                    time: '09:04',
                    lines: ['morning. the phase 6 PR is green on all three runners'],
                  )),
                ],
              ),
            ],
          ),
          Positioned.fill(
            child: Container(color: const Color(0xB306080A)),
          ),
          Align(
            alignment: const Alignment(0, -0.35),
            child: const MockPalette(),
          ),
        ],
      ),
    );
  }
}

/// 5 — 390 dp: the compact layout, drawer closed, one reply strip open.
class CompactScreen extends StatelessWidget {
  const CompactScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return MockScene(
      width: 390,
      height: 844,
      child: Column(
        children: [
          Container(
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: FrekTokens.space4),
            decoration: const BoxDecoration(
              color: FrekTokens.raised,
              border: Border(bottom: _side),
            ),
            child: Row(
              children: [
                Icon(Icons.menu_rounded, size: 20, color: FrekTokens.textSecondary),
                const SizedBox(width: FrekTokens.space4),
                Icon(Icons.tag_rounded, size: 15, color: FrekTokens.textTertiary),
                const SizedBox(width: FrekTokens.space3),
                Text('frek-irc', style: FrekType.subtitle.copyWith(fontSize: 14.5)),
                const Spacer(),
                Icon(Icons.people_outline_rounded, size: 18, color: FrekTokens.textSecondary),
                const SizedBox(width: FrekTokens.space5),
                Icon(Icons.search_rounded, size: 18, color: FrekTokens.textSecondary),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(top: FrekTokens.space4, bottom: FrekTokens.space4),
              children: const [
                MockDayDivider('Today'),
                MockMessageRow(MockMessage(
                  nick: 'ada',
                  time: '09:04',
                  lines: ['morning. the phase 6 PR is green on all three runners'],
                )),
                MockMessageRow(MockMessage(
                  nick: 'mira',
                  time: '09:11',
                  replyTo: 'ada: the phase 6 PR is green on all three runners',
                  lines: ['nice. did the linux job need anything beyond gtk and libsecret?'],
                )),
                MockUnreadBoundary(),
                MockMessageRow(MockMessage(
                  nick: 'jules',
                  time: '09:16',
                  lines: ['keep the log dense — anything airier loses the thread of a conversation'],
                )),
                MockMessageRow(MockMessage(
                  nick: 'ada',
                  time: '09:17',
                  grouped: true,
                  lines: ['and the drawer keeps the unread badges visible when it is closed'],
                )),
                MockMessageRow(MockMessage(
                  nick: 'mira',
                  time: '09:18',
                  lines: ['the composer grows to four lines, then scrolls'],
                )),
                MockMessageRow(MockMessage(
                  nick: 'evren',
                  time: '09:18',
                  self: true,
                  lines: ['the compact layout keeps the reply strip pinned above the composer'],
                )),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.fromLTRB(
              FrekTokens.space4,
              0,
              FrekTokens.space4,
              FrekTokens.space2,
            ),
            padding: const EdgeInsets.fromLTRB(
              FrekTokens.space4,
              FrekTokens.space3,
              FrekTokens.space3,
              FrekTokens.space3,
            ),
            decoration: BoxDecoration(
              color: FrekTokens.raised,
              borderRadius: BorderRadius.circular(FrekTokens.radiusControl),
              border: Border.all(color: _hair, width: FrekTokens.hairlineWidth),
            ),
            child: Row(
              children: [
                Container(
                  width: 2,
                  height: 26,
                  decoration: BoxDecoration(
                    color: FrekTokens.accent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: FrekTokens.space4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            'Replying to ada',
                            style: FrekType.meta.copyWith(
                              fontSize: 10.5,
                              color: FrekTokens.accent,
                            ),
                          ),
                          const Spacer(),
                          Icon(Icons.close_rounded, size: 13, color: FrekTokens.textTertiary),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'the phase 6 PR is green on all three runners',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: FrekType.meta.copyWith(fontSize: 11, color: FrekTokens.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.fromLTRB(
              FrekTokens.space4,
              0,
              FrekTokens.space4,
              FrekTokens.space4,
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: FrekTokens.space4,
              vertical: FrekTokens.space3,
            ),
            decoration: BoxDecoration(
              color: FrekTokens.raised,
              borderRadius: BorderRadius.circular(FrekTokens.radiusPanel),
              border: Border.all(color: _hair, width: FrekTokens.hairlineWidth),
            ),
            child: Row(
              children: [
                Icon(Icons.add_circle_outline_rounded, size: 18, color: FrekTokens.textSecondary),
                const SizedBox(width: FrekTokens.space4),
                Expanded(
                  child: Text(
                    'Message #frek-irc',
                    style: FrekType.body.copyWith(
                      fontSize: 13.5,
                      color: FrekTokens.textTertiary,
                    ),
                  ),
                ),
                Icon(Icons.send_rounded, size: 16, color: FrekTokens.accent),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
