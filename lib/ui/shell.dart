import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frek_irc/state/app_controller.dart';
import 'package:frek_irc/ui/chat_view.dart';
import 'package:frek_irc/ui/palette.dart';
import 'package:frek_irc/ui/preferences_page.dart';
import 'package:frek_irc/ui/scripts_page.dart';
import 'package:frek_irc/ui/transfers_page.dart';
import 'package:frek_irc/ui/script_dialog_host.dart';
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
                      width: 280,
                      backgroundColor: FrekColors.background,
                      child: SafeArea(child: Sidebar()),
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
                ],
              ),
            );
          },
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
