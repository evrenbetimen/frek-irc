import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frek_irc/data/models.dart';
import 'package:frek_irc/irc/formatting.dart';
import 'package:frek_irc/media/attachment_bridge.dart';
import 'package:frek_irc/state/app_controller.dart';
import 'package:frek_irc/ui/theme.dart';

class Composer extends ConsumerStatefulWidget {
  const Composer({
    super.key,
    required this.network,
    required this.target,
    this.compact = false,
  });

  final NetworkView network;
  final TargetView target;
  final bool compact;

  @override
  ConsumerState<Composer> createState() => _ComposerState();
}

class _ComposerState extends ConsumerState<Composer> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  int _historyIndex = -1;
  String _draft = '';
  DateTime _lastSend = DateTime.fromMillisecondsSinceEpoch(0);
  final AttachmentBridge _attachments = AttachmentBridge();
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    _attachments.onDropped = (paths) {
      unawaited(_uploadAll(paths));
    };
    _attachments.attach();
  }

  @override
  void dispose() {
    _attachments.dispose();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  bool get _uploadsEnabled =>
      ref.read(appControllerProvider).settings?.uploadsEnabled ?? false;

  Future<void> _pickAndUpload() async {
    var path = await _attachments.pickFile();
    if (!_attachments.supported) {
      // No native picker on this platform: ask for a path instead of failing.
      path = await _askForPath();
    }
    if (path == null || path.isEmpty) return;
    await _upload(path);
  }

  Future<String?> _askForPath() async {
    final input = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: FrekColors.surfaceHigh,
        title: Text('Attach a file', style: FrekText.base.copyWith(fontSize: 14)),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: input,
            autofocus: true,
            style: FrekText.base.copyWith(fontSize: 12.5),
            decoration: InputDecoration(
              hintText: '/path/to/image.png',
              hintStyle: FrekText.faint.copyWith(fontSize: 11.5),
            ),
            onSubmitted: (value) => Navigator.pop(context, value.trim()),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel', style: FrekText.dim.copyWith(fontSize: 12)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, input.text.trim()),
            style: FilledButton.styleFrom(
              backgroundColor: FrekColors.accentDeep,
              foregroundColor: FrekColors.background,
            ),
            child: const Text('Attach'),
          ),
        ],
      ),
    );
    input.dispose();
    return result;
  }

  Future<void> _pasteImage() async {
    final path = await _attachments.clipboardImage();
    if (path == null || path.isEmpty) {
      _toast('No image on the clipboard');
      return;
    }
    await _upload(path);
  }

  Future<void> _uploadAll(List<String> paths) async {
    for (final path in paths) {
      await _upload(path);
    }
  }

  Future<void> _upload(String path) async {
    if (!_uploadsEnabled) {
      _toast('Uploads are off — set an endpoint in Preferences (⌘,)');
      return;
    }
    setState(() => _uploading = true);
    try {
      final result = await ref.read(appControllerProvider.notifier).uploadFile(path);
      final text = _controller.text;
      final separator = text.isEmpty || text.endsWith(' ') ? '' : ' ';
      _controller.value = TextEditingValue(
        text: '$text$separator${result.url} ',
        selection: TextSelection.collapsed(
          offset: '$text$separator${result.url} '.length,
        ),
      );
      _focusNode.requestFocus();
    } catch (error) {
      _toast('Upload failed: $error');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: FrekText.dim),
        backgroundColor: FrekColors.surfaceHigh,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 4),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final target = widget.target;
    final network = widget.network;
    final draft = ref.watch(appControllerProvider).replyDraft;
    final replyingTo = draft != null &&
            draft.networkId == network.record.id &&
            draft.target.toLowerCase() == target.name.toLowerCase()
        ? draft
        : null;
    return Container(
      padding: widget.compact
          ? const EdgeInsets.fromLTRB(8, 6, 8, 8)
          : const EdgeInsets.fromLTRB(16, 10, 16, 14),
      decoration: const BoxDecoration(color: FrekColors.background),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (replyingTo != null) _ReplyStrip(draft: replyingTo),
          Container(
            decoration: BoxDecoration(
              color: FrekColors.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: FrekColors.borderStrong),
            ),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                  child: Focus(
                    onKeyEvent: (node, event) => _onKey(event),
                    child: TextField(
                      controller: _controller,
                      focusNode: _focusNode,
                      autofocus: true,
                      maxLines: 6,
                      minLines: 1,
                      keyboardType: TextInputType.multiline,
                      textInputAction: TextInputAction.send,
                      onChanged: (_) => ref.read(appControllerProvider.notifier).composerChanged(),
                      onSubmitted: (_) => _send(),
                      style: FrekText.base.copyWith(fontSize: 13.5),
                      cursorWidth: 1.6,
                      cursorRadius: const Radius.circular(1),
                      decoration: InputDecoration(
                        hintText: 'Message ${target.name}',
                        hintStyle: FrekText.faint.copyWith(fontSize: 13),
                        contentPadding: const EdgeInsets.symmetric(vertical: 9),
                      ),
                    ),
                  ),
                ),
                _Toolbar(
                  compact: widget.compact,
                  uploading: _uploading,
                  onAttach: _pickAndUpload,
                  onPasteImage: _pasteImage,
                  onFormat: _wrap,
                  onColor: _insertColor,
                  disabled: !network.isConnected,
                  hint: target.isChannel ? target.name : 'direct message',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  KeyEventResult _onKey(KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    final alt = HardwareKeyboard.instance.isAltPressed;
    final meta = HardwareKeyboard.instance.isMetaPressed;

    if ((key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) &&
        !shift &&
        !alt &&
        !meta) {
      _send();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowUp && !shift && !meta) {
      final selection = _controller.selection;
      final text = _controller.text;
      final atStart = !selection.isValid || selection.baseOffset <= 0;
      if (atStart || text.isEmpty) {
        _recallHistory(-1);
        return KeyEventResult.handled;
      }
    }

    if (key == LogicalKeyboardKey.arrowDown && !shift && !meta) {
      final text = _controller.text;
      final selection = _controller.selection;
      if (text.isEmpty || selection.baseOffset >= text.length) {
        if (_historyIndex >= 0) {
          _recallHistory(1);
          return KeyEventResult.handled;
        }
      }
    }

    if (key == LogicalKeyboardKey.keyV && shift && meta) {
      _pasteImage();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.tab) {
      _completeNick();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _send() {
    final now = DateTime.now();
    if (now.difference(_lastSend).inMilliseconds < 60) return;
    _lastSend = now;
    final text = _controller.text;
    if (text.trim().isEmpty) return;
    ref.read(appControllerProvider.notifier).sendMessage(text);
    _controller.clear();
    _historyIndex = -1;
    _draft = '';
  }

  void _recallHistory(int direction) {
    final history =
        ref.read(appControllerProvider.notifier).composerHistory(widget.network.record.id, widget.target.name);
    if (history.isEmpty) return;
    if (_historyIndex == -1 && direction < 0) {
      _draft = _controller.text;
    }
    var index = _historyIndex + (direction < 0 ? 1 : -1);
    if (index < -1) index = -1;
    if (index >= history.length) index = history.length - 1;
    _historyIndex = index;
    final value = index < 0 ? _draft : history[history.length - 1 - index];
    _controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  void _completeNick() {
    final text = _controller.text;
    final selection = _controller.selection;
    if (!selection.isValid) return;
    final caret = selection.baseOffset;
    final before = text.substring(0, caret);
    final match = RegExp(r'([A-Za-z0-9_\[\]\\`^{}|\-]+)$').firstMatch(before);
    if (match == null) return;
    final prefix = match.group(1)!.toLowerCase();
    // A script's `on TABCOMPLETE` wins when it returns anything; otherwise the
    // built-in list is nicks in the channel plus the channels we are on.
    final scripted = ref.read(appControllerProvider.notifier).scriptTabCompletions(
          widget.network.record.id,
          match.group(1)!,
          widget.target.name,
        );
    final candidates = <String>[
      if (scripted.isNotEmpty)
        ...scripted
      else ...[
        ...widget.target.members.map((member) => member.nick),
        for (final network in ref.read(appControllerProvider).networks)
          for (final target in network.targets)
            if (target.isChannel) target.name,
      ],
    ].where((candidate) => candidate.toLowerCase().startsWith(prefix)).toSet().toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    if (candidates.isEmpty) return;
    final completion = candidates.first;
    final startsWithPrefix = before.trimLeft().isEmpty;
    final replacement = startsWithPrefix ? '$completion: ' : completion;
    final newText = text.replaceRange(match.start, caret, replacement);
    _controller.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: match.start + replacement.length),
    );
  }

  void _wrap(String marker) {
    final value = _controller.value;
    final selection = value.selection;
    final text = value.text;
    if (!selection.isValid) {
      _controller.value = TextEditingValue(
        text: '$text$marker$marker',
        selection: TextSelection.collapsed(offset: text.length + marker.length),
      );
      return;
    }
    final selected = selection.textInside(text);
    final newText = text.replaceRange(selection.start, selection.end, '$marker$selected$marker');
    _controller.value = TextEditingValue(
      text: newText,
      selection: TextSelection(
        baseOffset: selection.start + marker.length,
        extentOffset: selection.start + marker.length + selected.length,
      ),
    );
    _focusNode.requestFocus();
  }

  void _insertColor(int index) {
    _wrap(IrcFormatting.colorCode(index));
    _focusNode.requestFocus();
  }
}

/// The "replying to" strip that sits above the input box.
class _ReplyStrip extends ConsumerWidget {
  const _ReplyStrip({required this.draft});

  final ReplyDraft draft;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
      decoration: BoxDecoration(
        color: FrekColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: FrekColors.border),
      ),
      child: Row(
        children: [
          Container(width: 2, height: 16, color: FrekColors.accent),
          const SizedBox(width: 8),
          Text('Replying to ', style: FrekText.faint.copyWith(fontSize: 11)),
          Text(
            draft.nick,
            style: FrekText.dim.copyWith(fontSize: 11, color: nickColor(draft.nick)),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              draft.preview,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: FrekText.faint.copyWith(fontSize: 11),
            ),
          ),
          IconButton(
            tooltip: 'Cancel reply (esc)',
            onPressed: () => ref.read(appControllerProvider.notifier).cancelReply(),
            icon: const Icon(Icons.close_rounded, size: 14),
            color: FrekColors.textTertiary,
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.compact,
    required this.onFormat,
    required this.onColor,
    required this.disabled,
    required this.hint,
    required this.uploading,
    required this.onAttach,
    required this.onPasteImage,
  });

  final bool compact;
  final ValueChanged<String> onFormat;
  final ValueChanged<int> onColor;
  final bool disabled;
  final String hint;
  final bool uploading;
  final VoidCallback onAttach;
  final VoidCallback onPasteImage;

  static const List<int> _colors = <int>[4, 7, 8, 9, 10, 12, 2, 3, 6, 13, 14];

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 3, 10, 5),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: FrekColors.border)),
      ),
      child: Row(
        children: [
          // At 390 dp five format buttons and two attach buttons leave no room
          // for the hint, so the formats collapse into one menu and colours move
          // into it. Nothing is lost; it is one tap deeper.
          if (compact)
            _FormatMenu(
              onFormat: onFormat,
              onColor: onColor,
              colors: _colors,
            )
          else ...[
            _FormatButton(label: 'B', tooltip: 'Bold (⌘B style)', bold: true, onTap: () => onFormat('\x02')),
            _FormatButton(label: 'I', tooltip: 'Italic', italic: true, onTap: () => onFormat('\x1D')),
            _FormatButton(label: 'U', tooltip: 'Underline', underline: true, onTap: () => onFormat('\x1F')),
            _ColorButton(colors: _colors, onPick: onColor),
            _FormatButton(label: 'ab', tooltip: 'Monospace', mono: true, onTap: () => onFormat('\x11')),
          ],
          const SizedBox(width: 4),
          if (uploading)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(strokeWidth: 1.4, color: FrekColors.accent),
              ),
            )
          else ...[
            Tooltip(
              message: 'Attach an image (or drop a file)',
              child: InkResponse(
                onTap: onAttach,
                radius: 14,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  child: Icon(Icons.image_outlined, size: 15, color: FrekColors.textTertiary),
                ),
              ),
            ),
            Tooltip(
              message: 'Upload the clipboard image (⌘⇧V)',
              child: InkResponse(
                onTap: onPasteImage,
                radius: 14,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  child: Icon(Icons.content_paste_rounded, size: 14, color: FrekColors.textTertiary),
                ),
              ),
            ),
          ],
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              disabled ? 'offline' : hint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: FrekText.faint.copyWith(fontSize: 10.5),
            ),
          ),
          if (!compact) ...[
            const SizedBox(width: 12),
            Text('↵ send', style: FrekText.faint.copyWith(fontSize: 10.5)),
            const SizedBox(width: 8),
            Text('⇧↵ newline', style: FrekText.faint.copyWith(fontSize: 10.5)),
          ],
        ],
      ),
    );
  }
}

/// The compact format affordance: one button that opens the format and colour
/// commands, so the composer keeps its hint and its attach button at 390 dp.
class _FormatMenu extends StatelessWidget {
  const _FormatMenu({
    required this.onFormat,
    required this.onColor,
    required this.colors,
  });

  final ValueChanged<String> onFormat;
  final ValueChanged<int> onColor;
  final List<int> colors;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'Formatting',
      padding: EdgeInsets.zero,
      position: PopupMenuPosition.over,
      color: FrekTokens.overlay,
      onSelected: (value) {
        if (value.startsWith('colour:')) {
          onColor(int.parse(value.substring(7)));
          return;
        }
        switch (value) {
          case 'bold':
            onFormat('\x02');
          case 'italic':
            onFormat('\x1D');
          case 'underline':
            onFormat('\x1F');
          case 'mono':
            onFormat('\x11');
        }
      },
      itemBuilder: (context) => [
        const PopupMenuItem(value: 'bold', height: 34, child: Text('Bold')),
        const PopupMenuItem(value: 'italic', height: 34, child: Text('Italic')),
        const PopupMenuItem(value: 'underline', height: 34, child: Text('Underline')),
        const PopupMenuItem(value: 'mono', height: 34, child: Text('Monospace')),
        PopupMenuItem(
          enabled: false,
          height: 30,
          child: Row(
            children: [
              for (final colour in colors)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: InkResponse(
                    onTap: () => onColor(colour),
                    radius: 10,
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: Color(IrcFormatting.resolveColor(colour)),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        child: Icon(Icons.text_format_rounded, size: 15, color: FrekColors.textTertiary),
      ),
    );
  }
}

class _FormatButton extends StatelessWidget {
  const _FormatButton({
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.mono = false,
  });

  final String label;
  final String tooltip;
  final VoidCallback onTap;
  final bool bold;
  final bool italic;
  final bool underline;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onTap,
        radius: 14,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          child: Text(
            label,
            style: TextStyle(
              fontSize: mono ? 10 : 11.5,
              fontFamily: mono ? 'Menlo' : kUiFont,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              fontStyle: italic ? FontStyle.italic : FontStyle.normal,
              decoration: underline ? TextDecoration.underline : TextDecoration.none,
              color: FrekColors.textTertiary,
            ),
          ),
        ),
      ),
    );
  }
}

class _ColorButton extends StatelessWidget {
  const _ColorButton({required this.colors, required this.onPick});

  final List<int> colors;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<int>(
      tooltip: 'Colour',
      padding: EdgeInsets.zero,
      iconSize: 14,
      icon: const Icon(Icons.palette_outlined, size: 14, color: FrekColors.textTertiary),
      onSelected: onPick,
      itemBuilder: (context) => [
        PopupMenuItem<int>(
          enabled: false,
          height: 44,
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final index in colors)
                InkWell(
                  onTap: () => Navigator.pop(context, index),
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: Color(IrcFormatting.resolveColor(index)),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: FrekColors.borderStrong),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
