import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frek_irc/data/models.dart';
import 'package:frek_irc/irc/sasl.dart';
import 'package:frek_irc/state/app_controller.dart';
import 'package:frek_irc/ui/theme.dart';

Future<void> showNetworkEditor(
  BuildContext context,
  WidgetRef ref, {
  NetworkRecord? record,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (context) => _NetworkEditorDialog(record: record),
  );
}

Future<void> showSettingsDialog(BuildContext context, WidgetRef ref) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (context) => const _ConnectionsDialog(),
  );
}

class _NetworkEditorDialog extends ConsumerStatefulWidget {
  const _NetworkEditorDialog({this.record});

  final NetworkRecord? record;

  @override
  ConsumerState<_NetworkEditorDialog> createState() => _NetworkEditorDialogState();
}

class _NetworkEditorDialogState extends ConsumerState<_NetworkEditorDialog> {
  late final TextEditingController _name;
  late final TextEditingController _host;
  late final TextEditingController _port;
  late final TextEditingController _nick;
  late final TextEditingController _altNick;
  late final TextEditingController _realName;
  late final TextEditingController _saslAccount;
  late final TextEditingController _password;
  late final TextEditingController _channels;
  late final TextEditingController _newChannel;

  late bool _tls;
  late bool _allowInvalidCert;
  late bool _autoConnect;
  late SaslMechanism _mechanism;
  bool _hasStoredPassword = false;
  bool _saving = false;
  String? _error;

  bool get _isNew => widget.record == null;

  @override
  void initState() {
    super.initState();
    final record = widget.record;
    _name = TextEditingController(text: record?.name ?? '');
    _host = TextEditingController(text: record?.host ?? 'irc.libera.chat');
    _port = TextEditingController(text: '${record?.port ?? 6697}');
    _nick = TextEditingController(text: record?.nick ?? '');
    _altNick = TextEditingController(text: record?.altNick ?? '');
    _realName = TextEditingController(text: record?.realName ?? '');
    _saslAccount = TextEditingController(text: record?.saslAccount ?? '');
    _password = TextEditingController();
    _channels = TextEditingController();
    _newChannel = TextEditingController();
    _tls = record?.tls ?? true;
    _allowInvalidCert = record?.allowInvalidCertificate ?? false;
    _autoConnect = record?.autoConnect ?? true;
    _mechanism = record?.saslMechanism ?? SaslMechanism.plain;
    if (record != null) {
      Future<void>.microtask(() async {
        final has = await ref.read(appControllerProvider.notifier).hasPassword(record.id);
        if (mounted) setState(() => _hasStoredPassword = has);
      });
    }
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _host,
      _port,
      _nick,
      _altNick,
      _realName,
      _saslAccount,
      _password,
      _channels,
      _newChannel,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    NetworkView? network;
    if (widget.record != null) {
      for (final item in state.networks) {
        if (item.record.id == widget.record!.id) network = item;
      }
    }

    return Dialog(
      insetPadding: const EdgeInsets.all(32),
      backgroundColor: Colors.transparent,
      child: Container(
        width: 640,
        constraints: const BoxConstraints(maxHeight: 760),
        decoration: BoxDecoration(
          color: FrekColors.surfaceHigh,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: FrekColors.borderStrong),
          boxShadow: const [BoxShadow(color: Color(0x77000000), blurRadius: 40, offset: Offset(0, 20))],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 14, 12),
              child: Row(
                children: [
                  Icon(
                    _isNew ? Icons.add_link_rounded : Icons.tune_rounded,
                    size: 17,
                    color: FrekColors.accent,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    _isNew ? 'New network' : 'Edit ${widget.record!.name}',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, size: 16),
                    color: FrekColors.textTertiary,
                  ),
                ],
              ),
            ),
            const Divider(),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 16, 22, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _SectionLabel('SERVER'),
                    _Field(label: 'Name', controller: _name, hint: 'Libera.Chat'),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(flex: 3, child: _Field(label: 'Host', controller: _host, hint: 'irc.libera.chat')),
                        const SizedBox(width: 12),
                        Expanded(flex: 1, child: _Field(label: 'Port', controller: _port, hint: '6697')),
                      ],
                    ),
                    const SizedBox(height: 4),
                    _ToggleRow(
                      label: 'Use TLS',
                      subtitle: 'Required for 6697. Plain text is only for local bouncers.',
                      value: _tls,
                      onChanged: (value) => setState(() => _tls = value),
                    ),
                    _ToggleRow(
                      label: 'Accept self-signed certificates',
                      subtitle: 'Disables validation for this network only. Use with care.',
                      value: _allowInvalidCert,
                      enabled: _tls,
                      onChanged: (value) => setState(() => _allowInvalidCert = value),
                    ),
                    const SizedBox(height: 16),
                    const _SectionLabel('IDENTITY'),
                    Row(
                      children: [
                        Expanded(child: _Field(label: 'Nick', controller: _nick, hint: 'yournick')),
                        const SizedBox(width: 12),
                        Expanded(child: _Field(label: 'Alt nick', controller: _altNick, hint: 'optional')),
                      ],
                    ),
                    _Field(
                      label: 'Real name',
                      controller: _realName,
                      hint: 'Shown in /whois',
                    ),
                    const SizedBox(height: 16),
                    const _SectionLabel('AUTHENTICATION'),
                    _Field(
                      label: 'SASL account',
                      controller: _saslAccount,
                      hint: 'Leave empty to skip SASL',
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: _Field(
                            label: _hasStoredPassword
                                ? 'Password (saved in keychain)'
                                : 'Password',
                            controller: _password,
                            hint: _hasStoredPassword ? 'unchanged' : 'keychain',
                            obscure: true,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _MechanismPicker(
                            value: _mechanism,
                            onChanged: (value) => setState(() => _mechanism = value),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const _SectionLabel('CHANNELS'),
                    if (_isNew)
                      _Field(
                        label: 'Channels to join',
                        controller: _channels,
                        hint: '#frek-irc, #flutter',
                      )
                    else ...[
                      if (network != null && network.record.id == widget.record!.id)
                        for (final channel in ref
                            .read(appControllerProvider.notifier)
                            .runtimeFor(widget.record!.id)
                            ?.channels ??
                            const <ChannelRecord>[])
                          _ChannelRow(
                            channel: channel,
                            onToggle: (value) async {
                              await ref.read(appControllerProvider.notifier).setChannelAutoJoin(
                                    widget.record!.id,
                                    channel.id,
                                    value,
                                  );
                              setState(() {});
                            },
                            onRemove: () async {
                              await ref
                                  .read(appControllerProvider.notifier)
                                  .removeChannel(widget.record!.id, channel.id);
                              setState(() {});
                            },
                          ),
                      Row(
                        children: [
                          Expanded(
                            child: _Field(label: 'Add channel', controller: _newChannel, hint: '#channel'),
                          ),
                          const SizedBox(width: 8),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: TextButton(
                              onPressed: () async {
                                final name = _newChannel.text.trim();
                                if (name.isEmpty) return;
                                await ref
                                    .read(appControllerProvider.notifier)
                                    .addChannel(widget.record!.id, name);
                                _newChannel.clear();
                                setState(() {});
                              },
                              child: const Text('Add'),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    _ToggleRow(
                      label: 'Connect automatically',
                      subtitle: 'Reconnect with backoff and rejoin channels on launch.',
                      value: _autoConnect,
                      onChanged: (value) => setState(() => _autoConnect = value),
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          _error!,
                          style: const TextStyle(color: FrekColors.danger, fontSize: 11.5),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
              child: Row(
                children: [
                  if (!_isNew)
                    TextButton(
                      onPressed: () => _remove(context),
                      style: TextButton.styleFrom(foregroundColor: FrekColors.danger),
                      child: const Text('Remove network'),
                    ),
                  const Spacer(),
                  TextButton(
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _saving ? null : () => _save(context),
                    style: FilledButton.styleFrom(
                      backgroundColor: FrekColors.accent,
                      foregroundColor: const Color(0xFF062824),
                      visualDensity: VisualDensity.compact,
                    ),
                    child: Text(_saving ? 'Saving…' : 'Save'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save(BuildContext context) async {
    final host = _host.text.trim();
    final nick = _nick.text.trim();
    if (host.isEmpty) {
      setState(() => _error = 'Host is required.');
      return;
    }
    if (nick.isEmpty) {
      setState(() => _error = 'A nick is required.');
      return;
    }
    final port = int.tryParse(_port.text.trim()) ?? ( _tls ? 6697 : 6667);
    setState(() {
      _saving = true;
      _error = null;
    });
    final controller = ref.read(appControllerProvider.notifier);
    final password = _password.text.isEmpty ? null : _password.text;

    if (_isNew) {
      final record = await controller.addNetwork(
        name: _name.text.trim(),
        host: host,
        port: port,
        tls: _tls,
        allowInvalidCertificate: _allowInvalidCert,
        nick: nick,
        altNick: _altNick.text.trim().isEmpty ? null : _altNick.text.trim(),
        realName: _realName.text.trim().isEmpty ? null : _realName.text.trim(),
        saslAccount: _saslAccount.text.trim().isEmpty ? null : _saslAccount.text.trim(),
        saslMechanism: _mechanism,
        password: password,
        autoConnect: _autoConnect,
        connectNow: true,
      );
      final channels = _channels.text
          .split(RegExp(r'[,\s]+'))
          .where((value) => value.trim().isNotEmpty)
          .toList();
      for (final channel in channels) {
        await controller.addChannel(record.id, channel.trim());
      }
    } else {
      final record = widget.record!.copyWith(
        name: _name.text.trim().isEmpty ? host : _name.text.trim(),
        host: host,
        port: port,
        tls: _tls,
        allowInvalidCertificate: _allowInvalidCert,
        nick: nick,
        altNick: _altNick.text.trim().isEmpty ? '' : _altNick.text.trim(),
        realName: _realName.text.trim().isEmpty ? '' : _realName.text.trim(),
        saslAccount: _saslAccount.text.trim().isEmpty ? '' : _saslAccount.text.trim(),
        saslMechanism: _mechanism,
        autoConnect: _autoConnect,
      );
      await controller.updateNetwork(record, password: password, reconnect: _autoConnect);
    }
    if (context.mounted) Navigator.pop(context);
  }

  Future<void> _remove(BuildContext context) async {
    final record = widget.record;
    if (record == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove network?'),
        content: Text('${record.name} and its local archive will be deleted.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: FrekColors.danger),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(appControllerProvider.notifier).removeNetwork(record.id);
    if (context.mounted) Navigator.pop(context);
  }
}

class _ConnectionsDialog extends ConsumerWidget {
  const _ConnectionsDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);

    return Dialog(
      insetPadding: const EdgeInsets.all(40),
      backgroundColor: Colors.transparent,
      child: Container(
        width: 560,
        constraints: const BoxConstraints(maxHeight: 640),
        decoration: BoxDecoration(
          color: FrekColors.surfaceHigh,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: FrekColors.borderStrong),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
              child: Row(
                children: [
                  const Icon(Icons.tune_rounded, size: 17, color: FrekColors.accent),
                  const SizedBox(width: 10),
                  const Text('Connections', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, size: 16),
                    color: FrekColors.textTertiary,
                  ),
                ],
              ),
            ),
            const Divider(),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 6),
                children: [
                  for (final network in state.networks)
                    _ConnectionRow(network: network),
                  if (state.networks.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Center(
                        child: Text('No networks configured', style: FrekText.faint),
                      ),
                    ),
                ],
              ),
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
              child: Row(
                children: [
                  Icon(
                    state.secureStorageAvailable ? Icons.lock_outline_rounded : Icons.lock_open_rounded,
                    size: 13,
                    color: state.secureStorageAvailable ? FrekColors.online : FrekColors.mention,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      state.secureStorageAvailable
                          ? 'SASL passwords are stored in the macOS keychain'
                          : 'Keychain unavailable — passwords live for this session only',
                      style: FrekText.faint.copyWith(fontSize: 10.5),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: () => showNetworkEditor(context, ref),
                    icon: const Icon(Icons.add_rounded, size: 14),
                    label: const Text('Add network'),
                    style: FilledButton.styleFrom(
                      backgroundColor: FrekColors.accent,
                      foregroundColor: const Color(0xFF062824),
                      visualDensity: VisualDensity.compact,
                    ),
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

class _ConnectionRow extends ConsumerWidget {
  const _ConnectionRow({required this.network});

  final NetworkView network;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(appControllerProvider.notifier);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        decoration: BoxDecoration(
          color: FrekColors.surface,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: FrekColors.border),
        ),
        child: Row(
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: network.isConnected ? FrekColors.online : FrekColors.idle,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    network.record.name,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                  Text(
                    '${network.record.endpointLabel} · ${network.record.nick}'
                    '${network.record.saslAccount == null ? '' : ' · SASL'}',
                    style: FrekText.faint.copyWith(fontSize: 10.5),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () => network.isConnected
                  ? controller.disconnectNetwork(network.record.id)
                  : controller.connectNetwork(network.record.id),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                foregroundColor: network.isConnected ? FrekColors.textSecondary : FrekColors.accent,
              ),
              child: Text(network.isConnected ? 'Disconnect' : 'Connect'),
            ),
            IconButton(
              tooltip: 'Edit',
              onPressed: () => showNetworkEditor(context, ref, record: network.record),
              icon: const Icon(Icons.edit_outlined, size: 14),
              color: FrekColors.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}

class AddChannelDialog extends ConsumerStatefulWidget {
  const AddChannelDialog({super.key, required this.networkId});

  final String networkId;

  @override
  ConsumerState<AddChannelDialog> createState() => _AddChannelDialogState();
}

class _AddChannelDialogState extends ConsumerState<AddChannelDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Join a channel'),
      content: SizedBox(
        width: 340,
        child: TextField(
          controller: _controller,
          autofocus: true,
          style: const TextStyle(fontSize: 13),
          onSubmitted: (_) => _join(),
          decoration: const InputDecoration(hintText: '#channel or channel'),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: FrekColors.accent,
            foregroundColor: const Color(0xFF062824),
          ),
          onPressed: _join,
          child: const Text('Join'),
        ),
      ],
    );
  }

  Future<void> _join() async {
    final name = _controller.text.trim();
    if (name.isEmpty) return;
    final controller = ref.read(appControllerProvider.notifier);
    final normalized = name.startsWith('#') ? name : '#$name';
    await controller.addChannel(widget.networkId, normalized);
    await controller.sendMessage('/join $normalized');
    if (!mounted) return;
    Navigator.pop(context);
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, top: 2),
      child: Text(text, style: FrekText.sectionLabel),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.controller,
    this.hint,
    this.obscure = false,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;
  final bool obscure;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: FrekText.faint.copyWith(fontSize: 10.5)),
          const SizedBox(height: 3),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: FrekColors.surface,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: FrekColors.borderStrong),
            ),
            child: TextField(
              controller: controller,
              obscureText: obscure,
              style: const TextStyle(fontSize: 12.5),
              decoration: InputDecoration(hintText: hint),
            ),
          ),
        ],
      ),
    );
  }
}

class _MechanismPicker extends StatelessWidget {
  const _MechanismPicker({required this.value, required this.onChanged});

  final SaslMechanism value;
  final ValueChanged<SaslMechanism> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Mechanism', style: FrekText.faint.copyWith(fontSize: 10.5)),
          const SizedBox(height: 3),
          Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: FrekColors.surface,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: FrekColors.borderStrong),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<SaslMechanism>(
                value: value,
                isExpanded: true,
                dropdownColor: FrekColors.surfaceHigh,
                style: const TextStyle(fontSize: 12.5, color: FrekColors.text),
                items: const [
                  DropdownMenuItem(value: SaslMechanism.plain, child: Text('PLAIN')),
                  DropdownMenuItem(value: SaslMechanism.external, child: Text('EXTERNAL')),
                ],
                onChanged: (next) {
                  if (next != null) onChanged(next);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.label,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  final String label;
  final String subtitle;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    color: enabled ? FrekColors.text : FrekColors.textTertiary,
                  ),
                ),
                Text(subtitle, style: FrekText.faint.copyWith(fontSize: 10)),
              ],
            ),
          ),
          Transform.scale(
            scale: 0.75,
            child: Switch(
              value: value,
              onChanged: enabled ? onChanged : null,
              activeThumbColor: FrekColors.accent,
              activeTrackColor: FrekColors.accent.withValues(alpha: 0.35),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChannelRow extends StatelessWidget {
  const _ChannelRow({required this.channel, required this.onToggle, required this.onRemove});

  final ChannelRecord channel;
  final ValueChanged<bool> onToggle;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
      decoration: BoxDecoration(
        color: FrekColors.surface,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: FrekColors.border),
      ),
      child: Row(
        children: [
          const Icon(Icons.tag_rounded, size: 12, color: FrekColors.textTertiary),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              channel.name.replaceFirst('#', ''),
              style: const TextStyle(fontSize: 12),
            ),
          ),
          Text('auto-join', style: FrekText.faint.copyWith(fontSize: 9.5)),
          Transform.scale(
            scale: 0.6,
            child: Switch(
              value: channel.autoJoin,
              onChanged: onToggle,
              activeThumbColor: FrekColors.accent,
              activeTrackColor: FrekColors.accent.withValues(alpha: 0.35),
            ),
          ),
          IconButton(
            onPressed: onRemove,
            icon: const Icon(Icons.close_rounded, size: 13),
            color: FrekColors.textTertiary,
            tooltip: 'Remove from auto-join',
          ),
        ],
      ),
    );
  }
}
