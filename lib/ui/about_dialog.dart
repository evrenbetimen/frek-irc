import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'package:frek_irc/app_info.dart';
import 'package:frek_irc/platform/host_os.dart';
import 'package:frek_irc/ui/theme.dart';
import 'package:frek_irc/update/update_service.dart';

Future<void> showFrekAbout(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (context) => const AboutPanel(),
  );
}

/// Version, build provenance, the unsigned-build warning and the in-app update
/// path: check, download, verify the sha256, then reveal.
class AboutPanel extends StatefulWidget {
  const AboutPanel({super.key, this.service});

  /// Injected by tests; production builds read the release feed in [AppInfo].
  final UpdateService? service;

  @override
  State<AboutPanel> createState() => _AboutPanelState();
}

class _AboutPanelState extends State<AboutPanel> {
  late final UpdateService _service = widget.service ?? UpdateService();
  UpdateResult _result = const UpdateResult(status: UpdateStatus.idle);
  bool _busy = false;

  Future<void> _check() async {
    setState(() {
      _busy = true;
      _result = const UpdateResult(status: UpdateStatus.checking);
    });
    final result = await _service.check();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = result;
    });
  }

  Future<void> _download(UpdateManifest manifest) async {
    setState(() {
      _busy = true;
      _result = UpdateResult(status: UpdateStatus.downloading, manifest: manifest);
    });
    Directory directory;
    try {
      final support = await getApplicationSupportDirectory();
      directory = Directory('${support.path}${Platform.pathSeparator}updates');
      await directory.create(recursive: true);
    } catch (_) {
      directory = Directory.systemTemp;
    }
    final result = await _service.download(
      manifest,
      directory: directory,
      onProgress: (progress) {
        if (!mounted) return;
        setState(() {
          _result = UpdateResult(
            status: UpdateStatus.downloading,
            manifest: manifest,
            progress: progress,
          );
        });
      },
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final manifest = _result.manifest;
    return Dialog(
      backgroundColor: Colors.transparent,
      child: Container(
        width: 420,
        decoration: BoxDecoration(
          color: FrekColors.surfaceHigh,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: FrekColors.borderStrong),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 22, 12, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(13),
                    child: Image.asset(
                      'assets/icon/frek_icon_1024.png',
                      width: 56,
                      height: 56,
                      filterQuality: FilterQuality.high,
                      errorBuilder: (context, error, stack) => Container(
                        width: 56,
                        height: 56,
                        color: FrekColors.code,
                        child: const Icon(Icons.terminal_rounded, size: 26, color: FrekColors.accent),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppInfo.name,
                          style: FrekText.base.copyWith(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 3),
                        SelectableText(
                          '${AppInfo.versionLabel} · ${AppInfo.buildLabel}',
                          style: FrekText.faint.copyWith(fontSize: 11.5, fontFeatures: const [
                            FontFeature.tabularFigures(),
                          ]),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          AppInfo.tagline,
                          style: FrekText.faint.copyWith(fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, size: 16),
                    color: FrekColors.textTertiary,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 6, 22, 0),
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: BoxDecoration(
                  color: FrekColors.code,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: FrekColors.border),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 1, right: 8),
                      child: Icon(Icons.lock_open_rounded, size: 13, color: FrekColors.mention),
                    ),
                    Expanded(
                      child: Text(
                        AppInfo.unsignedNotice,
                        style: FrekText.faint.copyWith(fontSize: 10.5, height: 1.45),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 14, 22, 4),
              child: _UpdateRow(
                result: _result,
                os: _service.os,
                busy: _busy,
                onCheck: _busy ? null : _check,
                onDownload: manifest == null || _busy ? null : () => _download(manifest),
                onInstall: _result.file == null
                    ? null
                    : () async {
                        final file = _result.file!;
                        await UpdateService.openInstaller(file);
                        await UpdateService.reveal(file);
                      },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 8, 22, 18),
              child: Row(
                children: [
                  Flexible(
                    child: SelectableText(
                      AppInfo.repository.replaceFirst('https://', ''),
                      maxLines: 1,
                      style: FrekText.faint.copyWith(fontSize: 10.5, color: FrekColors.accentDeep),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text('Close', style: FrekText.dim.copyWith(fontSize: 12)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UpdateRow extends StatelessWidget {
  const _UpdateRow({
    required this.result,
    required this.os,
    required this.busy,
    required this.onCheck,
    required this.onDownload,
    required this.onInstall,
  });

  final UpdateResult result;
  final HostOs os;
  final bool busy;
  final VoidCallback? onCheck;
  final VoidCallback? onDownload;
  final Future<void> Function()? onInstall;

  @override
  Widget build(BuildContext context) {
    final manifest = result.manifest;
    final Widget status;
    switch (result.status) {
      case UpdateStatus.checking:
        status = Text('Checking the release feed…', style: FrekText.faint.copyWith(fontSize: 11));
      case UpdateStatus.available:
        status = Text(
          'Frek IRC ${manifest?.version} (${manifest?.build}) is available.',
          style: FrekText.dim.copyWith(fontSize: 11.5, color: FrekColors.text),
        );
      case UpdateStatus.downloading:
        status = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Downloading ${manifest?.version ?? ''}… ${(result.progress * 100).round()}%',
              style: FrekText.faint.copyWith(fontSize: 11),
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: result.progress == 0 ? null : result.progress,
                minHeight: 4,
                backgroundColor: FrekColors.border,
                color: FrekColors.accent,
              ),
            ),
          ],
        );
      case UpdateStatus.ready:
        status = Row(
          children: [
            const Icon(Icons.verified_rounded, size: 13, color: FrekColors.online),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                os == HostOs.macos
                    ? 'sha256 verified · ${manifest?.version}'
                    : 'sha256 verified · unpack it over Frek IRC',
                style: FrekText.faint.copyWith(fontSize: 11, color: FrekColors.online),
              ),
            ),
          ],
        );
      case UpdateStatus.failed:
        status = Text(
          result.message ?? 'Update check failed.',
          style: FrekText.faint.copyWith(fontSize: 11, color: FrekColors.danger),
        );
      case UpdateStatus.idle:
        status = Text(
          result.message ?? 'Updates are checked against GitHub Releases.',
          style: FrekText.faint.copyWith(fontSize: 11),
        );
    }

    final Widget action;
    if (result.status == UpdateStatus.available) {
      action = FilledButton(
        onPressed: onDownload,
        style: FilledButton.styleFrom(
          backgroundColor: FrekColors.accentDeep,
          foregroundColor: FrekColors.background,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: const Text('Download', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
      );
    } else if (result.status == UpdateStatus.ready) {
      action = FilledButton(
        onPressed: onInstall == null ? null : () => onInstall!(),
        style: FilledButton.styleFrom(
          backgroundColor: FrekColors.accentDeep,
          foregroundColor: FrekColors.background,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Text(
          os == HostOs.macos ? 'Open installer' : 'Show download',
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
      );
    } else {
      action = TextButton(
        onPressed: onCheck,
        child: Text(
          busy ? 'Checking…' : 'Check for updates',
          style: FrekText.dim.copyWith(fontSize: 12),
        ),
      );
    }

    return Row(
      children: [
        Expanded(child: status),
        const SizedBox(width: 10),
        action,
      ],
    );
  }
}
