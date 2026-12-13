import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frek_irc/data/settings.dart';
import 'package:frek_irc/dcc/dcc_transfer.dart';
import 'package:frek_irc/media/uploader.dart';
import 'package:frek_irc/state/app_controller.dart';
import 'package:frek_irc/ui/theme.dart';

Future<void> showPreferencesDialog(BuildContext context, WidgetRef ref) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (context) => const PreferencesDialog(),
  );
}

class PreferencesDialog extends ConsumerStatefulWidget {
  const PreferencesDialog({super.key});

  @override
  ConsumerState<PreferencesDialog> createState() => _PreferencesDialogState();
}

class _PreferencesDialogState extends ConsumerState<PreferencesDialog> {
  late final TextEditingController _endpoint;
  late final TextEditingController _directory;

  @override
  void initState() {
    super.initState();
    final settings = ref.read(appControllerProvider).settings ?? const AppSettings();
    _endpoint = TextEditingController(text: settings.uploadEndpoint);
    _directory = TextEditingController(text: settings.dccDirectory);
  }

  @override
  void dispose() {
    _endpoint.dispose();
    _directory.dispose();
    super.dispose();
  }

  AppController get _controller => ref.read(appControllerProvider.notifier);

  Future<void> _update(AppSettings Function(AppSettings) change) async {
    final current = ref.read(appControllerProvider).settings ?? const AppSettings();
    await _controller.updateSettings(change(current));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final settings = state.settings ?? const AppSettings();

    return Dialog(
      insetPadding: const EdgeInsets.all(40),
      backgroundColor: Colors.transparent,
      child: Container(
        width: 600,
        constraints: const BoxConstraints(maxHeight: 660),
        decoration: BoxDecoration(
          color: FrekColors.surfaceHigh,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: FrekColors.borderStrong),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 10, 12),
              child: Row(
                children: [
                  const Icon(Icons.tune_rounded, size: 17, color: FrekColors.accent),
                  const SizedBox(width: 10),
                  const Text('Preferences',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, size: 16),
                    color: FrekColors.textTertiary,
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
                children: [
                  _section('Media'),
                  _toggle(
                    'Inline previews',
                    'Show thumbnails for image and video links, cached on disk',
                    settings.mediaPreviews,
                    (value) => _update((s) => s.copyWith(mediaPreviews: value)),
                  ),
                  _toggle(
                    'Link previews',
                    'Fetch Open Graph titles for shared links',
                    settings.linkPreviews,
                    (value) => _update((s) => s.copyWith(linkPreviews: value)),
                  ),
                  const SizedBox(height: 6),
                  _textField(
                    controller: _endpoint,
                    label: 'Upload endpoint',
                    hint: 'https://0x0.st',
                    help: settings.uploadEndpoint.trim().isEmpty
                        ? 'Uploads are off. Set an https endpoint to enable them.'
                        : 'Images are POSTed as multipart/form-data and the returned URL is inserted.',
                    onSubmitted: (value) =>
                        _update((s) => s.copyWith(uploadEndpoint: value.trim())),
                  ),
                  const SizedBox(height: 18),
                  _section('File transfers'),
                  _toggle(
                    'DCC transfers',
                    'Allow sending and receiving files over DCC',
                    settings.dccEnabled,
                    (value) => _update((s) => s.copyWith(dccEnabled: value)),
                  ),
                  const SizedBox(height: 6),
                  _textField(
                    controller: _directory,
                    label: 'Download folder',
                    hint: settings.resolvedDownloadDirectory,
                    help: 'Files are written here and nowhere else.',
                    onSubmitted: (value) =>
                        _update((s) => s.copyWith(dccDirectory: value.trim())),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Size limit ${formatBytes(settings.dccMaxBytes)} · '
                    '${settings.dccRateLimit == 0 ? 'no rate limit' : '${formatBytes(settings.dccRateLimit)}/s'}',
                    style: FrekText.faint.copyWith(fontSize: 10.5),
                  ),
                  const SizedBox(height: 18),
                  _section('Notifications'),
                  _toggle(
                    'Mentions and highlights',
                    'Notify when your nick appears in a channel',
                    settings.notifyMentions,
                    (value) => _update((s) => s.copyWith(notifyMentions: value)),
                  ),
                  _toggle(
                    'Private messages',
                    'Notify for every direct message',
                    settings.notifyPrivateMessages,
                    (value) => _update((s) => s.copyWith(notifyPrivateMessages: value)),
                  ),
                  _toggle(
                    'Dock badge',
                    'Show unread mentions on the dock icon',
                    settings.notifyDockBadge,
                    (value) => _update((s) => s.copyWith(notifyDockBadge: value)),
                  ),
                  _toggle(
                    'Do not disturb',
                    'Silence every notification without changing the others',
                    settings.doNotDisturb,
                    (value) => _update((s) => s.copyWith(doNotDisturb: value)),
                  ),
                  const SizedBox(height: 8),
                  Text('Mute per network', style: FrekText.dim.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  for (final network in state.networks)
                    _muteRow(network.record.id, network.record.name, settings),
                  const SizedBox(height: 18),
                  _section('Scripts'),
                  _toggle(
                    'Allow scripts to open network connections',
                    'Off by default. Each script still asks once before its first socket',
                    settings.scriptSockets,
                    (value) => _update((s) => s.copyWith(scriptSockets: value)),
                  ),
                  Text(
                    'UDP and file:// sockets are never available. Changing this switch '
                    'also revokes every script already approved this session.',
                    style: FrekText.faint.copyWith(fontSize: 10.5, height: 1.4),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text('Open script sockets', style: FrekText.dim.copyWith(fontWeight: FontWeight.w600)),
                      const Spacer(),
                      TextButton(
                        onPressed: _controller.resetScriptSocketPermissions,
                        child: Text('Ask every script again',
                            style: FrekText.faint.copyWith(fontSize: 11)),
                      ),
                      if (state.scriptSockets.isNotEmpty)
                        TextButton(
                          onPressed: _controller.closeAllScriptSockets,
                          child: Text('Close all', style: FrekText.faint.copyWith(fontSize: 11)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  if (state.scriptSockets.isEmpty)
                    Text('None open.', style: FrekText.faint.copyWith(fontSize: 11))
                  else
                    for (final socket in state.scriptSockets)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          children: [
                            const Icon(Icons.lan_outlined, size: 12, color: FrekColors.textTertiary),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                '${socket.name} · ${socket.summary}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: FrekText.mono.copyWith(fontSize: 11),
                              ),
                            ),
                            Text(socket.scriptName, style: FrekText.faint.copyWith(fontSize: 9.5)),
                            IconButton(
                              tooltip: 'Close ${socket.name}',
                              onPressed: () => _controller.closeScriptSocket(socket.name),
                              icon: const Icon(Icons.close_rounded, size: 13),
                              color: FrekColors.textTertiary,
                              visualDensity: VisualDensity.compact,
                              constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                              padding: EdgeInsets.zero,
                            ),
                          ],
                        ),
                      ),
                ],
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
              child: Row(
                children: [
                  Icon(
                    isUsableUploadEndpoint(settings.uploadEndpoint)
                        ? Icons.cloud_done_outlined
                        : Icons.cloud_off_outlined,
                    size: 13,
                    color: isUsableUploadEndpoint(settings.uploadEndpoint)
                        ? FrekColors.online
                        : FrekColors.textTertiary,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      isUsableUploadEndpoint(settings.uploadEndpoint)
                          ? 'Uploads go to ${Uri.parse(settings.uploadEndpoint.trim()).host}'
                          : 'Uploads are disabled',
                      style: FrekText.faint.copyWith(fontSize: 10.5),
                    ),
                  ),
                  FilledButton(
                    onPressed: () async {
                      await _update((s) => s.copyWith(
                            uploadEndpoint: _endpoint.text.trim(),
                            dccDirectory: _directory.text.trim(),
                          ));
                      if (context.mounted) Navigator.pop(context);
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: FrekColors.accent,
                      foregroundColor: const Color(0xFF062824),
                      textStyle: FrekText.dim.copyWith(fontWeight: FontWeight.w600),
                    ),
                    child: const Text('Done'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          title.toUpperCase(),
          style: FrekText.faint.copyWith(fontSize: 10, letterSpacing: 0.8),
        ),
      );

  Widget _toggle(String title, String subtitle, bool value, ValueChanged<bool> onChanged) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: FrekText.base.copyWith(fontSize: 12.5)),
                Text(subtitle, style: FrekText.faint.copyWith(fontSize: 10.5)),
              ],
            ),
          ),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }

  Widget _textField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required String help,
    required ValueChanged<String> onSubmitted,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: FrekText.dim.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 5),
        SizedBox(
          height: 32,
          child: TextField(
            controller: controller,
            style: FrekText.mono.copyWith(fontSize: 11.5),
            onSubmitted: onSubmitted,
            decoration: InputDecoration(
              isDense: true,
              hintText: hint,
              hintStyle: FrekText.faint.copyWith(fontSize: 11),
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
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(help, style: FrekText.faint.copyWith(fontSize: 10.5)),
      ],
    );
  }

  Widget _muteRow(String networkId, String name, AppSettings settings) {
    final muted = settings.isNetworkMuted(networkId);
    return Row(
      children: [
        Expanded(child: Text(name, style: FrekText.dim.copyWith(fontSize: 12))),
        Switch(
          value: muted,
          onChanged: (_) => _update((s) => s.toggleMute(networkId)),
        ),
        SizedBox(
          width: 52,
          child: Text(muted ? 'muted' : 'on', style: FrekText.faint.copyWith(fontSize: 10.5)),
        ),
      ],
    );
  }
}
