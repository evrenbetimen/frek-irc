import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frek_irc/data/models.dart';
import 'package:frek_irc/irc/events.dart';
import 'package:frek_irc/app_info.dart';
import 'package:frek_irc/script/msl_gui.dart';
import 'package:frek_irc/state/app_controller.dart';
import 'package:frek_irc/ui/about_dialog.dart';
import 'package:frek_irc/ui/network_editor.dart';
import 'package:frek_irc/ui/preferences_page.dart';
import 'package:frek_irc/ui/transfers_page.dart';
import 'package:frek_irc/ui/theme.dart';

class Sidebar extends ConsumerStatefulWidget {
  const Sidebar({super.key, this.embedded = false});

  /// In the compact drawer the rail is beside the column, so the column must
  /// not draw its own width or its own left border.
  final bool embedded;

  @override
  ConsumerState<Sidebar> createState() => _SidebarState();
}

class _SidebarState extends ConsumerState<Sidebar> {
  final TextEditingController _filter = TextEditingController();
  bool _channelsOpen = true;
  bool _scriptsOpen = true;

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final network = state.selectedNetwork ??
        (state.networks.isNotEmpty ? state.networks.first : null);
    final query = _filter.text.trim().toLowerCase();
    final targets = network == null
        ? const <TargetView>[]
        : network.targets
            .where((target) => query.isEmpty || target.name.toLowerCase().contains(query))
            .toList();
    final scripts =
        state.scriptWindows.where((window) => !window.hidden).toList(growable: false);

    return Container(
      width: widget.embedded ? null : FrekTokens.channelColumnWidth,
      decoration: BoxDecoration(
        color: FrekTokens.panel,
        border: widget.embedded
            ? null
            : const Border(
                right: BorderSide(color: FrekTokens.hairline, width: FrekTokens.hairlineWidth),
              ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _WorkspaceHeader(network: network),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              FrekTokens.space4,
              0,
              FrekTokens.space4,
              FrekTokens.space3,
            ),
            child: _filterField(),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: FrekTokens.space6),
              children: [
                _sectionHeader(
                  'CHANNELS',
                  count: targets.length,
                  open: _channelsOpen,
                  onTap: () => setState(() => _channelsOpen = !_channelsOpen),
                ),
                if (_channelsOpen)
                  if (targets.isEmpty)
                    _emptyHint(query.isEmpty
                        ? (network == null
                            ? 'Add a network to begin'
                            : 'Press ⌘K to join a channel')
                        : 'No channel matches “${_filter.text.trim()}”')
                  else
                    for (final target in targets)
                      _TargetRow(
                        network: network!,
                        target: target,
                        selected: state.selection != null &&
                            state.selection!.networkId == network.record.id &&
                            state.selection!.target.toLowerCase() == target.key,
                      ),
                if (scripts.isNotEmpty) ...[
                  const SizedBox(height: FrekTokens.space5),
                  _sectionHeader(
                    'SCRIPT WINDOWS',
                    count: scripts.length,
                    open: _scriptsOpen,
                    onTap: () => setState(() => _scriptsOpen = !_scriptsOpen),
                  ),
                  if (_scriptsOpen) _ScriptWindowSection(state: state),
                ],
              ],
            ),
          ),
          Container(height: 1, color: FrekTokens.hairline),
          _SidebarFooter(state: state),
        ],
      ),
    );
  }

  Widget _filterField() {
    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: FrekTokens.space4),
      decoration: BoxDecoration(
        color: FrekTokens.raised,
        borderRadius: BorderRadius.circular(FrekTokens.radiusControl),
        border: Border.all(color: FrekTokens.hairline, width: FrekTokens.hairlineWidth),
      ),
      child: Row(
        children: [
          const Icon(Icons.search_rounded, size: 15, color: FrekTokens.textTertiary),
          const SizedBox(width: FrekTokens.space3),
          Expanded(
            child: TextField(
              controller: _filter,
              onChanged: (_) => setState(() {}),
              cursorColor: FrekTokens.accent,
              style: FrekType.meta.copyWith(fontSize: 12, color: FrekTokens.text),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
                hintText: 'Search or jump to…',
                hintStyle: FrekType.meta.copyWith(fontSize: 12, color: FrekTokens.textTertiary),
              ),
            ),
          ),
          if (_filter.text.isNotEmpty)
            GestureDetector(
              onTap: () => setState(_filter.clear),
              child: const Icon(Icons.close_rounded, size: 13, color: FrekTokens.textTertiary),
            )
          else
            _KeyChip('⌘K', onTap: () => ref.read(appControllerProvider.notifier).togglePalette()),
        ],
      ),
    );
  }

  Widget _sectionHeader(
    String title, {
    required int count,
    required bool open,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          FrekTokens.space4,
          FrekTokens.space4,
          FrekTokens.space4,
          FrekTokens.space1,
        ),
        child: Row(
          children: [
            AnimatedRotation(
              turns: open ? 0 : -0.25,
              duration: FrekTokens.fast,
              curve: FrekTokens.curve,
              child: const Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 14,
                color: FrekTokens.textTertiary,
              ),
            ),
            const SizedBox(width: FrekTokens.space1),
            Text(title, style: FrekType.caption),
            const SizedBox(width: FrekTokens.space2),
            Text(
              '$count',
              style: FrekType.meta.copyWith(fontSize: 10.5, color: FrekTokens.textTertiary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyHint(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        FrekTokens.space6 + FrekTokens.space2,
        FrekTokens.space1,
        FrekTokens.space4,
        FrekTokens.space2,
      ),
      child: Text(
        text,
        style: FrekType.meta.copyWith(fontSize: 11, color: FrekTokens.textTertiary),
      ),
    );
  }
}

/// The workspace header: which network this column belongs to, how it is doing,
/// and the menu for the network itself.
class _WorkspaceHeader extends ConsumerWidget {
  const _WorkspaceHeader({required this.network});

  final NetworkView? network;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colour = network == null ? FrekTokens.idle : _phaseColor(network!.phase);
    final label = network == null
        ? 'Frek IRC'
        : (network!.networkName?.isNotEmpty == true
            ? network!.networkName!
            : network!.record.name);

    return SizedBox(
      height: FrekTokens.headerHeight,
      child: Padding(
        padding: const EdgeInsets.only(left: FrekTokens.space5, right: FrekTokens.space3),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: colour,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: FrekTokens.space4),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: FrekType.subtitle.copyWith(fontSize: 14.5),
              ),
            ),
            if (network != null) _NetworkMenu(network: network!),
          ],
        ),
      ),
    );
  }
}

Color _phaseColor(ConnectionPhase phase) {
  switch (phase) {
    case ConnectionPhase.connected:
      return FrekTokens.online;
    case ConnectionPhase.connecting:
    case ConnectionPhase.registering:
    case ConnectionPhase.authenticating:
    case ConnectionPhase.reconnecting:
      return FrekTokens.mention;
    case ConnectionPhase.failed:
      return FrekTokens.danger;
    case ConnectionPhase.idle:
    case ConnectionPhase.disconnected:
      return FrekTokens.idle;
  }
}

class _KeyChip extends StatelessWidget {
  const _KeyChip(this.label, {this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: FrekTokens.panel,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: FrekTokens.hairlineStrong,
          width: FrekTokens.hairlineWidth,
        ),
      ),
      child: Text(
        label,
        style: FrekType.meta.copyWith(
          fontSize: 10,
          height: 1.2,
          color: FrekTokens.textSecondary,
        ),
      ),
    );
    if (onTap == null) return chip;
    return GestureDetector(onTap: onTap, child: chip);
  }
}

/// The custom windows scripts opened with `/window`, kept apart from channels so
/// they never look like something you can part.
class _ScriptWindowSection extends ConsumerWidget {
  const _ScriptWindowSection({required this.state});

  final AppSnapshot state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(appControllerProvider.notifier);
    final windows = state.scriptWindows.where((window) => !window.hidden).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 10, 6),
          child: Row(
            children: [
              const Icon(Icons.widgets_outlined, size: 11, color: FrekColors.textTertiary),
              const SizedBox(width: 6),
              Text('SCRIPT WINDOWS', style: FrekText.sectionLabel.copyWith(fontSize: 9.5)),
            ],
          ),
        ),
        for (final window in windows)
          _ScriptWindowRow(
            window: window,
            selected: state.selection?.target.toLowerCase() == window.name.toLowerCase(),
            onTap: () => controller.scriptWindowActivate(window.name),
            onClose: () => controller.scriptWindowClose(window.name),
          ),
      ],
    );
  }
}

class _ScriptWindowRow extends StatelessWidget {
  const _ScriptWindowRow({
    required this.window,
    required this.selected,
    required this.onTap,
    required this.onClose,
  });

  final MslScriptWindow window;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? FrekColors.surfaceHigh : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 5, 4, 5),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: selected ? FrekColors.accent : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: Row(
            children: [
              Icon(
                window.isEditbox ? Icons.edit_note_rounded : Icons.list_alt_rounded,
                size: 13,
                color: selected ? FrekColors.accent : FrekColors.textTertiary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  window.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: FrekText.mono.copyWith(
                    fontSize: 11.5,
                    color: selected ? FrekColors.text : FrekColors.textSecondary,
                  ),
                ),
              ),
              if (window.lineCount > 0)
                Text('${window.lineCount}', style: FrekText.faint.copyWith(fontSize: 9.5)),
              IconButton(
                tooltip: 'Close ${window.name}',
                onPressed: onClose,
                icon: const Icon(Icons.close_rounded, size: 12),
                color: FrekColors.textTertiary,
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeaderAction extends StatelessWidget {
  const _HeaderAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.badge = 0,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onTap,
        radius: 16,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Icon(
                icon,
                size: 16,
                color: badge > 0 ? FrekColors.accent : FrekColors.textTertiary,
              ),
              if (badge > 0)
                Positioned(
                  right: -4,
                  top: -4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(
                      color: FrekColors.accent,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '$badge',
                      style: const TextStyle(
                        fontSize: 8,
                        height: 1.3,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF062824),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NetworkSection extends ConsumerStatefulWidget {
  const _NetworkSection({required this.network, required this.selection});

  final NetworkView network;
  final Selection? selection;

  @override
  ConsumerState<_NetworkSection> createState() => _NetworkSectionState();
}

class _NetworkSectionState extends ConsumerState<_NetworkSection> {
  bool _collapsed = false;

  @override
  Widget build(BuildContext context) {
    final network = widget.network;
    final accent = _phaseColor(network.phase);
    final selected = widget.selection?.networkId == network.record.id;
    final label = network.networkName?.isNotEmpty == true
        ? network.networkName!
        : network.record.name;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 6),
        _HoverRegion(
          builder: (hovered) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _collapsed = !_collapsed),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 4, 4, 4),
              child: Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: accent,
                      shape: BoxShape.circle,
                      boxShadow: network.isConnected
                          ? [
                              BoxShadow(
                                color: accent.withValues(alpha: 0.45),
                                blurRadius: 6,
                                spreadRadius: 1,
                              ),
                            ]
                          : null,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: FrekText.sectionLabel.copyWith(
                        color: selected ? FrekColors.textSecondary : FrekColors.textTertiary,
                      ),
                    ),
                  ),
                  if (network.mentionTotal > 0)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: _Badge(count: network.mentionTotal, mention: true),
                    ),
                  AnimatedRotation(
                    turns: _collapsed ? -0.25 : 0,
                    duration: const Duration(milliseconds: 140),
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 15,
                      color: hovered ? FrekColors.textSecondary : FrekColors.textTertiary,
                    ),
                  ),
                  _NetworkMenu(network: network),
                ],
              ),
            ),
          ),
        ),
        if (!_collapsed)
          for (final target in network.targets)
            _TargetRow(
              network: network,
              target: target,
              selected: widget.selection != null &&
                  widget.selection!.networkId == network.record.id &&
                  widget.selection!.target.toLowerCase() == target.key,
            ),
        if (!_collapsed && network.targets.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 4, 8, 6),
            child: Text(
              network.isConnected ? 'No channels yet' : 'Not connected',
              style: FrekText.faint.copyWith(fontSize: 11.5),
            ),
          ),
      ],
    );
  }

  Color _phaseColor(ConnectionPhase phase) {
    switch (phase) {
      case ConnectionPhase.connected:
        return FrekColors.online;
      case ConnectionPhase.connecting:
      case ConnectionPhase.registering:
      case ConnectionPhase.authenticating:
      case ConnectionPhase.reconnecting:
        return FrekColors.mention;
      case ConnectionPhase.failed:
        return FrekColors.danger;
      case ConnectionPhase.idle:
      case ConnectionPhase.disconnected:
        return FrekColors.idle;
    }
  }
}

class _NetworkMenu extends ConsumerWidget {
  const _NetworkMenu({required this.network});

  final NetworkView network;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(appControllerProvider.notifier);
    return PopupMenuButton<String>(
      tooltip: 'Network options',
      padding: EdgeInsets.zero,
      iconSize: 15,
      icon: const Icon(Icons.more_horiz_rounded, size: 15, color: FrekColors.textTertiary),
      onSelected: (value) async {
        switch (value) {
          case 'connect':
            await controller.connectNetwork(network.record.id);
          case 'disconnect':
            await controller.disconnectNetwork(network.record.id);
          case 'edit':
            await showNetworkEditor(context, ref, record: network.record);
          case 'remove':
            final confirmed = await _confirmRemove(context, network.record.name);
            if (confirmed) await controller.removeNetwork(network.record.id);
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: network.isConnected ? 'disconnect' : 'connect',
          child: Text(network.isConnected ? 'Disconnect' : 'Connect'),
        ),
        const PopupMenuItem(value: 'edit', child: Text('Edit network…')),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'remove', child: Text('Remove network')),
      ],
    );
  }

  Future<bool> _confirmRemove(BuildContext context, String name) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove network?'),
        content: Text(
          'This deletes $name and its archived messages from this device. '
          'The channels stay on the network.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: FrekColors.danger),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    return result ?? false;
  }
}

class _TargetRow extends ConsumerWidget {
  const _TargetRow({
    required this.network,
    required this.target,
    required this.selected,
  });

  final NetworkView network;
  final TargetView target;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(appControllerProvider.notifier);
    final dim = !target.isChannel || target.joined;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Semantics(
        button: true,
        selected: selected,
        label: target.isChannel ? 'Channel ${target.name}' : 'Direct message ${target.name}',
        child: _HoverRegion(
        builder: (hovered) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => controller.select(network.record.id, target.name),
          onSecondaryTapDown: (details) => _showContextMenu(context, controller, details),
          child: Container(
            height: 30,
            margin: const EdgeInsets.symmetric(horizontal: FrekTokens.space3),
            padding: const EdgeInsets.symmetric(horizontal: FrekTokens.space3),
            decoration: BoxDecoration(
              color: selected
                  ? FrekTokens.selected
                  : hovered
                      ? FrekTokens.raised
                      : Colors.transparent,
              borderRadius: BorderRadius.circular(FrekTokens.radiusControl),
            ),
            child: Row(
              children: [
                Icon(
                  target.isChannel ? Icons.tag_rounded : Icons.chat_bubble_outline_rounded,
                  size: 15,
                  color: target.unread > 0 || selected
                      ? FrekTokens.textSecondary
                      : FrekTokens.textTertiary,
                ),
                const SizedBox(width: FrekTokens.space3),
                Expanded(
                  child: Text(
                    target.isChannel ? target.name.replaceFirst('#', '') : target.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: FrekType.label.copyWith(
                      fontSize: 13.5,
                      fontWeight: target.unread > 0 || target.mentions > 0
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: selected || target.unread > 0
                          ? FrekTokens.text
                          : dim
                              ? FrekTokens.textSecondary
                              : FrekTokens.textTertiary,
                    ),
                  ),
                ),
                if (target.typing.isNotEmpty)
                  const Padding(
                    padding: EdgeInsets.only(right: FrekTokens.space2),
                    child: Text('…', style: TextStyle(fontSize: 12, color: FrekTokens.accent)),
                  ),
                if (target.mentions > 0)
                  _Badge(count: target.mentions, mention: true)
                else if (target.unread > 0 && !selected)
                  _Badge(count: target.unread, mention: false)
                else if (hovered && !selected)
                  const Icon(Icons.more_horiz_rounded, size: 15, color: FrekTokens.textSecondary),
              ],
            ),
          ),
        ),
        ),
      ),
    );
  }

  void _showContextMenu(
    BuildContext context,
    AppController controller,
    TapDownDetails details,
  ) {
    showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        details.globalPosition.dx,
        details.globalPosition.dy,
        details.globalPosition.dx,
        details.globalPosition.dy,
      ),
      color: FrekTokens.overlay,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(FrekTokens.radiusPanel),
        side: const BorderSide(color: FrekTokens.hairlineStrong),
      ),
      items: [
        if (target.isChannel)
          const PopupMenuItem(value: 'part', child: Text('Part channel')),
        PopupMenuItem(
          value: 'read',
          child: Text(target.unread > 0 ? 'Mark as read' : 'Mark as read'),
        ),
        const PopupMenuItem(value: 'close', child: Text('Close window')),
      ],
      elevation: 8,
    ).then((value) async {
      switch (value) {
        case 'part':
          await controller.select(network.record.id, target.name);
          await controller.sendMessage('/part ${target.name}');
        case 'read':
          await controller.select(network.record.id, target.name);
        case 'close':
          await controller.select(network.record.id, target.name);
          controller.closeTarget();
      }
    });
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.count, required this.mention});

  final int count;
  final bool mention;

  @override
  Widget build(BuildContext context) {
    final label = count > 99 ? '99+' : '$count';
    return Container(
      constraints: const BoxConstraints(minWidth: 18),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: mention ? FrekColors.mention : FrekColors.borderStrong.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 10,
          height: 1.35,
          fontWeight: FontWeight.w700,
          color: mention ? const Color(0xFF231704) : FrekColors.textSecondary,
        ),
      ),
    );
  }
}

class _SidebarFooter extends ConsumerWidget {
  const _SidebarFooter({required this.state});

  final AppSnapshot state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final network = state.selectedNetwork ?? (state.networks.isEmpty ? null : state.networks.first);
    final nick = network?.currentNick.isNotEmpty == true
        ? network!.currentNick
        : network?.record.nick ?? '';
    final caps = network?.enabledCaps.length ?? 0;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 12),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: FrekColors.border)),
      ),
      child: Row(
        children: [
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: FrekColors.surfaceHigh,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: FrekColors.borderStrong),
            ),
            child: Text(
              nick.isEmpty ? '?' : nick.characters.first.toUpperCase(),
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: nickColor(nick)),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  nick.isEmpty ? 'signed out' : nick,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
                Text(
                  network == null
                      ? 'no network'
                      : network.isConnected
                          ? '${network.serverName.isEmpty ? network.record.host : network.serverName} · $caps caps'
                          : _phaseLabel(network.phase),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: FrekText.faint.copyWith(fontSize: 10.5),
                ),
              ],
            ),
          ),
          _HeaderAction(
            icon: Icons.swap_vert_rounded,
            tooltip: 'Transfers',
            badge: ref.watch(appControllerProvider).transfers.where((t) => t.active).length,
            onTap: () => showTransfersDialog(context, ref),
          ),
          _HeaderAction(
            icon: Icons.settings_outlined,
            tooltip: 'Settings',
            onTap: () => showSettingsDialog(context, ref),
          ),
          _HeaderAction(
            icon: Icons.tune_rounded,
            tooltip: 'Preferences (⌘,)',
            onTap: () => showPreferencesDialog(context, ref),
          ),
          _HeaderAction(
            icon: Icons.info_outline_rounded,
            tooltip: 'About ${AppInfo.name} ${AppInfo.version}',
            onTap: () => showFrekAbout(context),
          ),
        ],
      ),
    );
  }

  String _phaseLabel(ConnectionPhase phase) {
    switch (phase) {
      case ConnectionPhase.idle:
        return 'idle';
      case ConnectionPhase.connecting:
        return 'connecting…';
      case ConnectionPhase.registering:
        return 'registering…';
      case ConnectionPhase.authenticating:
        return 'authenticating…';
      case ConnectionPhase.reconnecting:
        return 'reconnecting…';
      case ConnectionPhase.connected:
        return 'connected';
      case ConnectionPhase.disconnected:
        return 'disconnected';
      case ConnectionPhase.failed:
        return 'failed';
    }
  }
}

/// Hover state without a StatefulWidget at every call site.
class _HoverRegion extends StatefulWidget {
  const _HoverRegion({required this.builder});

  final Widget Function(bool hovered) builder;

  @override
  State<_HoverRegion> createState() => _HoverRegionState();
}

class _HoverRegionState extends State<_HoverRegion> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: widget.builder(_hovered),
    );
  }
}
