import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:frek_irc/data/models.dart';
import 'package:frek_irc/state/app_controller.dart';
import 'package:frek_irc/ui/theme.dart';

class PaletteOverlay extends ConsumerStatefulWidget {
  const PaletteOverlay({super.key, this.compact = false});

  final bool compact;

  @override
  ConsumerState<PaletteOverlay> createState() => _PaletteOverlayState();
}

class _PaletteOverlayState extends ConsumerState<PaletteOverlay> {
  final TextEditingController _query = TextEditingController();
  final FocusNode _focus = FocusNode();
  Timer? _debounce;
  int _selected = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 130), () {
      ref.read(appControllerProvider.notifier).search(value);
    });
    setState(() => _selected = 0);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    final entries = _entries(state, controller);

    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            onTap: controller.closePalette,
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 2.5, sigmaY: 2.5),
              child: Container(color: Colors.black.withValues(alpha: 0.45)),
            ),
          ),
        ),
        Positioned(
          top: widget.compact ? 0 : 96,
          left: 0,
          right: 0,
          bottom: widget.compact ? 0 : null,
          child: Center(
            child: Material(
              color: Colors.transparent,
              child: Container(
                width: widget.compact ? double.infinity : 620,
                constraints: BoxConstraints(maxHeight: widget.compact ? double.infinity : 520),
                decoration: BoxDecoration(
                  color: const Color(0xFF121620),
                  borderRadius: BorderRadius.circular(widget.compact ? 0 : 14),
                  border: Border.all(color: FrekColors.borderStrong),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x66000000),
                      blurRadius: 40,
                      offset: Offset(0, 18),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _SearchField(
                      controller: _query,
                      focusNode: _focus,
                      onChanged: _onQueryChanged,
                      onSubmitted: () => _activate(entries),
                      onNavigate: (delta) {
                        setState(() {
                          final selectable = entries.where((e) => e.selectable).toList();
                          if (selectable.isEmpty) return;
                          var current = selectable.indexWhere((e) => e.id == entries[_selected].id);
                          if (current < 0) current = 0;
                          final next = (current + delta) % selectable.length;
                          _selected = entries.indexOf(selectable[next]);
                        });
                      },
                    ),
                    const Divider(),
                    Flexible(
                      child: entries.isEmpty
                          ? const Padding(
                              padding: EdgeInsets.symmetric(vertical: 28),
                              child: Text('No matches', style: FrekText.faint),
                            )
                          : ListView.builder(
                              shrinkWrap: true,
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              itemCount: entries.length,
                              itemBuilder: (context, index) => _EntryRow(
                                entry: entries[index],
                                selected: index == _selected,
                                onTap: () {
                                  setState(() => _selected = index);
                                  _activate(entries);
                                },
                              ),
                            ),
                    ),
                    const Divider(),
                    _Footer(
                      searching: state.searching,
                      hint: state.searchQuery.isEmpty
                          ? 'Jump to a network or channel, or type to search the archive'
                          : '${state.searchResults.length} archived matches',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _activate(List<_PaletteEntry> entries) {
    if (entries.isEmpty) return;
    final index = _selected.clamp(0, entries.length - 1);
    final entry = entries[index];
    if (!entry.selectable) return;
    entry.onActivate();
  }

  List<_PaletteEntry> _entries(AppSnapshot state, AppController controller) {
    final query = state.searchQuery.trim().toLowerCase();
    final entries = <_PaletteEntry>[];

    bool matches(String value) => query.isEmpty || value.toLowerCase().contains(query);

    final jump = <_PaletteEntry>[];
    for (final network in state.networks) {
      if (matches(network.record.name)) {
        jump.add(_PaletteEntry(
          id: 'net-${network.record.id}',
          icon: Icons.dns_outlined,
          title: network.record.name,
          subtitle: '${network.record.host}:${network.record.port}',
          accent: FrekColors.online,
          onActivate: () {
            controller.closePalette();
            if (network.targets.isNotEmpty) {
              controller.select(network.record.id, network.targets.first.name);
            }
          },
        ));
      }
      for (final target in network.targets) {
        if (matches(target.name)) {
          jump.add(_PaletteEntry(
            id: 'target-${network.record.id}-${target.key}',
            icon: target.isChannel ? Icons.tag_rounded : Icons.alternate_email_rounded,
            title: target.isChannel ? target.name : '@${target.name}',
            subtitle: network.record.name,
            trailing: target.unread > 0 ? '${target.unread} new' : null,
            onActivate: () {
              controller.closePalette();
              controller.select(network.record.id, target.name);
            },
          ));
        }
      }
    }

    if (jump.isNotEmpty) {
      entries.add(_PaletteEntry.header(query.isEmpty ? 'Jump to' : 'Channels & networks'));
      entries.addAll(jump.take(12));
    }

    if (query.isNotEmpty) {
      entries.add(_PaletteEntry.header('Archive search'));
      if (state.searchResults.isEmpty) {
        entries.add(_PaletteEntry(
          icon: Icons.search_off_rounded,
          title: state.searching ? 'Searching…' : 'No archived messages match “${state.searchQuery}”',
          selectable: false,
          onActivate: () {},
        ));
      } else {
        for (final message in state.searchResults.take(24)) {
          entries.add(_PaletteEntry(
            id: 'hit-${message.id ?? message.time.microsecondsSinceEpoch}',
            icon: Icons.chat_bubble_outline_rounded,
            title: _highlight(message.text, state.searchQuery),
            subtitle:
                '${message.target} · ${message.nick} · ${DateFormat('d MMM HH:mm').format(message.time.toLocal())}',
            trailing: message.target.startsWith('#') ? null : 'DM',
            onActivate: () => controller.revealMessage(message),
          ));
        }
      }
    }

    if (query.isEmpty && state.recentActivity.isNotEmpty) {
      entries.add(_PaletteEntry.header('Recent activity'));
      for (final message in state.recentActivity) {
        entries.add(_PaletteEntry(
          id: 'recent-${message.id ?? message.time.microsecondsSinceEpoch}',
          icon: Icons.history_rounded,
          title: message.plainText,
          subtitle:
              '${message.target} · ${message.nick} · ${DateFormat('d MMM HH:mm').format(message.time.toLocal())}',
          onActivate: () => controller.revealMessage(message),
        ));
      }
    }

    if (query.isEmpty && entries.isEmpty) {
      entries.add(_PaletteEntry(
        icon: Icons.info_outline_rounded,
        title: 'Nothing to jump to yet',
        subtitle: 'Add a network from the sidebar to get started',
        selectable: false,
        onActivate: () {},
      ));
    }

    if (_selected >= entries.length) _selected = entries.isEmpty ? 0 : entries.length - 1;
    return entries;
  }

  String _highlight(String text, String query) {
    final plain = text.replaceAll(RegExp(r'[\x00-\x1F]'), '');
    if (query.isEmpty) return plain;
    final index = plain.toLowerCase().indexOf(query.toLowerCase());
    if (index < 0) return plain;
    return plain;
  }
}

class _PaletteEntry {
  _PaletteEntry({
    this.id,
    this.icon,
    this.title = '',
    this.subtitle,
    this.trailing,
    this.accent,
    this.selectable = true,
    required this.onActivate,
  });

  _PaletteEntry.header(String label)
      : id = null,
        icon = null,
        title = label,
        subtitle = null,
        trailing = null,
        accent = null,
        selectable = false,
        onActivate = _noop;

  static void _noop() {}

  final String? id;
  final IconData? icon;
  final String title;
  final String? subtitle;
  final String? trailing;
  final Color? accent;
  final bool selectable;
  final VoidCallback onActivate;
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.entry, required this.selected, required this.onTap});

  final _PaletteEntry entry;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (entry.icon == null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
        child: Text(entry.title.toUpperCase(), style: FrekText.sectionLabel),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: GestureDetector(
        onTap: entry.selectable ? onTap : null,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: selected && entry.selectable
                ? FrekColors.accent.withValues(alpha: 0.10)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(
                entry.icon,
                size: 15,
                color: entry.accent ??
                    (selected && entry.selectable ? FrekColors.accent : FrekColors.textTertiary),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        color: entry.selectable ? FrekColors.text : FrekColors.textTertiary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (entry.subtitle != null)
                      Text(
                        entry.subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: FrekText.faint.copyWith(fontSize: 10.5),
                      ),
                  ],
                ),
              ),
              if (entry.trailing != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: FrekColors.borderStrong.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    entry.trailing!,
                    style: FrekText.faint.copyWith(fontSize: 9.5),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onSubmitted,
    required this.onNavigate,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmitted;
  final ValueChanged<int> onNavigate;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 10, 10),
      child: Row(
        children: [
          const Icon(Icons.search_rounded, size: 17, color: FrekColors.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Focus(
              onKeyEvent: (node, event) {
                if (event is! KeyDownEvent) return KeyEventResult.ignored;
                if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                  onNavigate(1);
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                  onNavigate(-1);
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.enter ||
                    event.logicalKey == LogicalKeyboardKey.numpadEnter) {
                  onSubmitted();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                autofocus: true,
                onChanged: onChanged,
                style: const TextStyle(fontSize: 14),
                cursorColor: FrekColors.accent,
                decoration: const InputDecoration(
                  hintText: 'Search channels, nicks or the archive…',
                  isDense: true,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: FrekColors.surfaceHigh,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: FrekColors.borderStrong),
            ),
            child: Text('esc', style: FrekText.faint.copyWith(fontSize: 9.5)),
          ),
        ],
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({required this.searching, required this.hint});

  final bool searching;
  final String hint;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 7, 16, 8),
      child: Row(
        children: [
          if (searching)
            const Padding(
              padding: EdgeInsets.only(right: 8),
              child: SizedBox(
                width: 9,
                height: 9,
                child: CircularProgressIndicator(strokeWidth: 1.3, color: FrekColors.accent),
              ),
            ),
          Expanded(
            child: Text(hint, style: FrekText.faint.copyWith(fontSize: 10.5)),
          ),
          Text('↑↓ move', style: FrekText.faint.copyWith(fontSize: 10)),
          const SizedBox(width: 10),
          Text('↵ open', style: FrekText.faint.copyWith(fontSize: 10)),
        ],
      ),
    );
  }
}
