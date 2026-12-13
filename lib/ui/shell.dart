import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frek_irc/data/models.dart';
import 'package:frek_irc/state/app_controller.dart';
import 'package:frek_irc/ui/chat_view.dart';
import 'package:frek_irc/ui/palette.dart';
import 'package:frek_irc/ui/preferences_page.dart';
import 'package:frek_irc/ui/scripts_page.dart';
import 'package:frek_irc/ui/transfers_page.dart';
import 'package:frek_irc/ui/script_dialog_host.dart';
import 'package:frek_irc/ui/network_rail.dart';
import 'package:frek_irc/ui/sidebar.dart';
import 'package:frek_irc/ui/welcome_view.dart';
import 'package:frek_irc/ui/theme.dart';

class Shell extends ConsumerWidget {
  const Shell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): controller.togglePalette,
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): controller.togglePalette,
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true, shift: true): () {
          showScriptsDialog(context, ref);
        },
        const SingleActivator(LogicalKeyboardKey.keyS, control: true, shift: true): () {
          showScriptsDialog(context, ref);
        },
        const SingleActivator(LogicalKeyboardKey.comma, meta: true): () {
          showPreferencesDialog(context, ref);
        },
        const SingleActivator(LogicalKeyboardKey.comma, control: true): () {
          showPreferencesDialog(context, ref);
        },
        const SingleActivator(LogicalKeyboardKey.keyT, meta: true, shift: true): () {
          showTransfersDialog(context, ref);
        },
        const SingleActivator(LogicalKeyboardKey.escape): () {
          final snapshot = ref.read(appControllerProvider);
          if (snapshot.paletteOpen) {
            controller.closePalette();
          } else if (snapshot.replyDraft != null) {
            controller.cancelReply();
          } else if (snapshot.thread != null) {
            controller.closeThread();
          }
        },
        const SingleActivator(LogicalKeyboardKey.keyJ, meta: true): () {
          final snapshot = ref.read(appControllerProvider);
          final network = snapshot.selectedNetwork;
          if (network == null || network.targets.isEmpty) return;
          final index = network.targets.indexWhere(
            (target) => target.key == snapshot.selection?.target.toLowerCase(),
          );
          final next = network.targets[(index + 1) % network.targets.length];
          controller.select(network.record.id, next.name);
        },
      },
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth <= 760;
            return Scaffold(
              backgroundColor: FrekColors.background,
              drawer: compact
                  ? const Drawer(
                      width: 316,
                      backgroundColor: FrekTokens.panel,
                      child: SafeArea(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            NetworkRail(),
                            Expanded(child: Sidebar(embedded: true)),
                          ],
                        ),
                      ),
                    )
                  : null,
              body: Stack(
                children: [
                  if (state.ready && state.networks.isEmpty)
                    const WelcomeView()
                  else
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!compact) const NetworkRail(),
                        if (!compact) const Sidebar(),
                        Expanded(
                          child: state.ready
                              ? const ChatView()
                              : const _LoadingWorkspace(),
                        ),
                      ],
                    ),
                  if (state.paletteOpen) PaletteOverlay(compact: compact),
                  const ScriptSurfaceLayer(),
                  if (state.notice != null) _InAppNotice(notice: state.notice!),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Where a notification lands when the OS will not deliver one (Linux without
/// a notification daemon, Windows without a toast identity): inside the window,
/// with the same click-to-open behaviour.
class _InAppNotice extends ConsumerWidget {
  const _InAppNotice({required this.notice});

  final AppNotice notice;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(appControllerProvider.notifier);
    return Positioned(
      top: 14,
      right: 14,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: controller.openNotice,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            width: 320,
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
            decoration: BoxDecoration(
              color: FrekColors.surfaceHigh,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: FrekColors.borderStrong),
              boxShadow: const [
                BoxShadow(color: Color(0x55000000), blurRadius: 18, offset: Offset(0, 8)),
              ],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 1, right: 8),
                  child: Icon(Icons.notifications_active_outlined,
                      size: 14, color: FrekColors.accent),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        notice.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: FrekText.base.copyWith(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        notice.body,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: FrekText.faint.copyWith(fontSize: 11, height: 1.35),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Dismiss',
                  onPressed: controller.dismissNotice,
                  icon: const Icon(Icons.close_rounded, size: 13),
                  color: FrekColors.textTertiary,
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                  padding: EdgeInsets.zero,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LoadingWorkspace extends StatelessWidget {
  const _LoadingWorkspace();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: FrekColors.background,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 1.6, color: FrekColors.accent),
            ),
            const SizedBox(height: 14),
            Text('Opening the archive…', style: FrekText.faint),
          ],
        ),
      ),
    );
  }
}
