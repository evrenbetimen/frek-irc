import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frek_irc/data/models.dart';
import 'package:frek_irc/script/msl_gui.dart';
import 'package:frek_irc/state/app_controller.dart';
import 'package:frek_irc/ui/theme.dart';

/// Draws whatever the script surface has on screen: the newest `/dialog`, then
/// the socket permission prompt on top of it.
///
/// Dialogs are laid out from the `dialog` block's own geometry (dbu treated as
/// pixels, scaled down when the window is small), so a script that writes
/// `text "Name:", 1, 8 8 90 12` gets a label where it expects one.
class ScriptSurfaceLayer extends ConsumerWidget {
  const ScriptSurfaceLayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final prompt = state.socketPrompt;
    final dialogs = state.scriptDialogs;
    if ((prompt == null) && dialogs.isEmpty) return const SizedBox.shrink();
    final top = dialogs.isEmpty ? null : dialogs.last;
    // The layer sits inside the shell's Stack with loose constraints; without
    // this it would size to its card and the barrier would miss the window.
    return SizedBox.expand(
      child: Stack(
        children: [
          if (top != null) _ScriptDialogCard(key: ValueKey('dialog-${top.name}'), dialog: top),
          if (prompt != null) _SocketPromptCard(prompt: prompt),
        ],
      ),
    );
  }
}

/// One mSL dialog unit (dbu) in logical pixels.
///
/// mIRC lays dialogs out in dialog base units derived from the dialog font
/// (~1.3 px per dbu on a 96 dpi display). Frek draws slightly tighter so a table
/// tuned on mIRC keeps mIRC-like proportions on a Retina screen. Geometry *and*
/// the in-dialog type scale by this one constant, which is what stops labels
/// from colliding with their neighbours; changing it rescales every dialog.
const double kMslDialogUnit = 0.75;

/// Narrowest a control may be drawn, whatever the table says.
const double _minControlWidth = 24;

/// A dialog control's font size in logical pixels.
double _mslFont(double base) => base * kMslDialogUnit;

class _Barrier extends StatelessWidget {
  const _Barrier({this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: GestureDetector(
        onTap: onTap,
        child: Container(color: Colors.black.withValues(alpha: 0.55)),
      ),
    );
  }
}

class _ScriptDialogCard extends ConsumerWidget {
  const _ScriptDialogCard({super.key, required this.dialog});

  final MslDialogInstance dialog;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(appControllerProvider.notifier);
    final layout = dialog.layout;
    final declaredWidth = layout.width * kMslDialogUnit;
    // A table can declare a box narrower than its own labels; the panel grows to
    // fit them rather than clipping the text.
    final contentWidth = (declaredWidth > _neededWidth(layout) ? declaredWidth : _neededWidth(layout))
        .clamp(120, 640)
        .toDouble();
    final scale = _scaleFor(context, contentWidth);
    final contentHeight = (layout.height * kMslDialogUnit).clamp(60, 520).toDouble();

    return Stack(
      children: [
        _Barrier(
          onTap: dialog.modal ? null : () => controller.scriptDialogClose(dialog.name),
        ),
        Center(
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: contentWidth + 36,
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: BoxDecoration(
                color: FrekColors.surfaceHigh,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: FrekColors.borderStrong),
                boxShadow: const [
                  BoxShadow(color: Color(0x66000000), blurRadius: 30, offset: Offset(0, 12)),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.dashboard_customize_outlined,
                          size: 14, color: FrekColors.accent),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          layout.title.isEmpty ? dialog.name : layout.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: FrekText.base.copyWith(fontSize: 13.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        dialog.modal ? 'modal' : 'modeless',
                        style: FrekText.faint.copyWith(fontSize: 10),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: 'Close dialog',
                        onPressed: () => controller.scriptDialogClose(dialog.name),
                        icon: const Icon(Icons.close_rounded, size: 15),
                        color: FrekColors.textTertiary,
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Center(
                    child: SizedBox(
                      width: contentWidth,
                      height: contentHeight,
                      child: LayoutBuilder(builder: (context, constraints) {
                        final factor = kMslDialogUnit * scale;
                        return Stack(
                          children: [
                            for (final control in layout.controls)
                              Positioned(
                                left: control.x * factor,
                                top: control.y * factor,
                                // Buttons and labels grow past their declared
                                // box when the text needs it, so a table tuned
                                // for mIRC never draws "Can" for "Cancel".
                                width: _widthFor(control, factor, constraints.maxWidth),
                                // Lists need a bounded viewport; everything else
                                // keeps the block's own height.
                                height: (control.h * factor).clamp(14.0, constraints.maxHeight),
                                child: _control(context, ref, control, layout, factor),
                              ),
                          ],
                        );
                      }),
                    ),
                  ),
                  if (_actions(layout).isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        for (final button in _actions(layout)) ...[
                          TextButton(
                            onPressed: () => _press(controller, dialog, button),
                            child: Text(
                              button.text.isEmpty
                                  ? 'Button ${button.id}'
                                  : button.text.replaceAll('&', ''),
                              style: FrekText.dim.copyWith(fontSize: 12),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// The width the table needs so that no label or button is truncated.
  static double _neededWidth(MslDialogLayout layout) {
    var needed = 0.0;
    for (final control in layout.controls) {
      final grows = control.kind == MslControlKind.button ||
          control.kind == MslControlKind.check ||
          control.kind == MslControlKind.radio ||
          control.kind == MslControlKind.text ||
          control.kind == MslControlKind.link;
      if (!grows || control.text.isEmpty) continue;
      final end = control.x * kMslDialogUnit + _measureLabel(control) + _labelGutter(control);
      if (end > needed) needed = end;
    }
    return needed;
  }

  static double _scaleFor(BuildContext context, double width) {
    final available = MediaQuery.of(context).size.width - 80;
    if (width <= available || width <= 0) return 1;
    return (available / width).clamp(0.55, 1.0);
  }

  /// The drawn width of a control: its declared box, or the width its own label
  /// needs, whichever is larger.
  static double _widthFor(MslDialogControl control, double factor, double available) {
    final declared = control.w * factor;
    final grows = control.kind == MslControlKind.button ||
        control.kind == MslControlKind.check ||
        control.kind == MslControlKind.radio ||
        control.kind == MslControlKind.text ||
        control.kind == MslControlKind.link;
    if (!grows || control.text.isEmpty) {
      return declared.clamp(_minControlWidth, available);
    }
    final natural = _measureLabel(control) + _labelGutter(control);
    return (declared > natural ? declared : natural).clamp(_minControlWidth, available);
  }

  /// Chrome a control spends around its label: button padding, the check/radio
  /// box, or a plain margin.
  static double _labelGutter(MslDialogControl control) {
    return switch (control.kind) {
      MslControlKind.button => _mslFont(14) * 2 + 8,
      MslControlKind.check || MslControlKind.radio => 26,
      _ => 16,
    };
  }

  static double _measureLabel(MslDialogControl control) {
    final text = control.text.replaceAll('&', '');
    final style = switch (control.kind) {
      MslControlKind.button =>
        TextStyle(fontSize: _mslFont(11.5), fontWeight: FontWeight.w600),
      MslControlKind.text || MslControlKind.link =>
        FrekText.dim.copyWith(fontSize: _mslFont(12)),
      _ => FrekText.dim.copyWith(fontSize: _mslFont(11.5)),
    };
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  /// Footer buttons are only synthesised when the block declared no buttons of
  /// its own, so a script's own layout is never duplicated.
  static List<MslDialogControl> _actions(MslDialogLayout layout) {
    if (layout.controls.any((control) => control.kind == MslControlKind.button)) {
      return const <MslDialogControl>[];
    }
    return [
      for (final control in layout.controls)
        if (control.kind == MslControlKind.button) control,
    ];
  }

  static void _press(AppController controller, MslDialogInstance dialog, MslDialogControl control) {
    controller.scriptDialogEvent(dialog.name, 'sclick', id: control.id, text: control.text);
    if (control.styles.contains('cancel') || control.styles.contains('close')) {
      controller.scriptDialogClose(dialog.name);
    }
  }

  Widget _control(
    BuildContext context,
    WidgetRef ref,
    MslDialogControl control,
    MslDialogLayout layout,
    double factor,
  ) {
    final controller = ref.read(appControllerProvider.notifier);
    switch (control.kind) {
      case MslControlKind.text:
        return Align(
          alignment: Alignment.centerLeft,
          child: Text(
            control.text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: FrekText.dim.copyWith(fontSize: _mslFont(12)),
          ),
        );
      case MslControlKind.edit:
        return _EditControl(
          control: control,
          multiline: false,
          onChange: (value) => controller.scriptDialogEvent(
            dialog.name,
            'edit',
            id: control.id,
            text: value,
          ),
          onSubmit: () => controller.scriptDialogEvent(
            dialog.name,
            'sclick',
            id: control.id,
            text: control.value,
          ),
        );
      case MslControlKind.editMultiline:
        return _EditControl(
          control: control,
          multiline: true,
          onChange: (value) => controller.scriptDialogEvent(
            dialog.name,
            'edit',
            id: control.id,
            text: value,
          ),
        );
      case MslControlKind.button:
        return Align(
          alignment: Alignment.centerLeft,
          child: _DialogButton(
            label: control.text.isEmpty ? '${control.id}' : control.text,
            primary: control.styles.contains('ok'),
            onTap: control.disabled ? null : () => _press(controller, dialog, control),
          ),
        );
      case MslControlKind.check:
        return InkWell(
          onTap: control.disabled
              ? null
              : () => controller.scriptDialogEvent(
                    dialog.name,
                    'sclick',
                    id: control.id,
                    text: control.checked ? '0' : '1',
                  ),
          child: Row(
            children: [
              Icon(
                control.checked ? Icons.check_box_rounded : Icons.check_box_outline_blank,
                size: 15,
                color: control.checked ? FrekColors.accent : FrekColors.textTertiary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  control.text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: FrekText.dim.copyWith(fontSize: _mslFont(11.5)),
                ),
              ),
            ],
          ),
        );
      case MslControlKind.radio:
        return InkWell(
          onTap: control.disabled
              ? null
              : () => controller.scriptDialogEvent(
                    dialog.name,
                    'sclick',
                    id: control.id,
                    text: '1',
                  ),
          child: Row(
            children: [
              Icon(
                control.checked
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 15,
                color: control.checked ? FrekColors.accent : FrekColors.textTertiary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  control.text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: FrekText.dim.copyWith(fontSize: _mslFont(11.5)),
                ),
              ),
            ],
          ),
        );
      case MslControlKind.list:
        return Container(
          decoration: BoxDecoration(
            color: FrekColors.code,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: FrekColors.border),
          ),
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: 3),
            itemCount: control.items.length,
            itemBuilder: (context, index) {
              final selected = index == control.selected;
              return GestureDetector(
                onTap: () => controller.scriptDialogEvent(
                  dialog.name,
                  'sclick',
                  id: control.id,
                  text: control.items[index],
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  color: selected ? FrekColors.accent.withValues(alpha: 0.14) : null,
                  child: Text(
                    control.items[index],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: FrekText.mono.copyWith(
                      fontSize: _mslFont(11),
                      color: selected ? FrekColors.accent : FrekColors.textSecondary,
                    ),
                  ),
                ),
              );
            },
          ),
        );
      case MslControlKind.combo:
        final items = control.items.isEmpty ? <String>[''] : control.items;
        final value = items.contains(control.value) ? control.value : items.first;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: FrekColors.code,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: FrekColors.border),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: value,
              isExpanded: true,
              isDense: true,
              dropdownColor: FrekColors.surfaceHigh,
              style: FrekText.dim.copyWith(fontSize: _mslFont(11.5)),
              items: [
                for (final item in items)
                  DropdownMenuItem(value: item, child: Text(item, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (selected) {
                if (selected == null) return;
                controller.scriptDialogEvent(
                  dialog.name,
                  'sclick',
                  id: control.id,
                  text: selected,
                );
              },
            ),
          ),
        );
      case MslControlKind.box:
        return Container(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: FrekColors.borderStrong),
          ),
          child: Align(
            alignment: Alignment.topLeft,
            child: Text(control.text, style: FrekText.faint.copyWith(fontSize: _mslFont(10.5))),
          ),
        );
      case MslControlKind.tab:
        return Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: FrekColors.surface,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: FrekColors.accentDeep.withValues(alpha: 0.5)),
              ),
              child: Text(
                control.text.isEmpty ? 'Tab ${control.id}' : control.text,
                style: FrekText.dim.copyWith(fontSize: _mslFont(11)),
              ),
            ),
          ],
        );
      case MslControlKind.icon:
        return Icon(Icons.auto_awesome_outlined, size: 16, color: FrekColors.textTertiary);
      case MslControlKind.link:
        return Align(
          alignment: Alignment.centerLeft,
          child: Text(
            control.text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: FrekText.dim.copyWith(fontSize: _mslFont(11.5), color: FrekColors.accentDeep),
          ),
        );
      case MslControlKind.progress:
        return Align(
          alignment: Alignment.centerLeft,
          child: LinearProgressIndicator(
            value: (double.tryParse(control.value) ?? 0.5).clamp(0, 1),
            minHeight: 4,
            backgroundColor: FrekColors.border,
            color: FrekColors.accent,
          ),
        );
      case MslControlKind.scroll:
        return const SizedBox.shrink();
    }
  }
}

class _EditControl extends StatefulWidget {
  const _EditControl({
    required this.control,
    required this.multiline,
    required this.onChange,
    this.onSubmit,
  });

  final MslDialogControl control;
  final bool multiline;
  final ValueChanged<String> onChange;
  final VoidCallback? onSubmit;

  @override
  State<_EditControl> createState() => _EditControlState();
}

class _EditControlState extends State<_EditControl> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.control.value);

  @override
  void didUpdateWidget(covariant _EditControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.control.value;
    // A script can rewrite the field with `did -e`; mirror that, but never
    // fight the person's cursor while they type.
    if (next != _controller.text && next != widget.control.text) {
      _controller.text = next;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: FrekColors.code,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: FrekColors.border),
      ),
      child: Focus(
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.enter &&
              !widget.multiline) {
            widget.onSubmit?.call();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: TextField(
          controller: _controller,
          maxLines: widget.multiline ? 4 : 1,
          style: FrekText.base.copyWith(fontSize: _mslFont(12)),
          decoration: const InputDecoration(
            isDense: true,
            border: InputBorder.none,
            contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          ),
          onChanged: widget.onChange,
        ),
      ),
    );
  }
}

class _DialogButton extends StatelessWidget {
  const _DialogButton({required this.label, required this.primary, this.onTap});

  final String label;
  final bool primary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = label.replaceAll('&', '');
    if (primary) {
      return FilledButton(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          backgroundColor: FrekColors.accentDeep,
          foregroundColor: FrekColors.background,
          padding: EdgeInsets.symmetric(horizontal: _mslFont(14), vertical: _mslFont(6)),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: _mslFont(11.5), fontWeight: FontWeight.w600),
        ),
      );
    }
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: FrekColors.textSecondary,
        side: const BorderSide(color: FrekColors.borderStrong),
        padding: EdgeInsets.symmetric(horizontal: _mslFont(14), vertical: _mslFont(6)),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: _mslFont(11.5)),
      ),
    );
  }
}

/// The "ask once per script" prompt for network access.
class _SocketPromptCard extends ConsumerWidget {
  const _SocketPromptCard({required this.prompt});

  final ScriptSocketPrompt prompt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(appControllerProvider.notifier);
    return Stack(
      children: [
        const _Barrier(),
        Center(
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: 420,
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
              decoration: BoxDecoration(
                color: FrekColors.surfaceHigh,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: FrekColors.borderStrong),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.lan_outlined, size: 16, color: FrekColors.mention),
                      const SizedBox(width: 8),
                      Text(
                        'Allow network access?',
                        style: FrekText.base.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '${prompt.scriptName} wants to ${prompt.purpose}. '
                    'This is off by default: a script with a socket can talk to any host '
                    'the network allows, so say yes only for a script you have read.',
                    style: FrekText.dim.copyWith(fontSize: 12, height: 1.5),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Revoke this any time in Preferences › Scripts.',
                    style: FrekText.faint.copyWith(fontSize: 10.5),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Flexible(
                        child: TextButton(
                          onPressed: () => controller.answerScriptSocketPrompt(false),
                          child: Text('Deny', style: FrekText.dim.copyWith(fontSize: 12)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: FilledButton(
                          onPressed: () => controller.answerScriptSocketPrompt(true),
                          style: FilledButton.styleFrom(
                            backgroundColor: FrekColors.accentDeep,
                            foregroundColor: FrekColors.background,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          ),
                          child: const Text(
                            'Allow for this session',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
