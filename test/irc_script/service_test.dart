import 'package:flutter_test/flutter_test.dart';
import 'package:frek_irc/data/database.dart';
import 'package:frek_irc/script/msl_host.dart';
import 'package:frek_irc/state/script_service.dart';

import 'fake_msl_host.dart';

void main() {
  late ArchiveDatabase db;
  late FakeMslHost host;
  late ScriptService service;

  setUp(() async {
    db = openArchiveDatabase();
    host = FakeMslHost();
    service = ScriptService(hostFactory: (_) => host, db: db);
    await service.load();
  });

  tearDown(() async {
    service.dispose();
    await db.close();
  });

  test('a fresh install ships an editable starter script', () {
    expect(service.loaded, isTrue);
    expect(service.scripts, hasLength(1));
    final starter = service.scripts.single;
    expect(starter.name, 'frek.mrc');
    expect(starter.enabled, isTrue);
    expect(starter.events, isNotEmpty);
    expect(starter.aliases, isNotEmpty);
    expect(starter.issues, isEmpty);
  });

  test('editing a script persists and reloads the runtime', () async {
    final script = service.scripts.single;
    await service.updateSource(script.id, r'on *:TEXT:!hi:#frek-irc:msg $chan hello');
    expect(script.events.single.event, 'TEXT');

    final reloaded = ScriptService(hostFactory: (_) => host, db: db);
    await reloaded.load();
    expect(reloaded.scripts.single.source, contains('!hi'));

    reloaded.runtimeFor('net1').dispatch(
          const MslEvent(name: 'TEXT', nick: 'bob', text: '!hi', channel: '#frek-irc', target: '#frek-irc'),
        );
    expect(host.messages, ['#frek-irc|hello']);
    reloaded.dispose();
  });

  test('disabling a script stops it from running', () async {
    final script = service.scripts.single;
    await service.updateSource(script.id, r'on *:TEXT:!hi:#frek-irc:msg $chan hello');
    await service.setEnabled(script.id, false);
    service.runtimeFor('net1').dispatch(
          const MslEvent(name: 'TEXT', nick: 'bob', text: '!hi', channel: '#frek-irc', target: '#frek-irc'),
        );
    expect(host.messages, isEmpty);

    await service.setEnabled(script.id, true);
    service.runtimeFor('net1').dispatch(
          const MslEvent(name: 'TEXT', nick: 'bob', text: '!hi', channel: '#frek-irc', target: '#frek-irc'),
        );
    expect(host.messages, ['#frek-irc|hello']);
  });

  test('the composer runs configured aliases', () async {
    final script = service.scripts.single;
    await service.updateSource(
      script.id,
      r'alias greet { msg $chan hello $1- }',
    );
    expect(service.runAliasCommand('net1', '#frek-irc', 'greet there you'), isTrue);
    expect(host.messages, ['#frek-irc|hello there you']);
    expect(service.runAliasCommand('net1', '#frek-irc', 'notanalias'), isFalse);
  });

  test('new and deleted scripts survive a reload', () async {
    final created = await service.createScript(name: 'extra.mrc');
    expect(service.scripts, hasLength(2));
    await service.deleteScript(created.id);
    expect(service.scripts, hasLength(1));

    final reloaded = ScriptService(hostFactory: (_) => host, db: db);
    await reloaded.load();
    expect(reloaded.scripts.map((script) => script.name), isNot(contains('extra.mrc')));
    reloaded.dispose();
  });

  test('script files round-trip for write and read', () async {
    expect(service.writeFile('notes.txt', 'hello file', clear: true), isTrue);
    expect(service.readFile('notes.txt'), 'hello file');
    expect(service.listFiles(), contains('notes.txt'));
    expect(service.writeFile('../escape.txt', 'nope'), isFalse);
  });
}
