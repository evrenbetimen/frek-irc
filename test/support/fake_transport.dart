import 'dart:async';
import 'dart:io';

import 'package:frek_irc/irc/client.dart';
import 'package:frek_irc/irc/events.dart';
import 'package:frek_irc/irc/transport.dart';

/// In-memory transport: records what the client writes and lets a test play
/// the server side line by line.
class FakeTransport implements IrcTransport {
  FakeTransport({this.failConnect = false});

  final StreamController<String> _controller = StreamController<String>.broadcast();
  final List<String> sent = <String>[];
  final bool failConnect;

  IrcEndpoint? endpoint;
  bool open = false;

  @override
  Stream<String> get lines => _controller.stream;

  @override
  bool get isOpen => open;

  @override
  Future<void> connect(IrcEndpoint endpoint) async {
    if (failConnect) {
      throw const SocketException('fake connect failure');
    }
    this.endpoint = endpoint;
    open = true;
  }

  @override
  void send(String line) {
    if (!open) throw StateError('write to a closed fake transport: $line');
    sent.add(line);
  }

  @override
  Future<void> close() async {
    open = false;
  }

  /// Plays one server line into the client.
  void receive(String line) {
    if (!_controller.isClosed) _controller.add(line);
  }

  void receiveAll(Iterable<String> lines) {
    for (final line in lines) {
      receive(line);
    }
  }

  void dropConnection() {
    open = false;
    if (!_controller.isClosed) _controller.close();
  }

  bool wrote(String prefix) => sent.any((line) => line.startsWith(prefix));

  List<String> written(String prefix) =>
      sent.where((line) => line.startsWith(prefix)).toList();
}

/// Client plus captured event stream, with small async helpers.
class Harness {
  Harness({IrcClientConfig? config, ReconnectPolicy? reconnectPolicy}) {
    transports = <FakeTransport>[];
    client = IrcClient(
      config: config ??
          const IrcClientConfig(
            host: 'irc.example.test',
            nick: 'frek',
            altNick: 'frek_',
            realName: 'Frek User',
            requestedCapabilities: [
              'server-time',
              'message-tags',
              'echo-message',
              'multi-prefix',
              'away-notify',
              'account-tag',
              'extended-join',
              'batch',
              'sasl',
              'chathistory',
            ],
          ),
      reconnectPolicy: reconnectPolicy ??
          ReconnectPolicy(
            initialDelay: const Duration(milliseconds: 15),
            maxDelay: const Duration(milliseconds: 40),
            jitter: 0,
          ),
      transportFactory: () {
        final transport = FakeTransport();
        transports.add(transport);
        return transport;
      },
    );
    client.events.listen(events.add);
  }

  late final IrcClient client;
  late final List<FakeTransport> transports;
  final List<IrcEvent> events = <IrcEvent>[];

  FakeTransport get transport => transports.last;

  Future<void> pump([Duration duration = const Duration(milliseconds: 12)]) =>
      Future<void>.delayed(duration);

  T? lastOf<T extends IrcEvent>() {
    for (var i = events.length - 1; i >= 0; i--) {
      final event = events[i];
      if (event is T) return event;
    }
    return null;
  }

  List<T> allOf<T extends IrcEvent>() => events.whereType<T>().toList();

  Future<T> waitFor<T extends IrcEvent>({
    bool Function(T event)? where,
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      for (final event in events.reversed) {
        if (event is T && (where == null || where(event))) return event;
      }
      await pump(const Duration(milliseconds: 5));
    }
    throw StateError('no matching $T within $timeout; saw ${events.map((e) => e.runtimeType).toList()}');
  }

  Future<void> dispose() async {
    await client.dispose();
    for (final transport in transports) {
      await transport.close();
    }
  }
}
