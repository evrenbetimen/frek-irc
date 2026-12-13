import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frek_irc/data/models.dart';
import 'package:frek_irc/state/app_controller.dart';
import 'package:frek_irc/ui/theme.dart';

/// The member list, grouped by channel prefix: ops first, then people with
/// voice, then everyone else. It is a reference, so it is calmer than the log —
/// no timestamps, no decoration, and away members simply drop to grey.
class NickList extends ConsumerWidget {
  const NickList({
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
    final members = target.members;

    final ops = <IrcMemberSnapshot>[];
    final voice = <IrcMemberSnapshot>[];
    final rest = <IrcMemberSnapshot>[];
    for (final member in members) {
      final rank = _rank(member);
      if (rank >= 3) {
        ops.add(member);
      } else if (rank >= 1) {
        voice.add(member);
      } else {
        rest.add(member);
      }
    }

    return Container(
      width: FrekTokens.memberListWidth,
      decoration: const BoxDecoration(
        color: FrekTokens.panel,
        border: Border(
          left: BorderSide(color: FrekTokens.hairline, width: FrekTokens.hairlineWidth),
        ),
      ),
      child: members.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(FrekTokens.space6),
                child: Text(
                  target.joined ? 'Nobody here yet' : 'Join to see members',
                  textAlign: TextAlign.center,
                  style: FrekType.meta,
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(0, FrekTokens.space4, 0, FrekTokens.space6),
              children: [
                if (ops.isNotEmpty) ..._section('OPS', ops, controller),
                if (voice.isNotEmpty) ..._section('VOICE', voice, controller),
                if (rest.isNotEmpty) ..._section('MEMBERS', rest, controller),
              ],
            ),
    );
  }

  List<Widget> _section(String title, List<IrcMemberSnapshot> list, AppController controller) {
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(
          FrekTokens.space4,
          FrekTokens.space4,
          FrekTokens.space4,
          FrekTokens.space2,
        ),
        child: Row(
          children: [
            Text('$title — ${list.length}', style: FrekType.caption.copyWith(fontSize: 10.5)),
          ],
        ),
      ),
      for (final member in list)
        _MemberRow(
          member: member,
          isSelf: member.nick == myNick,
          onTap: member.nick == myNick
              ? null
              : () => controller.openDirectMessage(network.record.id, member.nick),
        ),
    ];
  }

  /// 3 for the higher prefixes, 1 for voice, 0 for everyone else.
  static int _rank(IrcMemberSnapshot member) {
    if (member.modes.any((mode) => 'qaoh'.contains(mode))) return 3;
    if (member.modes.contains('v')) return 1;
    return 0;
  }
}

class _MemberRow extends StatefulWidget {
  const _MemberRow({required this.member, required this.isSelf, this.onTap});

  final IrcMemberSnapshot member;
  final bool isSelf;
  final VoidCallback? onTap;

  @override
  State<_MemberRow> createState() => _MemberRowState();
}

class _MemberRowState extends State<_MemberRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final member = widget.member;
    final colour = member.away
        ? FrekTokens.textTertiary
        : widget.isSelf
            ? FrekTokens.accent
            : nickColor(member.nick);

    return MouseRegion(
      cursor: widget.onTap == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          height: 32,
          margin: const EdgeInsets.symmetric(horizontal: FrekTokens.space3),
          padding: const EdgeInsets.symmetric(horizontal: FrekTokens.space3),
          decoration: BoxDecoration(
            color: _hovered ? FrekTokens.raised : Colors.transparent,
            borderRadius: BorderRadius.circular(FrekTokens.radiusControl),
          ),
          child: Row(
            children: [
              _MemberAvatar(nick: member.nick, colour: colour),
              const SizedBox(width: FrekTokens.space4),
              Expanded(
                child: Text(
                  member.nick,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: FrekType.label.copyWith(
                    fontSize: 12.5,
                    color: colour,
                    fontWeight:
                        member.modes.isNotEmpty ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
              if (member.modes.contains('o') && !member.away)
                Padding(
                  padding: const EdgeInsets.only(left: FrekTokens.space2),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(3),
                      border: Border.all(
                        color: FrekTokens.mention.withValues(alpha: 0.5),
                        width: FrekTokens.hairlineWidth,
                      ),
                    ),
                    child: Text(
                      'op',
                      style: FrekType.meta.copyWith(
                        fontSize: 9.5,
                        height: 1.2,
                        color: FrekTokens.mention,
                      ),
                    ),
                  ),
                ),
              if (member.account != null)
                Padding(
                  padding: const EdgeInsets.only(left: FrekTokens.space2),
                  child: Tooltip(
                    message: 'Logged in as ${member.account}',
                    child: const Icon(
                      Icons.verified_rounded,
                      size: 12,
                      color: FrekTokens.textTertiary,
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

class _MemberAvatar extends StatelessWidget {
  const _MemberAvatar({required this.nick, required this.colour});

  final String nick;
  final Color colour;

  @override
  Widget build(BuildContext context) {
    final initial = nick.isEmpty ? '?' : nick.characters.first.toUpperCase();
    return Container(
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Color.alphaBlend(colour.withValues(alpha: 0.18), FrekTokens.raised),
        borderRadius: BorderRadius.circular(FrekTokens.radiusControl),
        border: Border.all(
          color: colour.withValues(alpha: 0.22),
          width: FrekTokens.hairlineWidth,
        ),
      ),
      child: Text(
        initial,
        style: FrekType.label.copyWith(
          fontSize: 10.5,
          height: 1,
          fontWeight: FontWeight.w600,
          color: colour,
        ),
      ),
    );
  }
}
