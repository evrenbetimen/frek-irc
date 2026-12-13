import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frek_irc/data/models.dart';
import 'package:frek_irc/irc/events.dart';
import 'package:frek_irc/state/app_controller.dart';
import 'package:frek_irc/ui/composer.dart';
import 'package:frek_irc/ui/message_list.dart';
import 'package:frek_irc/ui/network_editor.dart';
import 'package:frek_irc/ui/nick_list.dart';
import 'package:frek_irc/ui/script_window_view.dart';
import 'package:frek_irc/ui/thread_pane.dart';
import 'package:frek_irc/ui/theme.dart';

class ChatView extends ConsumerWidget {
  const ChatView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final network = state.selectedNetwork;
    final target = state.selectedTarget;

    if (network == null || target == null) {
      return const _EmptyWorkspace();
    }

    final myNick =
        network.currentNick.isEmpty ? network.record.nick : network.currentNick;
    final thread = state.thread;
    final scriptWindow = target.name.startsWith('@')
        ? ref.read(appControllerProvider.notifier).scriptWindowNamed(target.name)
        : null;
    if (scriptWindow != null) {
      return ScriptWindowView(window: scriptWindow);
    }

    return LayoutBuilder(builder: (context, constraints) {
      final compact = constraints.maxWidth <= 760;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ChatHeader(
            network: network,
            target: target,
            state: state,
            compact: compact,
          ),
          if (!network.isConnected) _ConnectionBanner(network: network),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Column(
                    children: [
                      Expanded(
                        child: MessageList(
                          network: network,
                          target: target,
                          myNick: myNick,
                          compact: compact,
                          focusMessageId: state.focusedMessageId,
                        ),
                      ),
                      SafeArea(
                        top: false,
                        child: Composer(
                          key: ValueKey('composer-${network.record.id}-${target.key}'),
                          network: network,
                          target: target,
                          compact: compact,
                        ),
                      ),
                    ],
                  ),
                ),
                if (thread != null &&
                    thread.networkId == network.record.id &&
                    thread.target.toLowerCase() == target.name.toLowerCase() &&
                    !compact) ...[
                  const VerticalDivider(width: 1),
                  ThreadPane(thread: thread),
                ] else if (state.nickListVisible &&
                    target.isChannel &&
                    !compact &&
                    // A member list squeezed into a narrow pane is worse than no
                    // member list: below this width the log gets the space, and
                    // the header's member chip still opens it from the sheet.
                    constraints.maxWidth > 780) ...[
                  const VerticalDivider(width: 1),
                  NickList(network: network, target: target, myNick: myNick),
                ],
              ],
            ),
          ),
        ],
      );
    });
  }
}

class _ChatHeader extends ConsumerWidget {
  const _ChatHeader({
    required this.network,
    required this.target,
    required this.state,
    this.compact = false,
  });

  final NetworkView network;
  final TargetView target;
  final AppSnapshot state;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(appControllerProvider.notifier);
    final memberCount = target.members.length;
    return LayoutBuilder(builder: (context, constraints) {
      final tight = constraints.maxWidth < 560;
      return _header(context, controller, memberCount, tight);
    });
  }

  Widget _header(
    BuildContext context,
    AppController controller,
    int memberCount,
    bool tight,
  ) {
    return Container(
      height: compact ? 52 : FrekTokens.headerHeight,
      padding: EdgeInsets.fromLTRB(compact ? FrekTokens.space2 : FrekTokens.space5, 0, FrekTokens.space4, 0),
      decoration: const BoxDecoration(
        color: FrekTokens.raised,
        border: Border(
          bottom: BorderSide(color: FrekTokens.hairline, width: FrekTokens.hairlineWidth),
        ),
      ),
      child: Row(
        children: [
          if (compact)
            IconButton(
              tooltip: 'Channels',
              onPressed: () => Scaffold.of(context).openDrawer(),
              icon: const Icon(Icons.menu_rounded, size: 18),
              color: FrekTokens.textSecondary,
              visualDensity: VisualDensity.compact,
            ),
          if (target.isChannel)
            Padding(
              padding: const EdgeInsets.only(right: FrekTokens.space3),
              child: Icon(
                Icons.tag_rounded,
                size: 17,
                color: target.joined ? FrekTokens.textTertiary : FrekTokens.textTertiary,
              ),
            ),
          Flexible(
            child: Text(
              target.isChannel ? target.name.replaceFirst('#', '') : target.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: FrekType.subtitle,
            ),
          ),
          if (!target.isChannel)
            Padding(
              padding: const EdgeInsets.only(left: FrekTokens.space4),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(FrekTokens.radiusBadge),
                  border: Border.all(
                    color: FrekTokens.hairlineStrong,
                    width: FrekTokens.hairlineWidth,
                  ),
                ),
                child: Text('direct', style: FrekType.meta.copyWith(fontSize: 10)),
              ),
            ),
          if (target.isChannel && !target.joined)
            Padding(
              padding: const EdgeInsets.only(left: FrekTokens.space4),
              child: Text(
                'not joined',
                style: FrekType.meta.copyWith(fontSize: 10.5, color: FrekTokens.mention),
              ),
            ),
          // The topic sits inline behind a hairline, the way a channel's purpose
          // should be readable at a glance rather than on a second row.
          if (target.isChannel && !compact && !tight) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: FrekTokens.space5),
              child: Container(width: 1, height: 16, color: FrekTokens.hairlineStrong),
            ),
            Flexible(
              flex: 3,
              child: Text(
                target.topic.isEmpty
                    ? (network.isConnected ? 'No topic set' : 'Waiting for connection…')
                    : target.topic,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: FrekType.body.copyWith(
                  fontSize: 12.5,
                  color: target.topic.isEmpty
                      ? FrekTokens.textTertiary
                      : FrekTokens.textSecondary,
                ),
              ),
            ),
            if (target.topicSetBy != null && target.topic.isNotEmpty)
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.only(left: FrekTokens.space4),
                  child: Text(
                    'set by ${target.topicSetBy}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: FrekType.meta.copyWith(fontSize: 10),
                  ),
                ),
              ),
          ],
          const Spacer(),
          if (target.typing.isNotEmpty) _TypingHint(nicks: target.typing),
          if (target.isChannel && compact)
            _HeaderAction(
              icon: Icons.people_outline_rounded,
              tooltip: 'Members',
              onTap: () => showModalBottomSheet<void>(
                context: context,
                backgroundColor: FrekTokens.panel,
                isScrollControlled: true,
                builder: (context) => DraggableScrollableSheet(
                  expand: false,
                  initialChildSize: 0.6,
                  builder: (context, scrollController) => SingleChildScrollView(
                    controller: scrollController,
                    child: SizedBox(
                      height: MediaQuery.of(context).size.height * 0.55,
                      child: NickList(
                        network: network,
                        target: target,
                        myNick: network.currentNick.isEmpty
                            ? network.record.nick
                            : network.currentNick,
                      ),
                    ),
                  ),
                ),
              ),
            )
          else if (target.isChannel && !tight)
            _HeaderChip(
              icon: Icons.people_outline_rounded,
              label: '$memberCount',
              tooltip: 'Members',
              onTap: controller.toggleNickList,
            ),
          _HeaderAction(
            icon: Icons.search_rounded,
            tooltip: 'Search archive (⌘K)',
            onTap: controller.openPalette,
          ),
          _TargetMenu(network: network, target: target),
        ],
      ),
    );
  }
}

class _TypingHint extends StatelessWidget {
  const _TypingHint({required this.nicks});

  final List<String> nicks;

  @override
  Widget build(BuildContext context) {
    final label = nicks.length == 1
        ? '${nicks.first} is typing'
        : '${nicks.length} people are typing';
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: Row(
        children: [
          const _TypingDots(),
          const SizedBox(width: 6),
          Text(label, style: FrekText.faint.copyWith(color: FrekColors.accent)),
        ],
      ),
    );
  }
}

class _TypingDots extends StatefulWidget {
  const _TypingDots();

  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reduce Motion: a pulsing "typing" indicator is decoration, so show it
    // still rather than pulsing at a slower rate.
    if (FrekMotion.reduced(context)) {
      _controller.stop();
      _controller.value = 0.5;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final phase = (_controller.value * 3).floor();
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Container(
                width: 3,
                height: 3,
                margin: const EdgeInsets.symmetric(horizontal: 1),
                decoration: BoxDecoration(
                  color: FrekColors.accent.withValues(alpha: i == phase ? 1 : 0.3),
                  shape: BoxShape.circle,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _HeaderChip extends StatelessWidget {
  const _HeaderChip({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
          child: Row(
            children: [
              Icon(icon, size: 13, color: FrekColors.textTertiary),
              const SizedBox(width: 4),
              Text(label, style: FrekText.faint.copyWith(fontSize: 11)),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeaderAction extends StatelessWidget {
  const _HeaderAction({required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: InkResponse(
          onTap: onTap,
          radius: 16,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(icon, size: 15, color: FrekColors.textTertiary),
          ),
        ),
      ),
    );
  }
}

class _TargetMenu extends ConsumerWidget {
  const _TargetMenu({required this.network, required this.target});

  final NetworkView network;
  final TargetView target;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(appControllerProvider.notifier);
    return PopupMenuButton<String>(
      tooltip: 'Channel options',
      padding: EdgeInsets.zero,
      iconSize: 15,
      icon: const Icon(Icons.more_horiz_rounded, size: 15, color: FrekColors.textTertiary),
      onSelected: (value) async {
        switch (value) {
          case 'part':
            await controller.sendMessage('/part ${target.name}');
          case 'clear':
            controller.clearTarget();
          case 'close':
            controller.closeTarget();
          case 'rejoin':
            await controller.sendMessage('/hop');
          case 'addchannel':
            await showDialog<void>(
              context: context,
              builder: (context) => AddChannelDialog(networkId: network.record.id),
            );
        }
      },
      itemBuilder: (context) => [
        const PopupMenuItem(value: 'addchannel', child: Text('Add channel…')),
        if (target.isChannel) const PopupMenuItem(value: 'rejoin', child: Text('Rejoin (hop)')),
        if (target.isChannel) const PopupMenuItem(value: 'part', child: Text('Part channel')),
        const PopupMenuItem(value: 'clear', child: Text('Clear view')),
        const PopupMenuItem(value: 'close', child: Text('Close window')),
      ],
    );
  }
}

class _ConnectionBanner extends StatelessWidget {
  const _ConnectionBanner({required this.network});

  final NetworkView network;

  @override
  Widget build(BuildContext context) {
    final retry = network.retryIn;
    final label = switch (network.phase) {
      ConnectionPhase.reconnecting => retry == null
          ? 'Reconnecting…'
          : 'Reconnecting in ${retry.inSeconds}s',
      ConnectionPhase.connecting => 'Opening a secure connection…',
      ConnectionPhase.registering => 'Registering…',
      ConnectionPhase.authenticating => 'Authenticating…',
      ConnectionPhase.disconnected => 'Disconnected',
      ConnectionPhase.failed => 'Connection failed',
      _ => 'Not connected',
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
      color: FrekColors.mention.withValues(alpha: 0.08),
      child: Row(
        children: [
          const SizedBox(
            width: 10,
            height: 10,
            child: CircularProgressIndicator(strokeWidth: 1.4, color: FrekColors.mention),
          ),
          const SizedBox(width: 10),
          Text(label, style: FrekText.faint.copyWith(color: FrekColors.mention, fontSize: 11.5)),
          if (network.error != null) ...[
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                network.error!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: FrekText.faint.copyWith(fontSize: 11),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _EmptyWorkspace extends StatelessWidget {
  const _EmptyWorkspace();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: FrekColors.background,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: FrekColors.surfaceHigh,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: FrekColors.borderStrong),
              ),
              child: const Icon(Icons.forum_outlined, color: FrekColors.accent, size: 24),
            ),
            const SizedBox(height: 16),
            const Text(
              'Pick a channel to start reading',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              'Press ⌘K to jump anywhere in your archive.',
              style: FrekText.faint,
            ),
          ],
        ),
      ),
    );
  }
}
