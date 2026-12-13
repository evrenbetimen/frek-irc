/// Script-owned TCP sockets: `/sockopen`, `/sockwrite`, `/sockread`,
/// `/sockclose`, `/socklisten`, `/sockaccept` and the `on SOCK*` events.
///
/// Off by default. Every script asks once, the person answers, and the answer
/// is remembered per script name for the session; the Preferences page lists
/// every open socket with a kill switch. No UDP, no file:// protocol.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'msl_host.dart';

class MslSocketInfo {
  MslSocketInfo({
    required this.name,
    required this.host,
    required this.port,
    required this.listening,
    required this.binary,
    required this.scriptName,
  });

  final String name;
  final String host;
  final int port;
  final bool listening;
  final bool binary;
  final String scriptName;

  int bytesIn = 0;
  int bytesOut = 0;
  int queuedConnections = 0;
  DateTime openedAt = DateTime.now();

  String get label => listening ? 'listening on $port' : '$host:$port';

  String get summary => '$label · ${bytesIn}B in · ${bytesOut}B out';
}

class _MslSocket {
  _MslSocket({
    required this.info,
    required this.socket,
    required this.binary,
  });

  final MslSocketInfo info;
  final Socket? socket;
  final bool binary;
  final List<int> buffer = <int>[];
  final StreamController<List<int>>? incoming = null;
  ServerSocket? server;
  final List<Socket> pending = <Socket>[];
  StreamSubscription<Uint8List>? subscription;
  bool closed = false;
}

/// Owns the sockets a script opens and turns their traffic into events.
class MslSocketManager {
  MslSocketManager({
    required this.authorize,
    required this.dispatch,
    required this.log,
    required this.allowed,
    this.onChanged,
  });

  /// Asks the person once per script; the answer is cached here.
  final Future<bool> Function(String scriptName) authorize;

  /// Feeds `SOCKOPEN`/`SOCKREAD`/`SOCKWRITE`/`SOCKCLOSE`/`SOCKLISTEN` back into
  /// the interpreter.
  final void Function(MslEvent event) dispatch;

  final void Function(MslLogLevel level, String script, String message) log;

  /// The Preferences switch: scripts may open connections at all.
  final bool Function() allowed;

  final void Function()? onChanged;

  final Map<String, _MslSocket> _sockets = <String, _MslSocket>{};
  final Map<String, bool> _granted = <String, bool>{};

  List<MslSocketInfo> get sockets =>
      _sockets.values.map((entry) => entry.info).toList(growable: false);

  bool get anyOpen => _sockets.isNotEmpty;

  MslSocketInfo? info(String name) => _sockets[_key(name)]?.info;

  /// True when the person allowed [scriptName] (asks on first use).
  Future<bool> ensureAllowed(String scriptName) async {
    if (!allowed()) {
      log(MslLogLevel.warning, scriptName, 'script sockets are off in Preferences');
      return false;
    }
    final cached = _granted[scriptName];
    if (cached != null) return cached;
    final granted = await authorize(scriptName);
    _granted[scriptName] = granted;
    log(
      granted ? MslLogLevel.info : MslLogLevel.warning,
      scriptName,
      granted ? 'network access granted' : 'network access denied',
    );
    return granted;
  }

  /// Re-asks on the next attempt, which is what the Preferences page does when
  /// the permission is revoked.
  void resetPermissions() => _granted.clear();

  static String _key(String name) => name.toLowerCase();

  Future<bool> open({
    required String name,
    required String host,
    required int port,
    required String scriptName,
    bool binary = false,
  }) async {
    final key = _key(name);
    if (_sockets.containsKey(key)) {
      log(MslLogLevel.warning, scriptName, 'socket $name is already open');
      return false;
    }
    if (!await ensureAllowed(scriptName)) return false;
    final info = MslSocketInfo(
      name: name,
      host: host,
      port: port,
      listening: false,
      binary: binary,
      scriptName: scriptName,
    );
    final entry = _MslSocket(info: info, socket: null, binary: binary);
    _sockets[key] = entry;
    onChanged?.call();
    unawaited(_connect(entry, host, port, scriptName));
    return true;
  }

  Future<void> _connect(_MslSocket entry, String host, int port, String scriptName) async {
    try {
      final socket = await Socket.connect(host, port, timeout: const Duration(seconds: 15));
      if (entry.closed) {
        socket.destroy();
        return;
      }
      final live = _MslSocket(info: entry.info, socket: socket, binary: entry.binary);
      _sockets[_key(entry.info.name)] = live;
      _listen(live, scriptName);
      dispatch(MslEvent(
        name: 'SOCKOPEN',
        nick: scriptName,
        text: '$host ${live.info.port}',
        channel: live.info.name,
        target: live.info.name,
        fields: <String, String>{'host': host, 'port': '${live.info.port}'},
      ));
    } catch (error) {
      _remove(entry.info.name);
      log(MslLogLevel.warning, scriptName, 'sockopen ${entry.info.name} failed: $error');
      dispatch(MslEvent(
        name: 'SOCKCLOSE',
        nick: scriptName,
        text: '$error',
        channel: entry.info.name,
        target: entry.info.name,
      ));
    }
  }

  void _listen(_MslSocket entry, String scriptName) {
    final socket = entry.socket;
    if (socket == null) return;
    entry.subscription = socket.listen(
      (chunk) {
        entry.info.bytesIn += chunk.length;
        entry.buffer.addAll(chunk);
        if (!entry.binary) {
          _pumpLines(entry, scriptName);
        } else {
          dispatch(_readEvent(entry, scriptName));
        }
        onChanged?.call();
      },
      onError: (Object error) {
        log(MslLogLevel.warning, scriptName, 'socket ${entry.info.name}: $error');
        _closeEntry(entry.info.name, scriptName, 'error: $error');
      },
      onDone: () => _closeEntry(entry.info.name, scriptName, 'peer closed'),
      cancelOnError: true,
    );
  }

  /// Fires SOCKREAD once per buffered line, but only while the script keeps
  /// consuming them with `/sockread`: a handler that ignores the event must not
  /// spin the interpreter.
  void _pumpLines(_MslSocket entry, String scriptName) {
    while (true) {
      final index = entry.buffer.indexOf(0x0A);
      if (index < 0) return;
      final line = utf8.decode(entry.buffer.sublist(0, index), allowMalformed: true)
          .replaceAll('\r', '');
      final before = entry.buffer.length;
      dispatch(MslEvent(
        name: 'SOCKREAD',
        nick: scriptName,
        text: line,
        channel: entry.info.name,
        target: entry.info.name,
      ));
      if (!_sockets.containsKey(_key(entry.info.name))) return;
      if (entry.buffer.length == before) return;
    }
  }

  MslEvent _readEvent(_MslSocket entry, String scriptName) => MslEvent(
        name: 'SOCKREAD',
        nick: scriptName,
        text: '',
        channel: entry.info.name,
        target: entry.info.name,
      );

  /// `/sockread [%var | &binvar]` — one line for text sockets, one chunk for
  /// binary ones. Returns null when there is nothing buffered.
  String? readLine(String name) {
    final entry = _sockets[_key(name)];
    if (entry == null) return null;
    final index = entry.buffer.indexOf(0x0A);
    if (index < 0) {
      if (entry.buffer.isEmpty) return null;
      final line = utf8.decode(entry.buffer, allowMalformed: true);
      entry.buffer.clear();
      return line;
    }
    final line = utf8.decode(entry.buffer.sublist(0, index), allowMalformed: true);
    entry.buffer.removeRange(0, index + 1);
    return line.replaceAll('\r', '');
  }

  List<int>? readBytes(String name, int count) {
    final entry = _sockets[_key(name)];
    if (entry == null || entry.buffer.isEmpty) return null;
    final take = count <= 0 || count > entry.buffer.length ? entry.buffer.length : count;
    final bytes = entry.buffer.sublist(0, take);
    entry.buffer.removeRange(0, take);
    return bytes;
  }

  int pendingBytes(String name) => _sockets[_key(name)]?.buffer.length ?? 0;

  bool write(String name, String text, {bool newline = false, String scriptName = 'script'}) {
    final entry = _sockets[_key(name)];
    final socket = entry?.socket;
    if (entry == null || socket == null) {
      log(MslLogLevel.warning, scriptName, 'sockwrite to closed socket $name');
      return false;
    }
    final payload = newline ? '$text\r\n' : text;
    final bytes = utf8.encode(payload);
    try {
      socket.add(bytes);
      entry.info.bytesOut += bytes.length;
      dispatch(MslEvent(
        name: 'SOCKWRITE',
        nick: scriptName,
        text: text,
        channel: entry.info.name,
        target: entry.info.name,
      ));
      onChanged?.call();
      return true;
    } catch (error) {
      log(MslLogLevel.warning, scriptName, 'sockwrite $name failed: $error');
      return false;
    }
  }

  bool close(String name, {String scriptName = 'script'}) {
    final entry = _sockets[_key(name)];
    if (entry == null) return false;
    _closeEntry(name, scriptName, 'closed by script');
    return true;
  }

  void _closeEntry(String name, String scriptName, String reason) {
    final entry = _sockets.remove(_key(name));
    if (entry == null) return;
    entry.closed = true;
    unawaited(entry.subscription?.cancel());
    entry.socket?.destroy();
    entry.server?.close();
    for (final pending in entry.pending) {
      pending.destroy();
    }
    onChanged?.call();
    dispatch(MslEvent(
      name: 'SOCKCLOSE',
      nick: scriptName,
      text: reason,
      channel: name,
      target: name,
    ));
  }

  Future<bool> listen({
    required String name,
    required int port,
    required String scriptName,
    String bindHost = '127.0.0.1',
  }) async {
    final key = _key(name);
    if (_sockets.containsKey(key)) {
      log(MslLogLevel.warning, scriptName, 'socket $name is already open');
      return false;
    }
    if (!await ensureAllowed(scriptName)) return false;
    try {
      final server = await ServerSocket.bind(bindHost, port);
      final info = MslSocketInfo(
        name: name,
        host: bindHost,
        port: server.port,
        listening: true,
        binary: false,
        scriptName: scriptName,
      );
      final entry = _MslSocket(info: info, socket: null, binary: false)..server = server;
      _sockets[key] = entry;
      server.listen((socket) {
        entry.pending.add(socket);
        entry.info.queuedConnections = entry.pending.length;
        onChanged?.call();
        dispatch(MslEvent(
          name: 'SOCKLISTEN',
          nick: scriptName,
          text: '${socket.remoteAddress.address} ${info.port}',
          channel: info.name,
          target: info.name,
          fields: <String, String>{'port': '${info.port}'},
        ));
      });
      onChanged?.call();
      return true;
    } catch (error) {
      log(MslLogLevel.warning, scriptName, 'socklisten $name on $port failed: $error');
      return false;
    }
  }

  /// `/sockaccept <name>` — takes the next queued connection and serves it as
  /// [name], so `on SOCKREAD` can run against it.
  bool accept(String name, {String scriptName = 'script'}) {
    final key = _key(name);
    final entry = _sockets[key];
    if (entry == null || entry.server == null) return false;
    if (entry.pending.isEmpty) {
      log(MslLogLevel.info, scriptName, 'sockaccept $name: no pending connection');
      return false;
    }
    final socket = entry.pending.removeAt(0);
    entry.info.queuedConnections = entry.pending.length;
    final info = MslSocketInfo(
      name: name,
      host: socket.remoteAddress.address,
      port: socket.remotePort,
      listening: false,
      binary: false,
      scriptName: scriptName,
    );
    final live = _MslSocket(info: info, socket: socket, binary: false);
    _sockets[key] = live;
    _listen(live, scriptName);
    onChanged?.call();
    dispatch(MslEvent(
      name: 'SOCKOPEN',
      nick: scriptName,
      text: info.host,
      channel: name,
      target: name,
    ));
    return true;
  }

  /// Every open socket, for `/socklist` and the kill switch in Preferences.
  String describe() {
    if (_sockets.isEmpty) return 'no script sockets open';
    return _sockets.values
        .map((entry) => '${entry.info.name}: ${entry.info.summary}')
        .join('\n');
  }

  void closeAll() {
    for (final name in _sockets.keys.toList()) {
      _closeEntry(name, 'app', 'shut down');
    }
  }

  void _remove(String name) {
    final entry = _sockets.remove(_key(name));
    entry?.closed = true;
    onChanged?.call();
  }
}
