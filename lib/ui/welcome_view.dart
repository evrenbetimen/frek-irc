import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frek_irc/app_info.dart';
import 'package:frek_irc/state/app_controller.dart';
import 'package:frek_irc/ui/network_editor.dart';
import 'package:frek_irc/ui/theme.dart';

/// First run: one click to a real network, or the full editor.
class WelcomeView extends ConsumerStatefulWidget {
  const WelcomeView({super.key});

  @override
  ConsumerState<WelcomeView> createState() => _WelcomeViewState();
}

class _WelcomeViewState extends ConsumerState<WelcomeView> {
  bool _connecting = false;

  Future<void> _joinLibera() async {
    setState(() => _connecting = true);
    await ref.read(appControllerProvider.notifier).startOnLibera();
    if (mounted) setState(() => _connecting = false);
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: FrekColors.background,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Image.asset(
                    'assets/icon/frek_icon_1024.png',
                    width: 72,
                    height: 72,
                    filterQuality: FilterQuality.high,
                    errorBuilder: (context, error, stack) => Container(
                      width: 72,
                      height: 72,
                      color: FrekColors.surfaceHigh,
                      child: const Icon(Icons.terminal_rounded, size: 30, color: FrekColors.accent),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  'Welcome to Frek IRC',
                  style: FrekText.base.copyWith(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.6,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'An IRCv3 client with a searchable local archive, scripted '
                  'automation, DCC transfers and message threads. Nothing is '
                  'configured yet — start with Libera.Chat, or point it at your '
                  'own server.',
                  style: FrekText.dim.copyWith(fontSize: 13, height: 1.55),
                ),
                const SizedBox(height: 22),
                _StartCard(
                  title: 'Libera.Chat · #frek-irc',
                  subtitle: 'irc.libera.chat on 6697, TLS, auto-connect and auto-join',
                  icon: Icons.bolt_rounded,
                  primary: true,
                  busy: _connecting,
                  onTap: _connecting ? null : _joinLibera,
                ),
                const SizedBox(height: 10),
                _StartCard(
                  title: 'Add a network',
                  subtitle: 'Server, nick, SASL and channels',
                  icon: Icons.dns_outlined,
                  primary: false,
                  busy: false,
                  onTap: () => showNetworkEditor(context, ref),
                ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    const Icon(Icons.lock_open_rounded, size: 12, color: FrekColors.textTertiary),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${AppInfo.name} ${AppInfo.versionLabel} · unsigned build · see About for the Gatekeeper note',
                        style: FrekText.faint.copyWith(fontSize: 10.5),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StartCard extends StatelessWidget {
  const _StartCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.primary,
    required this.busy,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final bool primary;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: primary ? FrekColors.surfaceHigh : FrekColors.surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: primary ? FrekColors.accentDeep.withValues(alpha: 0.45) : FrekColors.borderStrong,
            ),
          ),
          child: Row(
            children: [
              Icon(icon, size: 18, color: primary ? FrekColors.accent : FrekColors.textSecondary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: FrekText.base.copyWith(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(subtitle, style: FrekText.faint.copyWith(fontSize: 11)),
                  ],
                ),
              ),
              if (busy)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 1.5, color: FrekColors.accent),
                )
              else
                const Icon(Icons.arrow_forward_rounded, size: 15, color: FrekColors.textTertiary),
            ],
          ),
        ),
      ),
    );
  }
}
