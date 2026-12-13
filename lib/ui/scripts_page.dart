import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frek_irc/script/msl_ast.dart';
import 'package:frek_irc/script/msl_host.dart';
import 'package:frek_irc/state/app_controller.dart';
import 'package:frek_irc/state/script_service.dart';
import 'package:frek_irc/ui/theme.dart';

Future<void> showScriptsDialog(BuildContext context, WidgetRef ref) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (context) => const ScriptsDialog(),
  );
}

class ScriptsDialog extends ConsumerStatefulWidget {
  const ScriptsDialog({super.key});

  @override
  ConsumerState<ScriptsDialog> createState() => _ScriptsDialogState();
}

class _ScriptsDialogState extends ConsumerState<ScriptsDialog> {
  final TextEditingController _source = TextEditingController();
  final TextEditingController _name = TextEditingController();
  String? _selectedId;
  bool _dirty = false;
  bool _showLog = true;

  ScriptService get _service => ref.read(scriptServiceProvider);

  @override
  void initState() {
    super.initState();
    _source.addListener(() {
      final script = _current;
      final dirty = script != null && script.source != _source.text;
      if (dirty != _dirty) setState(() => _dirty = dirty);
    });
  }

  @override
  void dispose() {
    _source.dispose();
    _name.dispose();
    super.dispose();
  }

  MslScript? get _current {
    for (final script in _service.scripts) {
      if (script.id == _selectedId) return script;
    }
    return null;
  }

  void _select(MslScript script) {
    setState(() {
      _selectedId = script.id;
      _source.text = script.source;
      _name.text = script.name;
      _dirty = false;
    });
  }

  Future<void> _save() async {
    final script = _current;
    if (script == null) return;
    if (_name.text.trim().isNotEmpty && _name.text.trim() != script.name) {
      await _service.renameScript(script.id, _name.text);
    }
    await _service.updateSource(script.id, _source.text);
    final updated = _current;
    if (updated != null) {
      setState(() {
        _source.text = updated.source;
        _name.text = updated.name;
        _dirty = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = ref.watch(scriptServiceProvider);
    return Dialog(
      insetPadding: const EdgeInsets.all(36),
      backgroundColor: Colors.transparent,
      child: Container(
        width: 1000,
        constraints: const BoxConstraints(maxHeight: 700),
        decoration: BoxDecoration(
          color: FrekColors.surfaceHigh,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: FrekColors.borderStrong),
        ),
        child: ListenableBuilder(
          listenable: service,
          builder: (context, _) {
            final scripts = service.visibleScripts;
            if (_selectedId == null && scripts.isNotEmpty) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && _selectedId == null) _select(scripts.first);
              });
            }
            return Column(
              children: [
                _header(context),
                const Divider(height: 1),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _scriptList(scripts),
                      const VerticalDivider(width: 1),
                      Expanded(child: _editorPane()),
                    ],
                  ),
                ),
                if (_showLog) ...[
                  const Divider(height: 1),
                  _logPane(service),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
      child: Row(
        children: [
          const Icon(Icons.code_rounded, size: 17, color: FrekColors.accent),
          const SizedBox(width: 10),
          const Text('Scripts', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(width: 10),
          Text('mSL compatibility layer', style: FrekText.faint.copyWith(fontSize: 11)),
          const Spacer(),
          _GhostButton(
            label: _showLog ? 'Hide log' : 'Show log',
            icon: Icons.terminal_rounded,
            onTap: () => setState(() => _showLog = !_showLog),
          ),
          const SizedBox(width: 6),
          IconButton(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close_rounded, size: 16),
            color: FrekColors.textTertiary,
          ),
        ],
      ),
    );
  }

  Widget _scriptList(List<MslScript> scripts) {
    return SizedBox(
      width: 260,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 6),
              children: [
                for (final script in scripts) _scriptRow(script),
                if (scripts.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text('No scripts yet', style: FrekText.faint),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Expanded(
                  child: _GhostButton(
                    label: 'New script',
                    icon: Icons.add_rounded,
                    onTap: () async {
                      final script = await _service.createScript();
                      _select(script);
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _scriptRow(MslScript script) {
    final selected = script.id == _selectedId;
    final issues = script.issues.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 1, 8, 1),
      child: Material(
        color: selected ? FrekColors.surfaceHover : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _select(script),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        script.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: FrekText.base.copyWith(
                          fontFamily: 'Menlo',
                          fontSize: 12,
                          color: script.enabled ? FrekColors.text : FrekColors.textTertiary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        issues == 0
                            ? '${script.eventCount} events · ${script.aliasCount} aliases'
                            : '${script.eventCount} events · $issues issue${issues == 1 ? '' : 's'}',
                        style: FrekText.faint.copyWith(
                          fontSize: 10,
                          color: issues == 0 ? FrekColors.textTertiary : FrekColors.mention,
                        ),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: script.enabled,
                  onChanged: (value) => _service.setEnabled(script.id, value),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _editorPane() {
    final script = _current;
    if (script == null) {
      return Center(
        child: Text('Select or create a script', style: FrekText.faint),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
          child: Row(
            children: [
              SizedBox(
                width: 220,
                height: 32,
                child: TextField(
                  controller: _name,
                  style: FrekText.mono,
                  decoration: _fieldDecoration('File name'),
                ),
              ),
              const SizedBox(width: 8),
              const Spacer(),
              if (_dirty)
                Text('unsaved', style: FrekText.faint.copyWith(color: FrekColors.mention)),
              const SizedBox(width: 8),
              _GhostButton(
                label: 'Revert',
                icon: Icons.undo_rounded,
                onTap: _dirty
                    ? () => setState(() {
                          _source.text = script.source;
                          _name.text = script.name;
                          _dirty = false;
                        })
                    : null,
              ),
              const SizedBox(width: 6),
              FilledButton.icon(
                onPressed: _dirty ? _save : null,
                icon: const Icon(Icons.save_rounded, size: 14),
                label: const Text('Save & reload'),
                style: FilledButton.styleFrom(
                  backgroundColor: FrekColors.accent,
                  foregroundColor: const Color(0xFF062824),
                  disabledBackgroundColor: FrekColors.surfaceHover,
                  disabledForegroundColor: FrekColors.textTertiary,
                  textStyle: FrekText.dim.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Delete script',
                onPressed: () => _confirmDelete(script),
                icon: const Icon(Icons.delete_outline_rounded, size: 16),
                color: FrekColors.textTertiary,
              ),
            ],
          ),
        ),
        if (script.issues.isNotEmpty)
          Container(
            margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: FrekColors.mention.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: FrekColors.mention.withValues(alpha: 0.25)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final issue in script.issues.take(4))
                  Text(
                    'line ${issue.line}: ${issue.message}',
                    style: FrekText.faint.copyWith(color: FrekColors.mention),
                  ),
              ],
            ),
          ),
        Expanded(
          child: Container(
            margin: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            decoration: BoxDecoration(
              color: FrekColors.code,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: FrekColors.border),
            ),
            child: TextField(
              controller: _source,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              style: FrekText.mono,
              cursorColor: FrekColors.accent,
              decoration: const InputDecoration(
                border: InputBorder.none,
                contentPadding: EdgeInsets.all(14),
                hintText: r'on *:TEXT:!hello:#:msg $chan hello $nick',
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _logPane(ScriptService service) {
    final entries = service.log.entries;
    return Container(
      height: 148,
      color: FrekColors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 8, 4),
            child: Row(
              children: [
                Text('Debug log', style: FrekText.dim.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(width: 8),
                Text('${entries.length} entries', style: FrekText.faint.copyWith(fontSize: 10)),
                const Spacer(),
                IconButton(
                  tooltip: 'Clear log',
                  onPressed: service.clearLog,
                  icon: const Icon(Icons.clear_all_rounded, size: 15),
                  color: FrekColors.textTertiary,
                ),
              ],
            ),
          ),
          Expanded(
            child: entries.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Text(
                      'Warnings, errors and /debug output show up here.',
                      style: FrekText.faint.copyWith(fontSize: 10.5),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final entry = entries[entries.length - 1 - index];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          entry.format(),
                          style: FrekText.mono.copyWith(
                            fontSize: 10.5,
                            color: switch (entry.level) {
                              MslLogLevel.error => FrekColors.danger,
                              MslLogLevel.warning => FrekColors.mention,
                              MslLogLevel.trace => FrekColors.textTertiary,
                              MslLogLevel.info => FrekColors.textSecondary,
                            },
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(MslScript script) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: FrekColors.surfaceHigh,
        title: Text('Delete ${script.name}?', style: FrekText.base.copyWith(fontSize: 14)),
        content: Text('The script file is removed from Frek.', style: FrekText.dim),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: FrekColors.danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _service.deleteScript(script.id);
    if (!mounted) return;
    final remaining = _service.scripts;
    setState(() {
      _selectedId = null;
      _source.text = '';
      _name.text = '';
    });
    if (remaining.isNotEmpty) _select(remaining.first);
  }

  static InputDecoration _fieldDecoration(String hint) => InputDecoration(
        isDense: true,
        hintText: hint,
        hintStyle: FrekText.faint,
        filled: true,
        fillColor: FrekColors.code,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(7),
          borderSide: const BorderSide(color: FrekColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(7),
          borderSide: const BorderSide(color: FrekColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(7),
          borderSide: const BorderSide(color: FrekColors.accent),
        ),
      );
}

class _GhostButton extends StatelessWidget {
  const _GhostButton({required this.label, required this.icon, this.onTap});

  final String label;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return TextButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 14, color: enabled ? FrekColors.textSecondary : FrekColors.textTertiary),
      label: Text(
        label,
        style: FrekText.dim.copyWith(
          fontWeight: FontWeight.w500,
          color: enabled ? FrekColors.textSecondary : FrekColors.textTertiary,
        ),
      ),
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        minimumSize: const Size(0, 30),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(7),
          side: const BorderSide(color: FrekColors.border),
        ),
      ),
    );
  }
}
