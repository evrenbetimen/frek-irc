/// Binds the mSL interpreter to one live network inside the app.
library;

import 'dart:async';

import 'package:frek_irc/data/models.dart';
import 'package:frek_irc/script/msl_gui.dart';
import 'package:frek_irc/script/msl_host.dart';
import 'package:frek_irc/script/msl_sockets.dart';
import 'package:frek_irc/state/app_controller.dart';

/// A sandboxed view of one network: identifiers read the controller's state and
/// every action goes out through that network's client.
class NetworkScriptHost extends MslHost {
  NetworkScriptHost(this.controller, this.networkId);

  final AppController controller;
  final String networkId;

  NetworkRuntime? get _runtime => controller.networkRuntime(networkId);

  @override
  String get myNick {
    final runtime = _runtime;
    if (runtime == null) return '';
    return runtime.currentNick.isEmpty ? runtime.record.nick : runtime.currentNick;
  }

  @override
  String get networkName {
    final runtime = _runtime;
    if (runtime == null) return '';
    return runtime.networkName ?? runtime.record.name;
  }

  @override
  String get serverName {
    final runtime = _runtime;
    if (runtime == null) return '';
    return runtime.serverName.isEmpty ? runtime.record.host : runtime.serverName;
  }

  @override
  int get serverPort => _runtime?.record.port ?? 6697;

  @override
  String? get activeWindow {
    final selection = controller.currentSelection;
    if (selection == null || selection.networkId != networkId) return null;
    return selection.target;
  }

  @override
  bool get activeWindowIsChannel {
    final window = activeWindow;
    return window != null && _isChannel(window);
  }

  static bool _isChannel(String name) =>
      name.startsWith('#') || name.startsWith('&') || name.startsWith('+') || name.startsWith('!');

  TargetRuntime? _target(String name) => _runtime?.targets[name.toLowerCase()];

  List<TargetRuntime> get _channelTargets {
    final runtime = _runtime;
    if (runtime == null) return const <TargetRuntime>[];
    return runtime.targets.values.where((target) => target.isChannel).toList();
  }

  @override
  List<String> channels() => _channelTargets.map((target) => target.name).toList();

  @override
  List<String> members(String channel) {
    final target = _target(channel);
    if (target == null) return const <String>[];
    return [for (final member in target.members) '${_prefix(member)}${member.nick}'];
  }

  static String _prefix(IrcMemberSnapshot member) {
    if (member.modes.contains('q')) return '~';
    if (member.modes.contains('a')) return '&';
    if (member.modes.contains('o')) return '@';
    if (member.modes.contains('h')) return '%';
    if (member.modes.contains('v')) return '+';
    return '';
  }

  static String _bare(String nick) => nick.replaceFirst(RegExp(r'^[~&@%+]+'), '');

  @override
  bool isOnChannel(String channel, String nick) {
    if (nick.toLowerCase() == myNick.toLowerCase()) return _target(channel)?.joined ?? false;
    final target = _target(channel);
    if (target == null) return false;
    return target.members.any((member) => member.nick.toLowerCase() == _bare(nick).toLowerCase());
  }

  @override
  bool isOp(String channel, String nick) {
    final target = _target(channel);
    if (target == null) return false;
    final wanted = _bare(nick).toLowerCase();
    return target.members.any(
      (member) => member.nick.toLowerCase() == wanted && (member.isOp || member.modes.contains('a')),
    );
  }

  @override
  List<String> channelsWithNick(String nick) => [
        for (final target in _channelTargets)
          if (isOnChannel(target.name, nick)) target.name,
      ];

  @override
  String topic(String channel) => _target(channel)?.topic ?? '';

  @override
  String channelModes(String channel) {
    final target = _target(channel);
    if (target == null) return '';
    final modes = <String>{'n', 't'};
    if (target.topic.isNotEmpty) modes.add('t');
    return '+${(modes.toList()..sort()).join()}';
  }

  @override
  String? account(String nick) {
    final wanted = _bare(nick).toLowerCase();
    for (final target in _channelTargets) {
      for (final member in target.members) {
        if (member.nick.toLowerCase() == wanted) return member.account;
      }
    }
    return null;
  }

  @override
  String addressOf(String nick) {
    final bare = _bare(nick);
    final runtime = _runtime;
    final self = runtime == null ? '' : myNick;
    if (bare.toLowerCase() == self.toLowerCase()) return '$self!~${self.toLowerCase()}@frek/user';
    return '$bare!~${bare.toLowerCase()}@user/$bare';
  }

  @override
  void sendRaw(String line) => _runtime?.client?.raw(line);

  @override
  void sendMessage(String target, String text) {
    final runtime = _runtime;
    final client = runtime?.client;
    if (runtime == null || client == null) return;
    client.privmsg(target, text);
    controller.scriptNoteOutgoing(runtime.id, target, text);
  }

  @override
  void sendAction(String target, String text) {
    final runtime = _runtime;
    final client = runtime?.client;
    if (runtime == null || client == null) return;
    client.action(target, text);
    controller.scriptNoteOutgoing(runtime.id, target, text, kind: MessageKind.action);
  }

  @override
  void sendNotice(String target, String text) {
    final runtime = _runtime;
    final client = runtime?.client;
    if (runtime == null || client == null) return;
    client.notice(target, text);
    controller.scriptNoteOutgoing(runtime.id, target, text, kind: MessageKind.notice);
  }

  @override
  void sendCtcp(String target, String type, [String? argument]) {
    final body = argument == null || argument.isEmpty ? type : '$type $argument';
    _runtime?.client?.raw('PRIVMSG $target :\x01$body\x01');
  }

  @override
  void join(String channel) => _runtime?.client?.join(channel);

  @override
  void part(String channel, [String? reason]) =>
      _runtime?.client?.part(channel, reason: reason ?? '');

  @override
  void kick(String channel, String nick, [String? reason]) =>
      _runtime?.client?.kick(channel, _bare(nick), reason: reason ?? '');

  @override
  void setMode(String target, String modes) => _runtime?.client?.setMode(target, modes);

  @override
  void setTopic(String channel, String topic) => _runtime?.client?.setTopic(channel, topic);

  @override
  void changeNick(String nick) => _runtime?.client?.setNick(nick);

  @override
  void setAway([String? message]) => _runtime?.client?.away(message);

  @override
  void whois(String nick) => _runtime?.client?.whois(_bare(nick));

  @override
  void quit([String? reason]) => _runtime?.client?.quit(reason ?? 'Leaving');

  @override
  void hop(String channel) {
    final client = _runtime?.client;
    client?.part(channel, reason: 'hopping');
    client?.join(channel);
  }

  @override
  void echo(String text, {String? window}) =>
      controller.scriptEcho(networkId, text, window: window ?? activeWindow);

  @override
  void clearWindow(String? window) {
    final name = window ?? activeWindow;
    if (name != null) controller.clearTargetMessages(networkId, name);
  }

  @override
  void closeWindow(String? window) {
    final name = window ?? activeWindow;
    if (name != null) controller.closeTargetByName(networkId, name);
  }

  @override
  String? readScriptFile(String name, {int? line}) {
    final content = controller.scriptService.readFile(name);
    if (content == null) return null;
    if (line == null) return content;
    final lines = content.split('\n');
    if (line < 1 || line > lines.length) return '';
    return lines[line - 1];
  }

  @override
  bool writeScriptFile(String name, String text, {bool append = false, bool clear = false}) =>
      controller.scriptService.writeFile(name, text, append: append, clear: clear);

  @override
  List<String> listScriptFiles() => controller.scriptService.listFiles();

  @override
  String dccCommand(String action, List<String> arguments) {
    final controller = this.controller;
    switch (action) {
      case 'send':
        final reverse = arguments.isNotEmpty && arguments.first.startsWith('-');
        final rest = reverse ? arguments.sublist(1) : arguments;
        if (rest.length < 2) return 'usage: /dcc send [-r] <nick> <file>';
        unawaited(
          controller
              .sendDccFile(networkId, rest[0], rest.sublist(1).join(' '), reverse: reverse)
              .catchError((Object error) {
            controller.scriptEcho(networkId, 'dcc: $error');
            return throw error;
          }),
        );
        return 'dcc: offering ${rest.sublist(1).join(' ')} to ${rest[0]}';
      case 'get':
        if (arguments.length < 2) return 'usage: /dcc get <nick> <file>';
        final offer = controller.pendingDccOffer(
          networkId,
          arguments.first,
          arguments.sublist(1).join(' '),
        );
        if (offer == null) return 'dcc: no offer of ${arguments.sublist(1).join(' ')} from ${arguments.first}';
        unawaited(controller.acceptDcc(networkId, offer.id));
        return 'dcc: accepting ${offer.fileName} from ${offer.peer}';
      case 'list':
        final lines = controller.dccFor(networkId).describeActive();
        return lines.isEmpty ? 'dcc: no active transfers' : lines.join('\n');
      case 'close':
        final all = arguments.isEmpty || arguments.first == 'all';
        final id = arguments.isEmpty ? '' : arguments.first;
        final manager = controller.dccFor(networkId);
        for (final transfer in manager.transfers.toList()) {
          if (all || transfer.id == id) unawaited(manager.cancel(transfer.id));
        }
        return all ? 'dcc: cancelled every transfer' : 'dcc: cancelled $id';
      default:
        return 'usage: /dcc send|get|list|close';
    }
  }

  @override
  void debug(String script, String message) =>
      controller.scriptService.log.add(MslLogLevel.trace, script, message);

  // ---------------------------------------------------------------------------
  // Custom windows: the controller owns them so the workspace can render them.
  // ---------------------------------------------------------------------------

  @override
  List<MslScriptWindow> scriptWindows() => controller.scriptWindows;

  @override
  MslScriptWindow? scriptWindow(String name) => controller.scriptWindowNamed(name);

  @override
  MslScriptWindow? createScriptWindow({
    required String name,
    required MslWindowKind kind,
    String? title,
    bool hidden = false,
    bool minimized = false,
    String? associated,
    int? x,
    int? y,
    int? w,
    int? h,
    String scriptId = '',
    String scriptName = 'script',
  }) =>
      controller.scriptWindowCreate(
        name: name,
        kind: kind,
        title: title,
        hidden: hidden,
        minimized: minimized,
        associated: associated,
        x: x,
        y: y,
        w: w,
        h: h,
        scriptId: scriptId,
        scriptName: scriptName,
        networkId: networkId,
      );

  @override
  void scriptWindowChanged(MslScriptWindow window) => controller.scriptWindowMutated(window);

  @override
  void closeScriptWindow(String name) => controller.scriptWindowClose(name);

  @override
  String? get activeScriptWindow => controller.activeScriptWindowName;

  @override
  void activateScriptWindow(String name) => unawaited(controller.scriptWindowActivate(name));

  // ---------------------------------------------------------------------------
  // Dialogs
  // ---------------------------------------------------------------------------

  @override
  bool loadDialogTable(String table) => controller.scriptHasDialogTable(table);

  @override
  List<String> dialogTables() => controller.scriptDialogTables;

  @override
  List<MslDialogInstance> openDialogs() => controller.openScriptDialogs;

  @override
  MslDialogInstance? openDialogInstance(String name) => controller.scriptDialogNamed(name);

  @override
  MslDialogInstance? showDialogInstance({
    required String table,
    String? asName,
    bool modal = false,
    String scriptId = '',
    String scriptName = 'script',
  }) =>
      controller.scriptDialogOpen(
        table: table,
        asName: asName,
        modal: modal,
        scriptId: scriptId,
        scriptName: scriptName,
        networkId: networkId,
      );

  @override
  void dialogChanged(MslDialogInstance dialog) => controller.scriptDialogMutated(dialog);

  @override
  void closeDialogInstance(String name) => controller.scriptDialogClose(name);

  // ---------------------------------------------------------------------------
  // Script sockets
  // ---------------------------------------------------------------------------

  MslSocketManager? _sockets;

  @override
  MslSocketManager get scriptSockets => _sockets ??= _createSocketManager();

  MslSocketManager _createSocketManager() {
    final manager = MslSocketManager(
      allowed: () => controller.scriptSocketsEnabled,
      authorize: (scriptName) async {
        final granted = await controller.requestScriptSocketPermission(
          scriptName: scriptName,
          networkId: networkId,
          purpose: 'open network connections',
        );
        return granted;
      },
      dispatch: (event) => controller.dispatchScriptEvent(networkId, event),
      log: (level, script, message) => controller.scriptService.log.add(level, script, message),
      onChanged: controller.scriptSocketsChanged,
    );
    controller.registerScriptSockets(networkId, manager);
    return manager;
  }
}
