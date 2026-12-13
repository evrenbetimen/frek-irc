import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frek_irc/data/models.dart';
import 'package:frek_irc/state/app_controller.dart';
import 'package:frek_irc/ui/theme.dart';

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
    final ops = members.where((member) => member.modes.isNotEmpty).length;

    return Container(
      width: 186,
      color: FrekColors.sidebar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 16, 12, 10),
            child: Row(
              children: [
                Text(
                  'MEMBERS',
                  style: FrekText.sectionLabel,
                ),
                const SizedBox(width: 6),
                Text(
                  '${members.length}',
                  style: FrekText.faint.copyWith(fontSize: 10.5),
                ),
                const Spacer(),
                if (ops > 0)
                  Tooltip(
                    message: '$ops with a channel prefix',
                    child: Text('$ops ops', style: FrekText.faint.copyWith(fontSize: 9.5)),
                  ),
              ],
            ),
          ),
          Expanded(
            child: members.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        target.joined ? 'Nobody here yet' : 'Join to see members',
                        textAlign: TextAlign.center,
                        style: FrekText.faint,
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
                    itemCount: members.length,
                    itemBuilder: (context, index) {
                      final member = members[index];
                      return _MemberRow(
                        member: member,
                        isSelf: member.nick == myNick,
                        onTap: member.nick == myNick
                            ? null
                            : () => controller.openDirectMessage(network.record.id, member.nick),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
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
    final prefix = _prefix(member);
    return MouseRegion(
      cursor: widget.onTap == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 1),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: _hovered ? FrekColors.surfaceHover : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 12,
                child: Text(
                  prefix,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: member.isOp ? FrekColors.mention : FrekColors.accent.withValues(alpha: 0.8),
                  ),
                ),
              ),
              Flexible(
                child: Text(
                  member.nick,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.3,
                    color: member.away
                        ? FrekColors.textTertiary
                        : widget.isSelf
                            ? FrekColors.accent
                            : nickColor(member.nick),
                    fontWeight: member.modes.isNotEmpty ? FontWeight.w600 : FontWeight.w400,
                    fontStyle: member.away ? FontStyle.italic : FontStyle.normal,
                  ),
                ),
              ),
              if (member.account != null)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Tooltip(
                    message: 'Logged in as ${member.account}',
                    child: Icon(
                      Icons.verified_user_outlined,
                      size: 10,
                      color: FrekColors.online.withValues(alpha: 0.7),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _prefix(IrcMemberSnapshot member) {
    if (member.modes.contains('q')) return '~';
    if (member.modes.contains('a')) return '&';
    if (member.modes.contains('o')) return '@';
    if (member.modes.contains('h')) return '%';
    if (member.modes.contains('v')) return '+';
    return '';
  }
}
