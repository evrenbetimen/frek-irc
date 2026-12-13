import 'package:frek_irc/script/msl_ast.dart';
import 'package:frek_irc/script/msl_gui.dart';
import 'package:frek_irc/script/msl_host.dart';
import 'package:frek_irc/script/msl_parser.dart';
import 'package:frek_irc/script/msl_runtime.dart';
import 'package:frek_irc/script/msl_sockets.dart';

class FakeMslHost extends MslHost {
  FakeMslHost();

  final List<String> raw = <String>[];
  final List<String> messages = <String>[];
  final List<String> actions = <String>[];
  final List<String> notices = <String>[];
  final List<String> ctcp = <String>[];
  final List<String> echoes = <String>[];
  final List<String> joins = <String>[];
  final List<String> parts = <String>[];
  final List<String> kicks = <String>[];
  final List<String> modes = <String>[];
  final List<String> topics = <String>[];
  final List<String> nickChanges = <String>[];
  final List<String> awayStates = <String>[];
  final List<String> whoisRequests = <String>[];
  final List<String> quits = <String>[];
  final Map<String, String> files = <String, String>{};
  final Map<String, List<String>> channelMembers = <String, List<String>>{
    '#frek-irc': ['frek', '@alice', '+bob', 'carol'],
    '#flutter': ['frek', 'dave'],
  };
  final Map<String, String> channelTopics = <String, String>{
    '#frek-irc': 'Phase 1 · IRCv3 engine',
  };
  final Map<String, String> channelModeMap = <String, String>{
    '#frek-irc': '+nt',
  };

  @override
  String myNick = 'frek';
  @override
  String networkName = 'Libera.Chat';
  @override
  String serverName = 'irc.libera.chat';
  @override
  int serverPort = 6697;
  @override
  String? activeWindow = '#frek-irc';
  @override
  bool activeWindowIsChannel = true;

  List<String> get chatLines => messages;

  @override
  List<String> channels() => channelMembers.keys.toList();

  @override
  List<String> members(String channel) => channelMembers[channel] ?? const [];

  @override
  bool isOnChannel(String channel, String nick) {
    final list = channelMembers[channel];
    if (list == null) return false;
    return list.any((member) => member.replaceAll(RegExp(r'^[~&@%+]+'), '') == nick);
  }

  @override
  bool isOp(String channel, String nick) {
    final list = channelMembers[channel];
    if (list == null) return false;
    return list.any((member) => member.startsWith('@') && member.substring(1) == nick);
  }

  @override
  List<String> channelsWithNick(String nick) {
    return channelMembers.entries
        .where((entry) => isOnChannel(entry.key, nick))
        .map((entry) => entry.key)
        .toList();
  }

  @override
  String topic(String channel) => channelTopics[channel] ?? '';

  @override
  String channelModes(String channel) => channelModeMap[channel] ?? '';

  @override
  String? account(String nick) => nick == 'alice' ? 'alice' : null;

  @override
  String addressOf(String nick) => '$nick!~$nick@example.org';

  @override
  void sendRaw(String line) => raw.add(line);

  @override
  void sendMessage(String target, String text) => messages.add('$target|$text');

  @override
  void sendAction(String target, String text) => actions.add('$target|$text');

  @override
  void sendNotice(String target, String text) => notices.add('$target|$text');

  @override
  void sendCtcp(String target, String type, [String? argument]) =>
      ctcp.add('$target|$type|${argument ?? ''}');

  @override
  void join(String channel) => joins.add(channel);

  @override
  void part(String channel, [String? reason]) => parts.add('$channel|${reason ?? ''}');

  @override
  void kick(String channel, String nick, [String? reason]) =>
      kicks.add('$channel|$nick|${reason ?? ''}');

  @override
  void setMode(String target, String modes) => this.modes.add('$target|$modes');

  @override
  void setTopic(String channel, String topic) => topics.add('$channel|$topic');

  @override
  void changeNick(String nick) => nickChanges.add(nick);

  @override
  void setAway([String? message]) => awayStates.add(message ?? '');

  @override
  void whois(String nick) => whoisRequests.add(nick);

  @override
  void quit([String? reason]) => quits.add(reason ?? '');

  @override
  void hop(String channel) => parts.add('$channel|hop');

  @override
  void echo(String text, {String? window}) => echoes.add(text);

  @override
  void clearWindow(String? window) {}

  @override
  void closeWindow(String? window) {}

  @override
  String? readScriptFile(String name, {int? line}) {
    final content = files[name];
    if (content == null) return null;
    if (line == null) return content;
    final lines = content.split('\n');
    if (line <= 0 || line > lines.length) return '';
    return lines[line - 1];
  }

  @override
  bool writeScriptFile(String name, String text, {bool append = false, bool clear = false}) {
    if (name.contains('..')) return false;
    final existing = clear || !append ? '' : (files[name] ?? '');
    files[name] = existing.isEmpty ? text : '$existing\n$text';
    return true;
  }

  @override
  List<String> listScriptFiles() => files.keys.toList();

  final List<String> dccRequests = <String>[];

  @override
  String dccCommand(String action, List<String> arguments) {
    dccRequests.add('$action ${arguments.join(' ')}'.trim());
    return '';
  }

  @override
  void debug(String script, String message) {}

  // ---------------------------------------------------------------------------
  // Custom windows, dialogs and sockets
  // ---------------------------------------------------------------------------

  final Map<String, MslScriptWindow> windows = <String, MslScriptWindow>{};
  final Map<String, MslDialogInstance> dialogs = <String, MslDialogInstance>{};
  List<MslScript> scripts = const <MslScript>[];
  String? activeScriptWindowName;

  /// What the person answers to the "allow network access" prompt.
  bool allowSockets = true;
  bool socketsEnabled = true;
  int socketPrompts = 0;

  MslSocketManager? socketManager;

  @override
  List<MslScriptWindow> scriptWindows() => windows.values.toList();

  @override
  MslScriptWindow? scriptWindow(String name) => windows[name.toLowerCase()];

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
  }) {
    final key = name.toLowerCase();
    final window = windows[key];
    if (window != null) {
      window.kind = kind;
      if (title != null) window.title = title;
      window.hidden = hidden;
      window.minimized = minimized;
      return window;
    }
    final created = MslScriptWindow(
      name: key,
      kind: kind,
      title: title ?? key,
      hidden: hidden,
      minimized: minimized,
      associated: associated,
      x: x ?? 80,
      y: y ?? 80,
      w: w ?? 460,
      h: h ?? 320,
      scriptId: scriptId,
      scriptName: scriptName,
    );
    windows[key] = created;
    return created;
  }

  @override
  void scriptWindowChanged(MslScriptWindow window) => windows[window.name.toLowerCase()] = window;

  @override
  void closeScriptWindow(String name) => windows.remove(name.toLowerCase());

  @override
  String? get activeScriptWindow => activeScriptWindowName;

  @override
  void activateScriptWindow(String name) => activeScriptWindowName = name.toLowerCase();

  @override
  bool loadDialogTable(String table) {
    final wanted = table.toLowerCase();
    return scripts.any(
      (script) => script.dialogs.any((dialog) => dialog.name.toLowerCase() == wanted),
    );
  }

  @override
  List<String> dialogTables() => [
        for (final script in scripts)
          for (final dialog in script.dialogs) dialog.name,
      ];

  @override
  List<MslDialogInstance> openDialogs() => dialogs.values.toList();

  @override
  MslDialogInstance? openDialogInstance(String name) => dialogs[name.toLowerCase()];

  @override
  MslDialogInstance? showDialogInstance({
    required String table,
    String? asName,
    bool modal = false,
    String scriptId = '',
    String scriptName = 'script',
  }) {
    MslDialogLayout? layout;
    for (final script in scripts) {
      for (final dialog in script.dialogs) {
        if (dialog.name.toLowerCase() == table.toLowerCase()) layout = dialog;
      }
    }
    if (layout == null) return null;
    final name = (asName == null || asName.isEmpty) ? layout.name : asName;
    final instance = MslDialogInstance(
      layout: layout.copyFor(name),
      modal: modal,
      openedAt: DateTime.now(),
    );
    dialogs[name.toLowerCase()] = instance;
    return instance;
  }

  @override
  void dialogChanged(MslDialogInstance dialog) => dialogs[dialog.name.toLowerCase()] = dialog;

  @override
  void closeDialogInstance(String name) => dialogs.remove(name.toLowerCase());

  @override
  MslSocketManager get scriptSockets => socketManager ??= MslSocketManager(
        allowed: () => socketsEnabled,
        authorize: (scriptName) async {
          socketPrompts++;
          return allowSockets;
        },
        dispatch: (event) => onSocketEvent?.call(event),
        log: (level, script, message) => socketLog.add('${level.name}: $message'),
        onChanged: () {},
      );

  void Function(MslEvent event)? onSocketEvent;
  final List<String> socketLog = <String>[];

  /// `/sockread` fills a global rather than a per-context variable in tests.
  final Map<String, String> sockVars = <String, String>{};
}

/// Loads a script and drives it like the app does.
class ScriptHarness {
  ScriptHarness({String source = '', String name = 'test.mrc'}) {
    runtime = MslRuntime(host: host, log: log);
    if (source.isNotEmpty) load(source, name: name);
  }

  final FakeMslHost host = FakeMslHost();
  final MslDebugLog log = MslDebugLog();
  late final MslRuntime runtime;

  MslScript load(String source, {String name = 'test.mrc', bool enabled = true}) {
    final parser = MslParser(scriptId: name, scriptName: name);
    final parsed = parser.parse(source);
    final script = MslScript(id: name, name: name, source: source, enabled: enabled)
      ..events.addAll(parsed.events)
      ..aliases.addAll(parsed.aliases)
      ..dialogs.addAll(parsed.dialogs)
      ..issues.addAll(parsed.issues);
    runtime.load([script]);
    host.scripts = runtime.scripts;
    host.onSocketEvent ??= runtime.dispatch;
    return script;
  }

  void add(MslScript script) {
    runtime.load([...runtime.scripts, script]);
  }

  MslDispatchResult fire(
    String event, {
    String text = '',
    String? channel = '#frek-irc',
    String nick = 'bob',
    String? target,
    String address = 'bob!~bob@example.org',
    Map<String, String> fields = const {},
    bool input = false,
  }) {
    return runtime.dispatch(MslEvent(
      name: event,
      nick: nick,
      text: text,
      channel: channel,
      target: target ?? channel,
      address: address,
      fields: fields,
      level: '1',
    ));
  }

  void dispose() => runtime.dispose();
}

/// Builds the event shape the runtime dispatches for a surface event.
MslEvent testEvent({
  required String name,
  String nick = '',
  String text = '',
  String? channel,
  String? target,
  Map<String, String> fields = const <String, String>{},
}) {
  return MslEvent(
    name: name,
    nick: nick,
    text: text,
    channel: channel,
    target: target,
    fields: fields,
  );
}
