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
          0,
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
      width: widget.compact ? null : 340,
      decoration: const BoxDecoration(
        color: FrekColors.surface,
        border: Border(left: BorderSide(color: FrekColors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 6, 8),
            child: Row(
              children: [
                const Icon(Icons.forum_outlined, size: 14, color: FrekColors.accent),
                const SizedBox(width: 8),
                Text(
                  'Thread',
                  style: FrekText.base.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: 6),
                Text(
                  '${thread.replyCount} ${thread.replyCount == 1 ? 'reply' : 'replies'}',
                  style: FrekText.faint.copyWith(fontSize: 10.5),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Close thread',
                  onPressed: controller.closeThread,
                  icon: const Icon(Icons.close_rounded, size: 15),
                  color: FrekColors.textTertiary,
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            color: FrekColors.surfaceHigh,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      thread.root.nick,
                      style: FrekText.dim.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: nickColor(thread.root.nick),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _time(thread.root.time),
                      style: FrekText.faint.copyWith(fontSize: 10),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  thread.root.text,
                  style: FrekText.base.copyWith(fontSize: 12.5),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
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
                        reverse: true,
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                        itemCount: thread.replies.length,
                        itemBuilder: (context, index) {
                          final reply = thread.replies[thread.replies.length - 1 - index];
                          return _ThreadReply(reply: reply);
                        },
                      ),
          ),
          const Divider(height: 1),
          Container(
            padding: EdgeInsets.fromLTRB(12, 8, 12, 12 + MediaQuery.of(context).padding.bottom),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: FrekColors.code,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: FrekColors.border),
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
                        style: FrekText.base.copyWith(fontSize: 12.5),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: canReply ? 'Reply to ${thread.root.nick}' : 'Reply',
                          hintStyle: FrekText.faint.copyWith(fontSize: 11.5),
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  onPressed: _send,
                  icon: const Icon(Icons.arrow_upward_rounded, size: 16),
                  color: FrekColors.accent,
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

class _ThreadReply extends StatelessWidget {
  const _ThreadReply({required this.reply});

  final ChatMessage reply;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                reply.nick,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: nickColor(reply.nick),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                _formatTime(reply.time),
                style: FrekText.faint.copyWith(fontSize: 9.5),
              ),
            ],
          ),
          const SizedBox(height: 2),
          SelectionArea(
            child: IrcText(
              reply.text,
              baseStyle: FrekText.base.copyWith(fontSize: 12.5),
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
