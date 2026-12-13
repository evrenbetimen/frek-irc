import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frek_irc/data/models.dart';
import 'package:frek_irc/state/app_controller.dart';
import 'package:frek_irc/ui/design/tokens.dart';
import 'package:frek_irc/ui/network_editor.dart';
import 'package:frek_irc/ui/preferences_page.dart';

/// The far-left rail: one tile per network, then the affordances that belong to
/// the app rather than to a network. Selecting a tile is what makes a network
/// "the workspace" the channel column shows.
class NetworkRail extends ConsumerWidget {
  const NetworkRail({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    final activeId = state.selection?.networkId;

    return Container(
      width: FrekTokens.railWidth,
      decoration: const BoxDecoration(
        color: FrekTokens.rail,
        border: Border(
          right: BorderSide(color: FrekTokens.hairline, width: FrekTokens.hairlineWidth),
        ),
      ),
      child: Column(
        children: [
          SizedBox(
            // The macOS traffic lights live in this corner of a title-less window.
            height: 38,
            child: Center(
              child: Text(
                'F',
                style: FrekType.heading.copyWith(
                  fontSize: 17,
                  height: 1,
                  color: FrekTokens.accent,
                  letterSpacing: -0.3,
                ),
              ),
            ),
          ),
          Container(width: 28, height: 1, color: FrekTokens.hairline),
          const SizedBox(height: FrekTokens.space5),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                for (final network in state.networks)
                  _RailTile(
                    network: network,
                    selected: network.record.id == activeId,
                    onTap: () => _selectNetwork(controller, state, network),
                  ),
              ],
            ),
          ),
          _railAction(
            context: context,
            icon: Icons.add_rounded,
            tooltip: 'Add network',
            onTap: () => showNetworkEditor(context, ref),
          ),
          const SizedBox(height: FrekTokens.space2),
          _railAction(
            context: context,
            icon: Icons.settings_outlined,
            tooltip: 'Preferences',
            onTap: () => showPreferencesDialog(context, ref),
          ),
          const SizedBox(height: FrekTokens.space5),
        ],
      ),
    );
  }

  /// Opening a network means opening something in it: the channel you were last
  /// on, or the first one that exists.
  void _selectNetwork(AppController controller, AppSnapshot state, NetworkView network) {
    if (network.record.id == state.selection?.networkId) return;
    final targets = network.targets;
    if (targets.isEmpty) return;
    // Land where the attention is: the first channel with an unread mention,
    // else the first with unread messages, else the first channel.
    final target = targets.firstWhere(
      (target) => target.mentions > 0,
      orElse: () => targets.firstWhere(
        (target) => target.unread > 0,
        orElse: () => targets.first,
      ),
    );
    controller.select(network.record.id, target.name);
  }

  Widget _railAction({
    required BuildContext context,
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 0),
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(FrekTokens.radiusPanel),
          child: Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: FrekTokens.raised,
              borderRadius: BorderRadius.circular(FrekTokens.radiusPanel),
              border: Border.all(
                color: FrekTokens.hairline,
                width: FrekTokens.hairlineWidth,
              ),
            ),
            child: Icon(icon, size: 18, color: FrekTokens.textSecondary),
          ),
        ),
      ),
    );
  }
}

class _RailTile extends StatelessWidget {
  const _RailTile({
    required this.network,
    required this.selected,
    required this.onTap,
  });

  final NetworkView network;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hue = networkHue(network.record.name);
    final connected = network.isConnected;
    final mentions = network.mentionTotal;
    final unread = network.unreadTotal > 0;

    return SizedBox(
      width: FrekTokens.railWidth,
      height: 44,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (selected)
            Positioned(
              left: 0,
              top: 11,
              child: Container(
                width: 3,
                height: 22,
                decoration: const BoxDecoration(
                  color: FrekTokens.text,
                  borderRadius: BorderRadius.horizontal(right: Radius.circular(2)),
                ),
              ),
            ),
          Center(
            child: Tooltip(
              message: network.record.name,
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(FrekTokens.radiusPanel),
                child: Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Color.alphaBlend(
                      hue.withValues(alpha: selected ? 0.22 : 0.13),
                      FrekTokens.raised,
                    ),
                    borderRadius: BorderRadius.circular(FrekTokens.radiusPanel),
                    border: Border.all(
                      color: selected ? hue.withValues(alpha: 0.55) : FrekTokens.hairline,
                      width: FrekTokens.hairlineWidth,
                    ),
                  ),
                  child: Text(
                    _initial(network.record.name),
                    style: FrekType.subtitle.copyWith(
                      color: hue,
                      height: 1,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (unread && mentions == 0)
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
          if (mentions > 0)
            Positioned(
              left: 4,
              bottom: 4,
              child: _RailBadge(count: mentions),
            ),
          if (!connected)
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

  static String _initial(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return '?';
    final first = trimmed.characters.first.toUpperCase();
    return first;
  }
}

class _RailBadge extends StatelessWidget {
  const _RailBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 16),
      height: 16,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: FrekTokens.mention,
        borderRadius: BorderRadius.circular(FrekTokens.radiusPill),
        border: Border.all(color: FrekTokens.rail, width: 2),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: FrekType.badge.copyWith(color: const Color(0xFF241703), fontSize: 10.5),
      ),
    );
  }
}
