/// Owns the person's mSL scripts, their parsed form and one interpreter per
/// connected network.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:frek_irc/data/database.dart';
import 'package:frek_irc/irc/events.dart';
import 'package:frek_irc/script/msl_ast.dart';
import 'package:frek_irc/script/msl_context.dart';
import 'package:frek_irc/script/msl_events.dart';
import 'package:frek_irc/script/msl_host.dart';
import 'package:frek_irc/script/msl_parser.dart';
import 'package:frek_irc/script/msl_runtime.dart';

class ScriptService extends ChangeNotifier {
  ScriptService({
    required MslHost Function(String networkId) hostFactory,
    required ArchiveDatabase db,
    this.filesDirectory,
    MslDebugLog? log,
  })  : _hostFactory = hostFactory,
        _db = db,
        log = log ?? MslDebugLog();

  static const String _settingsKey = 'scripts.v1';

  final MslHost Function(String networkId) _hostFactory;
  final ArchiveDatabase _db;

  /// Where `/write` and `$read` keep their plain-text files.
  Directory? filesDirectory;

  final MslDebugLog log;
  final List<MslScript> scripts = <MslScript>[];
  final Map<String, MslRuntime> _runtimes = <String, MslRuntime>{};
  final Map<String, String> _files = <String, String>{};

  bool loaded = false;
  String? loadError;

  /// The scripts the person can edit, ordered as they appear in the UI.
  List<MslScript> get visibleScripts => List<MslScript>.unmodifiable(scripts);

  MslRuntime runtimeFor(String networkId) {
    return _runtimes.putIfAbsent(networkId, () {
      final runtime = MslRuntime(host: _hostFactory(networkId), log: log);
      runtime.load(scripts);
      return runtime;
    });
  }

  // ---------------------------------------------------------------------------
  // Persistence
  // ---------------------------------------------------------------------------

  Future<void> load() async {
    try {
      final raw = await _db.getSetting(_settingsKey);
      final decoded = raw == null ? const <Object>[] : jsonDecode(raw) as List<Object?>;
      scripts
        ..clear()
        ..addAll(decoded.whereType<Map<String, Object?>>().map(_scriptFromJson));
      if (scripts.isEmpty) scripts.add(_starterScript());
      _hydrateFiles();
      reloadAll(notify: false);
      loaded = true;
    } catch (error) {
      loadError = '$error';
      loaded = true;
    }
    notifyListeners();
  }

  MslScript _scriptFromJson(Map<String, Object?> json) {
    return MslScript(
      id: (json['id'] as String?) ?? _newId(),
      name: (json['name'] as String?) ?? 'script.mrc',
      source: (json['source'] as String?) ?? '',
      enabled: (json['enabled'] as bool?) ?? true,
    );
  }

  Map<String, Object?> _scriptToJson(MslScript script) => <String, Object?>{
        'id': script.id,
        'name': script.name,
        'source': script.source,
        'enabled': script.enabled,
      };

  Future<void> _save() async {
    try {
      await _db.setSetting(
        _settingsKey,
        jsonEncode(scripts.map(_scriptToJson).toList()),
      );
    } catch (error) {
      log.add(MslLogLevel.error, 'scripts', 'cannot save scripts: $error');
      notifyListeners();
    }
  }

  int _idSeq = 0;

  /// The counter matters on Windows, where the clock is coarse enough that two
  /// scripts created in the same millisecond would otherwise share an id and a
  /// delete would take both.
  String _newId() => 'script-${DateTime.now().microsecondsSinceEpoch}-${_idSeq++}';

  MslScript _starterScript() {
    return MslScript(
      id: _newId(),
      name: 'frek.mrc',
      source: _starterSource,
    );
  }

  static const String _starterSource = r'''; frek starter script — enable it to try scripting
alias frekVersion { return Frek IRC · mSL compatibility layer }

on *:TEXT:!frek *:#:{
  msg $chan $frekVersion
}

on *:TEXT:!ping:#:{
  msg $chan $nick: pong ($time)
}

on *:JOIN:#:{
  if ($nick == $me) { halt }
  echo -a $nick joined $chan
}
''';

  // ---------------------------------------------------------------------------
  // Editing
  // ---------------------------------------------------------------------------

  void reloadAll({bool notify = true}) {
    for (final script in scripts) {
      _parse(script);
    }
    for (final runtime in _runtimes.values) {
      runtime.load(scripts);
    }
    if (notify) notifyListeners();
  }

  void _parse(MslScript script) {
    final parser = MslParser(scriptId: script.id, scriptName: script.name);
    final parsed = parser.parse(script.source);
    script.events
      ..clear()
      ..addAll(parsed.events);
    script.aliases
      ..clear()
      ..addAll(parsed.aliases);
    script.dialogs
      ..clear()
      ..addAll(parsed.dialogs);
    script.issues
      ..clear()
      ..addAll(parsed.issues);
  }

  Future<MslScript> createScript({String? name}) async {
    var candidate = name ?? 'untitled.mrc';
    var index = 1;
    while (scripts.any((script) => script.name == candidate)) {
      index++;
      candidate = name == null ? 'untitled-$index.mrc' : '${name}_$index.mrc';
    }
    final script = MslScript(
      id: _newId(),
      name: candidate,
      source: '; $candidate\n\nalias example {\n  msg \$chan hello \$1-\n}\n',
    );
    scripts.add(script);
    _parse(script);
    await _save();
    reloadAll();
    return script;
  }

  Future<void> updateSource(String id, String source) async {
    final script = _find(id);
    if (script == null) return;
    script.source = source;
    _parse(script);
    await _save();
    reloadAll();
  }

  Future<void> renameScript(String id, String name) async {
    final script = _find(id);
    if (script == null) return;
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    script.name = trimmed;
    _parse(script);
    await _save();
    reloadAll();
  }

  Future<void> setEnabled(String id, bool enabled) async {
    final script = _find(id);
    if (script == null) return;
    script.enabled = enabled;
    await _save();
    reloadAll();
  }

  Future<void> deleteScript(String id) async {
    scripts.removeWhere((script) => script.id == id);
    await _save();
    reloadAll();
  }

  MslScript? _find(String id) {
    for (final script in scripts) {
      if (script.id == id) return script;
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Traffic
  // ---------------------------------------------------------------------------

  /// Maps one engine event onto mSL and runs every matching `on` block.
  void dispatch(String networkId, IrcEvent event) {
    if (!loaded || scripts.isEmpty) return;
    final runtime = runtimeFor(networkId);
    final host = runtime.host;
    final mapped = mslEventFromIrc(
      event,
      myNick: host.myNick,
      networkName: host.networkName,
      serverName: host.serverName,
      serverPort: host.serverPort,
    );
    if (mapped == null) return;
    runtime.dispatch(mapped);
  }

  /// Runs `on INPUT`; a halted default keeps the composer from sending.
  bool allowInput(String networkId, String target, String text) {
    if (!loaded || scripts.isEmpty) return true;
    if (text.trim().isEmpty) return true;
    return runtimeFor(networkId).allowInput(
      target,
      text,
      isChannel: target.startsWith('#') || target.startsWith('&'),
    );
  }

  /// Runs a composer line as an alias. Returns false when no alias matches.
  bool runAliasCommand(String networkId, String target, String input) {
    if (!loaded || scripts.isEmpty) return false;
    final runtime = runtimeFor(networkId);
    final trimmed = input.trim();
    if (trimmed.isEmpty) return false;
    final space = trimmed.indexOf(' ');
    final name = space < 0 ? trimmed : trimmed.substring(0, space);
    final rest = space < 0 ? '' : trimmed.substring(space + 1);
    if (runtime.findAlias(name) == null) return false;
    final host = runtime.host;
    final ctx = MslContext(
      runtime: runtime,
      event: MslEvent(
        name: 'INPUT',
        nick: host.myNick,
        text: trimmed,
        target: target,
        channel: target.startsWith('#') || target.startsWith('&') ? target : null,
      ),
      params: rest.trim().isEmpty ? const <String>[] : rest.trim().split(RegExp(r'\s+')),
      channel: target.startsWith('#') || target.startsWith('&') ? target : null,
    );
    runtime.runAlias(name, ctx.params, ctx, channel: ctx.channel);
    return true;
  }

  // ---------------------------------------------------------------------------
  // Script files ($read, /write)
  // ---------------------------------------------------------------------------

  void _hydrateFiles() {
    final directory = filesDirectory;
    if (directory == null) return;
    try {
      if (!directory.existsSync()) directory.createSync(recursive: true);
      for (final entity in directory.listSync()) {
        if (entity is File && entity.path.endsWith('.txt')) {
          _files[_baseName(entity.path)] = entity.readAsStringSync();
        }
      }
    } catch (error) {
      log.add(MslLogLevel.warning, 'scripts', 'cannot read script files: $error');
    }
  }

  static String _baseName(String path) => path.split(Platform.pathSeparator).last;

  String? readFile(String name) {
    if (name.contains('..')) return null;
    return _files[_baseName(name)];
  }

  bool writeFile(String name, String text, {bool append = false, bool clear = false}) {
    if (name.contains('..')) return false;
    final key = _baseName(name);
    if (key.isEmpty) return false;
    final existing = clear || !append ? '' : (_files[key] ?? '');
    _files[key] = existing.isEmpty ? text : '$existing\n$text';
    final directory = filesDirectory;
    if (directory != null) {
      try {
        if (!directory.existsSync()) directory.createSync(recursive: true);
        File('${directory.path}${Platform.pathSeparator}$key')
            .writeAsStringSync(_files[key]!);
      } catch (error) {
        log.add(MslLogLevel.warning, 'scripts', 'cannot write $key: $error');
        return false;
      }
    }
    return true;
  }

  List<String> listFiles() => _files.keys.toList()..sort();

  void clearLog() {
    log.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    for (final runtime in _runtimes.values) {
      runtime.dispose();
    }
    _runtimes.clear();
    super.dispose();
  }
}
