/// The boundary between the interpreter and the app.
///
/// The interpreter never touches widgets, sockets or files directly: it asks the
/// host, which is what keeps scripts sandboxed.
library;

import 'msl_gui.dart';
import 'msl_sockets.dart';

class MslEvent {
  const MslEvent({
    required this.name,
    required this.nick,
    this.level = '1',
    this.text = '',
    this.channel,
    this.target,
    this.address = '',
    this.account,
    this.fields = const <String, String>{},
    this.isSelf = false,
  });

  /// TEXT, ACTION, NOTICE, JOIN, PART, QUIT, NICK, KICK, MODE, TOPIC, CONNECT,
  /// DISCONNECT, START, INPUT, OPEN.
  final String name;
  final String nick;
  final String level;
  final String text;
  final String? channel;
  final String? target;
  final String address;
  final String? account;
  final Map<String, String> fields;
  final bool isSelf;
}

enum MslLogLevel { trace, info, warning, error }

class MslLogEntry {
  const MslLogEntry({
    required this.time,
    required this.level,
    required this.script,
    required this.message,
  });

  final DateTime time;
  final MslLogLevel level;
  final String script;
  final String message;

  String format() {
    final stamp = time.toLocal().toIso8601String().substring(11, 19);
    return '$stamp ${level.name.toUpperCase().padRight(7)} $script: $message';
  }
}

/// Bounded, observable log surfaced by the Scripts page.
class MslDebugLog {
  MslDebugLog({this.capacity = 400});

  final int capacity;
  final List<MslLogEntry> entries = <MslLogEntry>[];
  void Function()? onChanged;
  bool enabled = true;

  void add(MslLogLevel level, String script, String message) {
    if (!enabled) return;
    entries.add(MslLogEntry(
      time: DateTime.now(),
      level: level,
      script: script,
      message: message,
    ));
    if (entries.length > capacity) {
      entries.removeRange(0, entries.length - capacity);
    }
    onChanged?.call();
  }

  void clear() {
    entries.clear();
    onChanged?.call();
  }
}

abstract class MslHost {
  String get myNick;
  String get networkName;
  String get serverName;
  int get serverPort;

  /// Channel or nick of the window the person is looking at.
  String? get activeWindow;
  bool get activeWindowIsChannel;

  List<String> channels();
  List<String> members(String channel);
  bool isOnChannel(String channel, String nick);
  bool isOp(String channel, String nick);
  List<String> channelsWithNick(String nick);
  String topic(String channel);
  String channelModes(String channel);
  String? account(String nick);
  String addressOf(String nick);

  void sendRaw(String line);
  void sendMessage(String target, String text);
  void sendAction(String target, String text);
  void sendNotice(String target, String text);
  void sendCtcp(String target, String type, [String? argument]);
  void join(String channel);
  void part(String channel, [String? reason]);
  void kick(String channel, String nick, [String? reason]);
  void setMode(String target, String modes);
  void setTopic(String channel, String topic);
  void changeNick(String nick);
  void setAway([String? message]);
  void whois(String nick);
  void quit([String? reason]);
  void hop(String channel);
  void echo(String text, {String? window});
  void clearWindow(String? window);
  void closeWindow(String? window);

  /// Script files live under the app data directory; the host resolves and
  /// sandboxes them.
  String? readScriptFile(String name, {int? line});
  bool writeScriptFile(String name, String text, {bool append = false, bool clear = false});
  List<String> listScriptFiles();

  /// Drives DCC from scripts (`/dcc send|get|list|close`); returns feedback
  /// to echo, or an empty string.
  String dccCommand(String action, List<String> arguments) => '';

  void debug(String script, String message);

  // ---------------------------------------------------------------------------
  // Custom windows (`/window`, `/aline`, `$window`). Hosts that cannot render
  // them fall back to echoing into the active window.
  // ---------------------------------------------------------------------------

  List<MslScriptWindow> scriptWindows() => const <MslScriptWindow>[];

  MslScriptWindow? scriptWindow(String name) => null;

  /// Creates (or returns) a window. Null means "not supported here".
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
      null;

  /// Called after every mutation so the UI can repaint.
  void scriptWindowChanged(MslScriptWindow window) {}

  void closeScriptWindow(String name) {}

  String? get activeScriptWindow => null;

  void activateScriptWindow(String name) {}

  // ---------------------------------------------------------------------------
  // Dialogs (`/dialog`, `did`, `$dialog`, `$did`).
  // ---------------------------------------------------------------------------

  bool loadDialogTable(String table) => false;

  List<String> dialogTables() => const <String>[];

  List<MslDialogInstance> openDialogs() => const <MslDialogInstance>[];

  MslDialogInstance? openDialogInstance(String name) => null;

  /// Shows a dialog built from a loaded table. Null means the table is unknown.
  MslDialogInstance? showDialogInstance({
    required String table,
    String? asName,
    bool modal = false,
    String scriptId = '',
    String scriptName = 'script',
  }) =>
      null;

  void dialogChanged(MslDialogInstance dialog) {}

  void closeDialogInstance(String name) {}

  // ---------------------------------------------------------------------------
  // Script sockets (`/sockopen`, `on SOCKREAD`). Off unless the person allows
  // scripts to open connections.
  // ---------------------------------------------------------------------------

  MslSocketManager? get scriptSockets => null;
}
