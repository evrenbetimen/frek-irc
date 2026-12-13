import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frek_irc/script/msl_gui.dart';
import 'package:frek_irc/state/app_controller.dart';
import 'package:frek_irc/ui/theme.dart';

/// A `/window` a script opened, rendered as a real panel in the workspace.
///
/// `-l` windows are a scrolling log of `/aline` lines and `/echo`; `-e` windows
/// add an editbox whose contents a script reads with `$window(@x).edit` and whose
/// Enter key fires `on INPUT:@x`.
class ScriptWindowView extends ConsumerStatefulWidget {
  const ScriptWindowView({super.key, required this.window, this.compact = false});

  final MslScriptWindow window;
  final bool compact;

  @override
  ConsumerState<ScriptWindowView> createState() => _ScriptWindowViewState();
}

class _ScriptWindowViewState extends ConsumerState<ScriptWindowView> {
  final TextEditingController _edit = TextEditingController();
  final ScrollController _scroll = ScrollController();
  int _lastLineCount = 0;

  @override
  void didUpdateWidget(covariant ScriptWindowView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.window.editText != _edit.text && widget.window.editText.isNotEmpty) {
      _edit.text = widget.window.editText;
    }
    if (widget.window.lineCount != _lastLineCount) {
      _lastLineCount = widget.window.lineCount;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      });
    }
  }

  @override
  void dispose() {
    _edit.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _edit.text.trim();
    if (text.isEmpty) return;
    _edit.clear();
    final controller = ref.read(appControllerProvider.notifier);
    controller.scriptWindowSubmit(widget.window.name, text);
  }

  @override
  Widget build(BuildContext context) {
    final window = widget.window;
    final controller = ref.read(appControllerProvider.notifier);
    return Container(
      color: FrekColors.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: EdgeInsets.fromLTRB(widget.compact ? 10 : 18, 12, 10, 10),
            decoration: const BoxDecoration(
              color: FrekColors.surface,
              border: Border(bottom: BorderSide(color: FrekColors.border)),
            ),
            child: Row(
              children: [
                const Icon(Icons.widgets_outlined, size: 14, color: FrekColors.accent),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    window.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: FrekText.base.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      fontFamily: 'Menlo',
                      fontFamilyFallback: const ['SF Mono', 'Monaco'],
                    ),
                  ),
                ),
                if (window.title.isNotEmpty && window.title != window.name) ...[
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      window.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: FrekText.faint.copyWith(fontSize: 11.5),
                    ),
                  ),
                ],
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: FrekColors.surfaceHigh,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: FrekColors.borderStrong),
                  ),
                  child: Text(
                    window.isEditbox ? 'editbox' : 'listbox',
                    style: FrekText.faint.copyWith(fontSize: 10),
                  ),
                ),
                const SizedBox(width: 6),
                Text('${window.lineCount} lines', style: FrekText.faint.copyWith(fontSize: 10.5)),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Close window',
                  onPressed: () => controller.scriptWindowClose(window.name),
                  icon: const Icon(Icons.close_rounded, size: 15),
                  color: FrekColors.textTertiary,
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
          Expanded(
            child: window.lines.isEmpty
                ? Center(
                    child: Text(
                      'This window is empty. A script fills it with /aline or /echo.',
                      style: FrekText.faint.copyWith(fontSize: 11.5),
                    ),
                  )
                : Container(
                    color: FrekColors.code,
                    child: ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
                      itemCount: window.lines.length,
                      itemBuilder: (context, index) {
                        final selected = index == window.selected;
                        return GestureDetector(
                          onTap: () => controller.scriptWindowSelect(window.name, index),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
                            color: selected ? FrekColors.accent.withValues(alpha: 0.10) : null,
                            child: Text(
                              window.lines[index].text,
                              style: FrekText.mono.copyWith(
                                fontSize: 12,
                                color: selected ? FrekColors.accent : FrekColors.text,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
          if (window.isEditbox)
            Container(
              padding: EdgeInsets.fromLTRB(12, 8, 12, 10 + MediaQuery.of(context).padding.bottom),
              decoration: const BoxDecoration(
                color: FrekColors.surface,
                border: Border(top: BorderSide(color: FrekColors.border)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: FrekColors.code,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: FrekColors.borderStrong),
                      ),
                      child: Focus(
                        onKeyEvent: (node, event) {
                          if (event is KeyDownEvent &&
                              event.logicalKey == LogicalKeyboardKey.enter) {
                            _submit();
                            return KeyEventResult.handled;
                          }
                          return KeyEventResult.ignored;
                        },
                        child: TextField(
                          controller: _edit,
                          style: FrekText.mono.copyWith(fontSize: 12.5),
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: 'Type into ${window.name}',
                            hintStyle: FrekText.faint.copyWith(fontSize: 11.5),
                            border: InputBorder.none,
                            contentPadding:
                                const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                          ),
                          onChanged: (value) =>
                              controller.scriptWindowEditText(window.name, value),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    onPressed: _submit,
                    tooltip: 'Send',
                    icon: const Icon(Icons.arrow_upward_rounded, size: 16),
                    color: FrekColors.accent,
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
