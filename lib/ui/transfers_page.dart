import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frek_irc/data/models.dart';
import 'package:frek_irc/dcc/dcc_transfer.dart';
import 'package:frek_irc/state/app_controller.dart';
import 'package:frek_irc/ui/theme.dart';

Future<void> showTransfersDialog(BuildContext context, WidgetRef ref) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (context) => const TransfersDialog(),
  );
}

class TransfersDialog extends ConsumerWidget {
  const TransfersDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    final transfers = state.transfers;
    final active = transfers.where((transfer) => transfer.active).length;

    return Dialog(
      insetPadding: const EdgeInsets.all(40),
      backgroundColor: Colors.transparent,
      child: Container(
        width: 640,
        constraints: const BoxConstraints(maxHeight: 560),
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
                  const Icon(Icons.swap_vert_rounded, size: 17, color: FrekColors.accent),
                  const SizedBox(width: 10),
                  const Text('Transfers',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  const SizedBox(width: 10),
                  Text(
                    active == 0 ? 'idle' : '$active active',
                    style: FrekText.faint.copyWith(fontSize: 11),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: transfers.isEmpty ? null : controller.clearFinishedDcc,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(0, 28),
                    ),
                    child: Text('Clear finished', style: FrekText.dim.copyWith(fontSize: 11)),
                  ),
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
              child: transfers.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('No transfers yet', style: FrekText.dim),
                          const SizedBox(height: 6),
                          Text(
                            'Drag a file onto a channel, or use /dcc send <nick> <file>.',
                            style: FrekText.faint.copyWith(fontSize: 11),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      itemCount: transfers.length,
                      itemBuilder: (context, index) => _TransferRow(
                        transfer: transfers[index],
                        onAccept: () => controller.acceptDcc(
                          transfers[index].networkId,
                          transfers[index].id,
                        ),
                        onCancel: () => controller.cancelDcc(
                          transfers[index].networkId,
                          transfers[index].id,
                        ),
                        onReveal: () => _reveal(transfers[index].path),
                      ),
                    ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
              child: Row(
                children: [
                  const Icon(Icons.folder_outlined, size: 13, color: FrekColors.textTertiary),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      state.settings?.resolvedDownloadDirectory ?? '',
                      style: FrekText.faint.copyWith(fontSize: 10.5),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  TextButton(
                    onPressed: () => _reveal(state.settings?.resolvedDownloadDirectory ?? ''),
                    style: TextButton.styleFrom(minimumSize: const Size(0, 28)),
                    child: Text('Open folder', style: FrekText.dim.copyWith(fontSize: 11)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static void _reveal(String path) {
    if (path.isEmpty || !Platform.isMacOS) return;
    final target = File(path).existsSync() ? path : Directory(path).existsSync() ? path : '';
    if (target.isEmpty) {
      final parent = File(path).parent.path;
      if (Directory(parent).existsSync()) {
        _openPath(parent);
      }
      return;
    }
    _openPath(target);
  }

  static void _openPath(String target) {
    // `open -R` highlights the file; a plain folder opens in Finder.
    Process.run('open', <String>['-R', target]);
  }
}

class _TransferRow extends StatelessWidget {
  const _TransferRow({
    required this.transfer,
    required this.onAccept,
    required this.onCancel,
    required this.onReveal,
  });

  final TransferView transfer;
  final VoidCallback onAccept;
  final VoidCallback onCancel;
  final VoidCallback onReveal;

  @override
  Widget build(BuildContext context) {
    final sending = transfer.direction == 'send';
    final waiting = transfer.state == 'offering';
    final colour = switch (transfer.state) {
      'completed' => FrekColors.online,
      'failed' => FrekColors.danger,
      'cancelled' => FrekColors.textTertiary,
      _ => FrekColors.accent,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            sending ? Icons.north_east_rounded : Icons.south_west_rounded,
            size: 15,
            color: colour,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        transfer.fileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: FrekText.base.copyWith(fontSize: 12.5),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${formatBytes(transfer.transferred)} / ${formatBytes(transfer.size)}',
                      style: FrekText.faint.copyWith(fontSize: 10.5),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: transfer.state == 'completed' ? 1 : transfer.progress,
                    minHeight: 4,
                    backgroundColor: FrekColors.border,
                    valueColor: AlwaysStoppedAnimation<Color>(colour),
                  ),
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Text(
                      '${sending ? 'to' : 'from'} ${transfer.peer} · ${transfer.label}',
                      style: FrekText.faint.copyWith(fontSize: 10.5),
                    ),
                    if (transfer.active && transfer.speed > 0) ...[
                      const SizedBox(width: 8),
                      Text(
                        '${formatBytes(transfer.speed.round())}/s · '
                        '${transfer.size == 0 ? '' : ''}eta ${_eta(transfer)}',
                        style: FrekText.faint.copyWith(fontSize: 10.5),
                      ),
                    ],
                    if (transfer.error != null && transfer.state == 'failed') ...[
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          transfer.error!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: FrekText.faint.copyWith(
                            fontSize: 10.5,
                            color: FrekColors.danger,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (waiting && !sending)
            TextButton(
              onPressed: onAccept,
              style: TextButton.styleFrom(minimumSize: const Size(0, 26)),
              child: Text('Accept', style: FrekText.dim.copyWith(fontSize: 11)),
            ),
          if (transfer.state == 'completed')
            IconButton(
              tooltip: 'Show in Finder',
              onPressed: onReveal,
              icon: const Icon(Icons.folder_open_rounded, size: 15),
              color: FrekColors.textTertiary,
            ),
          if (transfer.active || waiting)
            IconButton(
              tooltip: 'Cancel',
              onPressed: onCancel,
              icon: const Icon(Icons.close_rounded, size: 15),
              color: FrekColors.textTertiary,
            ),
        ],
      ),
    );
  }

  static String _eta(TransferView transfer) {
    if (transfer.speed <= 0) return '—';
    final remaining = transfer.size - transfer.transferred;
    if (remaining <= 0) return '0s';
    return formatDuration(Duration(seconds: (remaining / transfer.speed).ceil()));
  }
}
