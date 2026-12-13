/// Transport abstraction for the IRC engine.
///
/// Everything above this file talks to [IrcTransport]; the real implementation
/// uses dart:io sockets and tests substitute a fake with the same surface.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

class IrcEndpoint {
  const IrcEndpoint({
    required this.host,
    required this.port,
    this.useTls = true,
    this.allowInvalidCertificate = false,
    this.clientCertificatePath,
    this.clientKeyPath,
    this.timeout = const Duration(seconds: 20),
  });

  final String host;
  final int port;
  final bool useTls;

  /// Explicit per-network opt-out of certificate validation. TLS stays on; only
  /// the trust decision is relaxed, and only when the user asked for it.
  final bool allowInvalidCertificate;
  final String? clientCertificatePath;
  final String? clientKeyPath;
  final Duration timeout;

  @override
  String toString() => '${useTls ? "ircs" : "irc"}://$host:$port';
}

abstract class IrcTransport {
  /// Complete protocol lines, without the trailing line terminator.
  Stream<String> get lines;

  Future<void> connect(IrcEndpoint endpoint);

  void send(String line);

  Future<void> close();

  bool get isOpen;
}

typedef IrcTransportFactory = IrcTransport Function();

/// dart:io implementation with TLS support and tolerant UTF-8 decoding.
class SocketTransport implements IrcTransport {
  final StreamController<String> _lines = StreamController<String>.broadcast();
  Socket? _socket;
  StreamSubscription<String>? _subscription;

  @override
  Stream<String> get lines => _lines.stream;

  @override
  bool get isOpen => _socket != null;

  @override
  Future<void> connect(IrcEndpoint endpoint) async {
    await close();
    final Socket socket;
    if (endpoint.useTls) {
      SecurityContext? context;
      final certPath = endpoint.clientCertificatePath;
      final keyPath = endpoint.clientKeyPath;
      if (certPath != null && keyPath != null) {
        context = SecurityContext(withTrustedRoots: true)
          ..useCertificateChain(certPath)
          ..usePrivateKey(keyPath);
      }
      socket = await SecureSocket.connect(
        endpoint.host,
        endpoint.port,
        context: context,
        timeout: endpoint.timeout,
        onBadCertificate:
            endpoint.allowInvalidCertificate ? (X509Certificate _) => true : null,
      );
    } else {
      socket = await Socket.connect(
        endpoint.host,
        endpoint.port,
        timeout: endpoint.timeout,
      );
    }
    socket.setOption(SocketOption.tcpNoDelay, true);
    _socket = socket;
    _subscription = socket
        .cast<List<int>>()
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen(
          _lines.add,
          onError: (Object error, StackTrace stack) {
            if (!_lines.isClosed) _lines.addError(error, stack);
          },
          onDone: () {
            _socket = null;
            if (!_lines.isClosed) _lines.close();
          },
          cancelOnError: false,
        );
  }

  @override
  void send(String line) {
    _socket?.write('$line\r\n');
  }

  @override
  Future<void> close() async {
    final socket = _socket;
    _socket = null;
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) {
      unawaited(subscription.cancel());
    }
    if (socket != null) {
      try {
        socket.destroy();
      } catch (_) {
        // The socket may already be gone; closing is best effort.
      }
    }
  }
}
