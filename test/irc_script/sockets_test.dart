import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'fake_msl_host.dart';

/// Phase 5, part 2: `/sockopen` and friends against a real loopback server, and
/// the permission gate that keeps them off until the person says otherwise.
Future<void> _settle([int millis = 120]) => Future<void>.delayed(Duration(milliseconds: millis));

void main() {
  late ServerSocket server;
  late int port;
  late List<String> received;
  final List<Socket> clients = <Socket>[];

  setUp(() async {
    received = <String>[];
    server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    port = server.port;
    server.listen((socket) {
      clients.add(socket);
      socket.listen(
        (data) {
          final text = utf8.decode(data);
          received.add(text.trim());
          // Echo every line straight back so the script sees SOCKREAD.
          socket.write('echo:$text');
        },
        onError: (Object _) {},
      );
    });
  });

  tearDown(() async {
    for (final client in clients) {
      client.destroy();
    }
    await server.close();
  });

  test('/sockopen fires SOCKOPEN, /sockwrite reaches the peer and SOCKREAD delivers', () async {
    final harness = ScriptHarness(source: r'''
      on *:SOCKOPEN:net:{
        echo -a opened $sock(net) port=$sock(net).port
        sockwrite -n $sockname hello
      }
      on *:SOCKREAD:net:{
        sockread %line
        echo -a read %line
      }
    ''');
    addTearDown(harness.dispose);

    await harness.host.scriptSockets.open(
      name: 'net',
      host: '127.0.0.1',
      port: port,
      scriptName: 'test.mrc',
    );
    await _settle(250);

    expect(harness.host.echoes.join('\n'), contains('opened net'));
    expect(harness.host.echoes.join('\n'), contains('port=$port'));
    expect(received, contains('hello'));
    expect(harness.host.echoes.join('\n'), contains('read echo:hello'));
    expect(harness.host.socketPrompts, 1);
  });

  test('the permission prompt is asked once per script', () async {
    final harness = ScriptHarness(source: '');
    addTearDown(harness.dispose);
    final manager = harness.host.scriptSockets;
    await manager.open(name: 'one', host: '127.0.0.1', port: port, scriptName: 'a.mrc');
    await _settle(60);
    await manager.open(name: 'two', host: '127.0.0.1', port: port, scriptName: 'a.mrc');
    await _settle(60);
    expect(harness.host.socketPrompts, 1);
    manager.closeAll();
  });

  test('a denied prompt opens nothing and says so', () async {
    final harness = ScriptHarness(source: '');
    addTearDown(harness.dispose);
    harness.host.allowSockets = false;
    final manager = harness.host.scriptSockets;
    final opened = await manager.open(
      name: 'net',
      host: '127.0.0.1',
      port: port,
      scriptName: 'test.mrc',
    );
    await _settle(80);
    expect(opened, isFalse);
    expect(manager.sockets, isEmpty);
    expect(harness.host.socketLog.join('\n'), contains('denied'));
  });

  test('the Preferences switch being off short-circuits before any prompt', () async {
    final harness = ScriptHarness(source: '');
    addTearDown(harness.dispose);
    harness.host.socketsEnabled = false;
    final manager = harness.host.scriptSockets;
    final opened = await manager.open(
      name: 'net',
      host: '127.0.0.1',
      port: port,
      scriptName: 'test.mrc',
    );
    await _settle(60);
    expect(opened, isFalse);
    expect(harness.host.socketPrompts, 0);
    expect(harness.host.socketLog.join('\n'), contains('off in Preferences'));
  });

  test('/sockclose fires SOCKCLOSE and forgets the socket', () async {
    final harness = ScriptHarness(source: r'''
      on *:SOCKCLOSE:net:{
        echo -a closed $1
      }
    ''');
    addTearDown(harness.dispose);
    final manager = harness.host.scriptSockets;
    await manager.open(name: 'net', host: '127.0.0.1', port: port, scriptName: 'test.mrc');
    await _settle(150);
    expect(manager.info('net'), isNotNull);
    manager.close('net', scriptName: 'test.mrc');
    await _settle(80);
    expect(manager.info('net'), isNull);
    expect(harness.host.echoes.join('\n'), contains('closed'));
  });

  test(r'$sock(0) counts open sockets and $sock(name) reads as 0 when gone', () async {
    final harness = ScriptHarness(source: r'''
      on *:SOCKOPEN:net:{
        echo -a count=$sock(0) mine=$sock(net)
      }
    ''');
    addTearDown(harness.dispose);
    final manager = harness.host.scriptSockets;
    await manager.open(name: 'net', host: '127.0.0.1', port: port, scriptName: 'test.mrc');
    await _settle(200);
    expect(harness.host.echoes.join('\n'), contains('count=1'));
    expect(harness.host.echoes.join('\n'), contains('mine=net'));
    manager.closeAll();
    await _settle(60);
    expect(manager.sockets, isEmpty);
  });

  test('binary mode buffers bytes for /sockread -f', () async {
    final harness = ScriptHarness(source: '');
    addTearDown(harness.dispose);
    final manager = harness.host.scriptSockets;
    await manager.open(
      name: 'bin',
      host: '127.0.0.1',
      port: port,
      scriptName: 'test.mrc',
      binary: true,
    );
    await _settle(200);
    manager.write('bin', 'abc', newline: true, scriptName: 'test.mrc');
    await _settle(200);
    expect(manager.pendingBytes('bin'), greaterThan(0));
    final bytes = manager.readBytes('bin', 16);
    expect(bytes, isNotNull);
    expect(utf8.decode(bytes!), contains('echo:abc'));
    manager.closeAll();
  });

  test('/socklisten and /sockaccept serve a connection', () async {
    final harness = ScriptHarness(source: r'''
      on *:SOCKLISTEN:listener:{
        echo -a listening $1
        sockaccept listener
      }
      on *:SOCKREAD:listener:{
        sockread %line
        sockwrite -n listener got: %line
      }
    ''');
    addTearDown(harness.dispose);
    final manager = harness.host.scriptSockets;
    final listening = await manager.listen(name: 'listener', port: 0, scriptName: 'test.mrc');
    expect(listening, isTrue);
    final info = manager.info('listener');
    expect(info, isNotNull);
    expect(info!.listening, isTrue);

    final client = await Socket.connect('127.0.0.1', info.port);
    addTearDown(client.destroy);
    final replies = <String>[];
    client.listen((data) => replies.add(utf8.decode(data)));
    await _settle(200);
    expect(harness.host.echoes.join('\n'), contains('listening'));

    client.write('ping\n');
    await _settle(250);
    expect(replies.join(), contains('got: ping'));
    manager.closeAll();
  });

  test('/sockwrite to a socket that is not open logs instead of throwing', () async {
    final harness = ScriptHarness(source: '');
    addTearDown(harness.dispose);
    final manager = harness.host.scriptSockets;
    expect(manager.write('ghost', 'hi', scriptName: 'test.mrc'), isFalse);
    expect(harness.host.socketLog.join('\n'), contains('closed socket ghost'));
  });

  test('closeAll drops every socket and reports them empty', () async {
    final harness = ScriptHarness(source: '');
    addTearDown(harness.dispose);
    final manager = harness.host.scriptSockets;
    await manager.open(name: 'a', host: '127.0.0.1', port: port, scriptName: 'test.mrc');
    await manager.open(name: 'b', host: '127.0.0.1', port: port, scriptName: 'test.mrc');
    await _settle(200);
    expect(manager.sockets.length, 2);
    expect(manager.describe(), contains('a:'));
    manager.closeAll();
    expect(manager.sockets, isEmpty);
    expect(manager.describe(), 'no script sockets open');
  });

  test('a script drives a socket end to end through its own commands', () async {
    final harness = ScriptHarness(source: '');
    addTearDown(harness.dispose);
    final script = harness.load(r'''
      on *:TEXT:*:#frek-irc:{
        sockopen probe 127.0.0.1 PORT
        aline @missing placed
      }
      on *:SOCKOPEN:probe:{
        sockwrite -n probe launched
      }
      on *:SOCKREAD:probe:{
        sockread %line
        echo -a script saw %line
        sockclose probe
      }
    '''.replaceFirst('PORT', '$port'));
    expect(script.events.length, 3);

    harness.fire('TEXT', text: 'go');
    await _settle(400);
    expect(received, contains('launched'));
    expect(harness.host.echoes.join('\n'), contains('script saw echo:launched'));
    await _settle(100);
    expect(harness.host.scriptSockets.sockets, isEmpty);
  });
}
