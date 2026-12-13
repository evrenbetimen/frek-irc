import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frek_irc/data/models.dart';
import 'package:frek_irc/state/app_controller.dart';
import 'package:frek_irc/ui/theme.dart';
import 'package:frek_irc/ui/widgets/irc_text.dart';

/// The reply pane for one message: its replies plus a composer that answers the
/// root, so a conversation can run beside the channel log.
class ThreadPane extends ConsumerStatefulWidget {
  const ThreadPane({super.key, required this.thread, this.compact = false});

  final ThreadView thread;
  final bool compact;

  @override
  ConsumerState<ThreadPane> createState() => _ThreadPaneState();
}

class _ThreadPaneState extends ConsumerState<ThreadPane> {
  final TextEditingController _input = TextEditingController();
  final FocusNode _focus = FocusNode();
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    _input.clear();
    await ref.read(appControllerProvider.notifier).sendThreadReply(text);
    _focus.requestFocus();
    if (_scroll.hasClients) {
      await Future<void>.delayed(const Duration(milliseconds: 60));
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final thread = widget.thread;
    final controller = ref.read(appControllerProvider.notifier);
    final canReply = thread.root.msgId != null && thread.root.msgId!.isNotEmpty;

    return Container(
      width: widget.compact ? null : FrekTokens.threadPaneWidth,
      decoration: const BoxDecoration(
        color: FrekTokens.panel,
        border: Border(
          left: BorderSide(color: FrekTokens.hairline, width: FrekTokens.hairlineWidth),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: FrekTokens.headerHeight,
            child: Padding(
              padding: const EdgeInsets.only(left: FrekTokens.space5, right: FrekTokens.space3),
              child: Row(
                children: [
                  Text('Thread', style: FrekType.subtitle.copyWith(fontSize: 14)),
                  const SizedBox(width: FrekTokens.space3),
                  Text(
                    '${thread.replyCount} ${thread.replyCount == 1 ? 'reply' : 'replies'}',
                    style: FrekType.meta,
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Close thread',
                    onPressed: controller.closeThread,
                    icon: const Icon(Icons.close_rounded, size: 16),
                    color: FrekTokens.textTertiary,
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
          ),
          Container(height: 1, color: FrekTokens.hairline),
          // The root never scrolls away from the replies: it is pinned above
          // them, separated by a hairline rather than dressed as a card.
          Padding(
            padding: const EdgeInsets.fromLTRB(
              FrekTokens.space5,
              FrekTokens.space4,
              FrekTokens.space5,
              FrekTokens.space4,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _ThreadAvatar(nick: thread.root.nick),
                const SizedBox(width: FrekTokens.space4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              thread.root.nick,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: FrekType.label.copyWith(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: nickColor(thread.root.nick),
                              ),
                            ),
                          ),
                          const SizedBox(width: FrekTokens.space3),
                          Text(
                            _time(thread.root.time),
                            style: FrekType.timestamp.copyWith(fontSize: 10.5),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        thread.root.text,
                        style: FrekType.body.copyWith(fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: FrekTokens.space5),
            child: Row(
              children: [
                Text(
                  thread.replyCount == 1 ? '1 REPLY' : '${thread.replyCount} REPLIES',
                  style: FrekType.caption.copyWith(fontSize: 10),
                ),
                const SizedBox(width: FrekTokens.space4),
                const Expanded(child: Divider(height: 1)),
              ],
            ),
          ),
          Expanded(
            child: thread.loading && thread.replies.isEmpty
                ? const Center(
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 1.5),
                    ),
                  )
                : thread.replies.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Text(
                            canReply
                                ? 'No replies yet — start the thread.'
                                : 'No replies yet, and this message has no msgid to answer.',
                            style: FrekText.faint.copyWith(fontSize: 11),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                        itemCount: thread.replies.length,
                        itemBuilder: (context, index) => _ThreadReply(reply: thread.replies[index]),
                      ),
          ),
          Container(height: 1, color: FrekTokens.hairline),
          Container(
            padding: EdgeInsets.fromLTRB(
              FrekTokens.space4,
              FrekTokens.space3,
              FrekTokens.space4,
              FrekTokens.space4 + MediaQuery.of(context).padding.bottom,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: FrekTokens.raised,
                      borderRadius: BorderRadius.circular(FrekTokens.radiusControl),
                      border: Border.all(
                        color: FrekTokens.hairline,
                        width: FrekTokens.hairlineWidth,
                      ),
                    ),
                    child: Focus(
                      onKeyEvent: (node, event) {
                        if (event is KeyDownEvent &&
                            event.logicalKey == LogicalKeyboardKey.enter &&
                            !HardwareKeyboard.instance.isShiftPressed) {
                          _send();
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: TextField(
                        controller: _input,
                        focusNode: _focus,
                        minLines: 1,
                        maxLines: 4,
                        style: FrekType.body.copyWith(fontSize: 12.5),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: canReply ? 'Reply in thread' : 'Reply',
                          hintStyle: FrekType.body.copyWith(
                            fontSize: 12.5,
                            color: FrekTokens.textTertiary,
                          ),
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: FrekTokens.space4,
                            vertical: FrekTokens.space3,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  onPressed: _send,
                  icon: const Icon(Icons.send_rounded, size: 15),
                  color: FrekTokens.accent,
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Send reply',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _time(DateTime time) {
    final local = time.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }
}

class _ThreadAvatar extends StatelessWidget {
  const _ThreadAvatar({required this.nick, this.size = 28});

  final String nick;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colour = nickColor(nick);
    return Container(
      width: size,
      height: size,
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
        nick.isEmpty ? '?' : nick.characters.first.toUpperCase(),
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

class _ThreadReply extends StatelessWidget {
  const _ThreadReply({required this.reply});

  final ChatMessage reply;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        FrekTokens.space5,
        FrekTokens.space3,
        FrekTokens.space5,
        0,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ThreadAvatar(nick: reply.nick, size: 26),
          const SizedBox(width: FrekTokens.space4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        reply.nick,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: FrekType.label.copyWith(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: nickColor(reply.nick),
                        ),
                      ),
                    ),
                    const SizedBox(width: FrekTokens.space3),
                    Text(
                      _formatTime(reply.time),
                      style: FrekType.timestamp.copyWith(fontSize: 10),
                    ),
                  ],
                ),
                const SizedBox(height: 1),
                SelectionArea(
                  child: IrcText(
                    reply.text,
                    baseStyle: FrekType.body.copyWith(fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _formatTime(DateTime time) {
    final local = time.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }
}
