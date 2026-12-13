/// The DCC engine: offers, connections, resume and byte accounting.
///
/// Sockets are injected so the handshake and resume logic can be tested
/// without a network, and so transfers never touch anything outside the
/// configured download folder.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'dcc_protocol.dart';
import 'dcc_transfer.dart';

/// One end of a DCC byte stream.
abstract class DccChannel {
  Stream<List<int>> get data;
  void add(List<int> bytes);
  Future<void> close();
  String get remoteAddress;
  int get remotePort;
}

class TcpDccChannel implements DccChannel {
  TcpDccChannel(this._socket);

  final Socket _socket;

  @override
  Stream<List<int>> get data => _socket;

  @override
  void add(List<int> bytes) => _socket.add(bytes);

  @override
  Future<void> close() async {
    try {
      await _socket.flush();
    } catch (_) {
      // A peer that vanished mid-flush is already gone.
    }
    _socket.destroy();
  }

  @override
  String get remoteAddress => _socket.remoteAddress.address;

  @override
  int get remotePort => _socket.remotePort;
}

abstract class DccListener {
  int get port;
  Future<DccChannel> accept();
  Future<void> close();
}

class TcpDccListener implements DccListener {
  TcpDccListener(this._server);

  final ServerSocket _server;

  @override
  int get port => _server.port;

  @override
  Future<DccChannel> accept() async => TcpDccChannel(await _server.first);

  @override
  Future<void> close() async => _server.close();
}

typedef DccBinder = Future<DccListener> Function();
typedef DccConnector = Future<DccChannel> Function(String host, int port);

class DccLimits {
  const DccLimits({
    this.downloadDirectory = '',
    this.maxBytes = 512 * 1024 * 1024,
    this.maxBytesPerSecond = 0,
    this.enabled = true,
  });

  final String downloadDirectory;
  final int maxBytes;

  /// 0 means unlimited.
  final int maxBytesPerSecond;
  final bool enabled;
}

class DccManager extends ChangeNotifier {
  DccManager({
    required void Function(String target, String ctcp) sendCtcp,
    required String Function() localAddress,
    required DccLimits Function() limits,
    DccBinder? binder,
    DccConnector? connector,
    this.chunkSize = 16 * 1024,
  })  : _sendCtcp = sendCtcp,
        _localAddress = localAddress,
        _limits = limits,
        _binder = binder ?? _tcpBinder,
        _connector = connector ?? _tcpConnector;

  static Future<DccListener> _tcpBinder() async =>
      TcpDccListener(await ServerSocket.bind(InternetAddress.anyIPv4, 0));

  static Future<DccChannel> _tcpConnector(String host, int port) async =>
      TcpDccChannel(await Socket.connect(host, port, timeout: const Duration(seconds: 30)));

  final void Function(String target, String ctcp) _sendCtcp;
  final String Function() _localAddress;
  final DccLimits Function() _limits;
  final DccBinder _binder;
  final DccConnector _connector;
  final int chunkSize;

  final List<DccTransfer> _transfers = <DccTransfer>[];
  int _counter = 0;
  bool _disposed = false;

  List<DccTransfer> get transfers => List<DccTransfer>.unmodifiable(_transfers);
  List<DccTransfer> get active => _transfers.where((t) => t.isActive).toList(growable: false);
  int get activeCount => active.length;

  final Map<String, DccListener> _listeners = <String, DccListener>{};
  final Map<String, DccChannel> _channels = <String, DccChannel>{};
  final Map<String, StreamSubscription<List<int>>> _subscriptions =
      <String, StreamSubscription<List<int>>>{};
  final Map<String, RandomAccessFile> _files = <String, RandomAccessFile>{};
  final Map<String, Completer<int>> _resumeWaiters = <String, Completer<int>>{};
  final Map<String, int> _ackPositions = <String, int>{};
  final Map<String, int> _resumeOffsets = <String, int>{};

  DccTransfer? byId(String id) {
    for (final transfer in _transfers) {
      if (transfer.id == id) return transfer;
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Sending
  // ---------------------------------------------------------------------------

  Future<DccTransfer> sendFile(String nick, String filePath, {bool reverse = false}) async {
    final limits = _limits();
    if (!limits.enabled) {
      throw const DccException('DCC is turned off in Settings');
    }
    final file = File(filePath);
    if (!file.existsSync()) {
      throw DccException('file not found: $filePath');
    }
    final size = file.lengthSync();
    if (size > limits.maxBytes) {
      throw DccException('file is larger than the ${formatBytes(limits.maxBytes)} limit');
    }

    final id = 'dcc-${++_counter}';
    final name = sanitiseFileName(file.uri.pathSegments.last);
    final listener = reverse ? null : await _binder();
    final token = reverse ? DateTime.now().microsecondsSinceEpoch.toRadixString(36) : '';
    final port = reverse ? 0 : listener!.port;

    final transfer = DccTransfer(
      id: id,
      direction: DccDirection.send,
      peer: nick,
      fileName: name,
      path: file.path,
      size: size,
      state: DccState.offering,
    );
    _transfers.add(transfer);
    if (listener != null) _listeners[id] = listener;
    notifyListeners();

    _sendCtcp(
      nick,
      buildDccSend(
        fileName: name,
        address: _localAddress(),
        port: port,
        size: size,
        token: token,
      ),
    );

    unawaited(_runSend(transfer, file, listener, reverse: reverse, token: token));
    return transfer;
  }

  Future<void> _runSend(
    DccTransfer transfer,
    File file,
    DccListener? listener, {
    required bool reverse,
    required String token,
  }) async {
    try {
      transfer.state = DccState.connecting;
      notifyListeners();

      DccChannel channel;
      if (reverse) {
        // The receiver answers our port-0 offer with a port we connect to.
        final offerFuture = Completer<({String host, int port, String token})>();
        _reverseOffers[transfer.id] = offerFuture;
        _reverseTokens[transfer.fileName.toLowerCase()] = transfer.id;
        final answer = await offerFuture.future.timeout(const Duration(seconds: 60));
        if (answer.token.isNotEmpty && token.isNotEmpty && answer.token != token) {
          throw const DccException('reverse DCC token mismatch');
        }
        channel = await _connector(answer.host, answer.port);
      } else {
        channel = await listener!.accept().timeout(const Duration(seconds: 60));
      }

      _channels[transfer.id] = channel;
      transfer.state = DccState.transferring;
      transfer.startedAt = DateTime.now();
      notifyListeners();

      // A peer may ask to resume right after connecting; give that request a
      // moment before starting at offset zero.
      var start = 0;
      for (var waited = 0; waited < 1200; waited += 50) {
        final offset = _resumeOffsets[transfer.id];
        if (offset != null) {
          start = offset;
          break;
        }
        if (waited == 0) {
          transfer.resumedFrom = 0;
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      _resumeOffsets.remove(transfer.id);
      transfer.resumedFrom = start;
      transfer.transferred = start;

      _subscriptions[transfer.id] = channel.data.listen((bytes) {
        final ack = decodeAck(bytes);
        if (ack > 0) {
          _ackPositions[transfer.id] = ack;
          if (ack > transfer.transferred) transfer.transferred = ack;
          notifyListeners();
        }
      });

      final raf = await file.open();
      _files[transfer.id] = raf;
      await raf.setPosition(start);

      final limits = _limits();
      final stopwatch = Stopwatch()..start();
      var sent = start;
      while (sent < transfer.size) {
        if (transfer.state == DccState.cancelled) break;
        final remaining = transfer.size - sent;
        final length = remaining < chunkSize ? remaining : chunkSize;
        final bytes = await raf.read(length);
        if (bytes.isEmpty) break;
        channel.add(bytes);
        sent += bytes.length;
        transfer.transferred = sent;
        if (limits.maxBytesPerSecond > 0) {
          final expectedMs = (sent - start) * 1000 ~/ limits.maxBytesPerSecond;
          final elapsedMs = stopwatch.elapsedMilliseconds;
          if (expectedMs > elapsedMs) {
            await Future<void>.delayed(Duration(milliseconds: expectedMs - elapsedMs));
          }
        }
        notifyListeners();
      }

      // Give the last ACKs a moment before the socket closes.
      await Future<void>.delayed(const Duration(milliseconds: 120));
      await channel.close();
      transfer.state = DccState.completed;
      transfer.transferred = transfer.size;
      transfer.error = null;
      notifyListeners();
    } catch (error) {
      transfer.state = transfer.state == DccState.cancelled ? DccState.cancelled : DccState.failed;
      transfer.error = '$error';
      notifyListeners();
    } finally {
      await _release(transfer.id);
    }
  }

  final Map<String, Completer<({String host, int port, String token})>> _reverseOffers =
      <String, Completer<({String host, int port, String token})>>{};
  final Map<String, String> _reverseTokens = <String, String>{};

  // ---------------------------------------------------------------------------
  // Receiving
  // ---------------------------------------------------------------------------

  DccTransfer? receiveOffer(DccOffer offer) {
    final limits = _limits();
    if (!limits.enabled) return null;
    final name = sanitiseFileName(offer.fileName);
    final existing = _transfers.where(
      (t) =>
          t.direction == DccDirection.receive &&
          t.peer.toLowerCase() == offer.nick.toLowerCase() &&
          t.fileName == name &&
          t.state == DccState.offering,
    );
    if (existing.isNotEmpty) return existing.first;

    final transfer = DccTransfer(
      id: 'dcc-${++_counter}',
      direction: DccDirection.receive,
      peer: offer.nick,
      fileName: name,
      path: _targetPath(name),
      size: offer.size,
      state: DccState.offering,
      error: offer.size > limits.maxBytes ? 'file is larger than the limit' : null,
    );
    _offers[transfer.id] = offer;
    _transfers.add(transfer);
    notifyListeners();
    return transfer;
  }

  final Map<String, DccOffer> _offers = <String, DccOffer>{};

  Future<void> accept(String id) async {
    final transfer = byId(id);
    final offer = _offers[id];
    if (transfer == null || offer == null) return;
    final limits = _limits();
    if (offer.size > limits.maxBytes) {
      transfer.state = DccState.failed;
      transfer.error = 'file is larger than the ${formatBytes(limits.maxBytes)} limit';
      notifyListeners();
      return;
    }
    unawaited(_runReceive(transfer, offer));
  }

  Future<void> _runReceive(DccTransfer transfer, DccOffer offer) async {
    DccChannel? channel;
    DccListener? listener;
    try {
      transfer.state = DccState.connecting;
      transfer.error = null;
      notifyListeners();

      var resumeFrom = 0;
      if (!offer.reverse) {
        channel = await _connector(offer.address, offer.port);
        resumeFrom = _existingBytes(transfer.path);
        if (resumeFrom > 0 && resumeFrom < offer.size) {
          final waiter = Completer<int>();
          _resumeWaiters[transfer.id] = waiter;
          _sendCtcp(
            offer.nick,
            buildDccResume(
              fileName: offer.fileName,
              port: offer.port,
              position: resumeFrom,
              token: offer.token,
            ),
          );
          resumeFrom = await waiter.future.timeout(
            const Duration(seconds: 8),
            onTimeout: () => 0,
          );
        } else {
          resumeFrom = 0;
        }
      } else {
        // Reverse offer: we listen and hand the sender a port to connect to.
        listener = await _binder();
        _listeners[transfer.id] = listener;
        _sendCtcp(
          offer.nick,
          buildDccSend(
            fileName: offer.fileName,
            address: _localAddress(),
            port: listener.port,
            size: offer.size,
            token: offer.token,
          ),
        );
        channel = await listener.accept().timeout(const Duration(seconds: 60));
        resumeFrom = 0;
      }

      _channels[transfer.id] = channel;
      transfer.state = DccState.transferring;
      transfer.startedAt = DateTime.now();
      transfer.resumedFrom = resumeFrom;
      transfer.transferred = resumeFrom;
      notifyListeners();

      final directory = Directory(_limits().downloadDirectory);
      if (!directory.existsSync()) directory.createSync(recursive: true);
      final file = File(transfer.path);
      final raf = await file.open(mode: FileMode.append);
      _files[transfer.id] = raf;

      var received = resumeFrom;
      final limits = _limits();
      final stopwatch = Stopwatch()..start();
      var lastAck = 0;
      final connected = channel;

      // Sequential reads keep the file writes in order and give natural
      // backpressure while the peer streams.
      final reader = () async {
        await for (final bytes in connected.data) {
          if (transfer.state == DccState.cancelled) break;
          if (received + bytes.length > offer.size) {
            transfer.state = DccState.failed;
            transfer.error = 'peer sent more than the offered size';
            break;
          }
          await raf.writeFrom(bytes);
          received += bytes.length;
          transfer.transferred = received;
          if (received - lastAck >= chunkSize || received >= offer.size) {
            lastAck = received;
            connected.add(encodeAck(received));
          }
          if (limits.maxBytesPerSecond > 0) {
            final expectedMs = (received - resumeFrom) * 1000 ~/ limits.maxBytesPerSecond;
            final elapsedMs = stopwatch.elapsedMilliseconds;
            if (expectedMs > elapsedMs) {
              await Future<void>.delayed(Duration(milliseconds: expectedMs - elapsedMs));
            }
          }
          notifyListeners();
          if (received >= offer.size) break;
        }
      }();

      await reader.timeout(
        const Duration(minutes: 5),
        onTimeout: () {
          transfer.state = DccState.failed;
          transfer.error = 'timed out waiting for data';
        },
      );

      if (transfer.state != DccState.cancelled) {
        if (transfer.transferred < offer.size) {
          if (transfer.state != DccState.failed) {
            transfer.state = DccState.failed;
            transfer.error ??= 'transfer ended after ${formatBytes(transfer.transferred)}';
          }
        } else {
          transfer.state = DccState.completed;
        }
      }
      notifyListeners();
    } catch (error) {
      transfer.state = transfer.state == DccState.cancelled ? DccState.cancelled : DccState.failed;
      transfer.error = '$error';
      notifyListeners();
    } finally {
      // Every terminal state releases the partial file and the socket: on
      // Windows an open handle keeps the half-written file locked, so a retry
      // or a delete of the download folder fails.
      await listener?.close();
      await _release(transfer.id);
    }
  }

  int _existingBytes(String path) {
    final file = File(path);
    if (!file.existsSync()) return 0;
    return file.lengthSync();
  }

  String _targetPath(String name) {
    var directory = _limits().downloadDirectory;
    if (directory.isEmpty) directory = Directory.systemTemp.path;
    if (!directory.endsWith(Platform.pathSeparator)) {
      directory = '$directory${Platform.pathSeparator}';
    }
    var candidate = '$directory$name';
    var index = 1;
    while (File(candidate).existsSync()) {
      final dot = name.lastIndexOf('.');
      final base = dot > 0 ? name.substring(0, dot) : name;
      final extension = dot > 0 ? name.substring(dot) : '';
      candidate = '$directory$base-$index$extension';
      index++;
    }
    return candidate;
  }

  // ---------------------------------------------------------------------------
  // CTCP traffic
  // ---------------------------------------------------------------------------

  /// Handles one inbound CTCP DCC body. Returns true when it was consumed.
  bool handleCtcp(String nick, String body) {
    final trimmed = body.trim();
    if (!trimmed.toUpperCase().startsWith('DCC ')) return false;
    final payload = trimmed.substring(4);

    final send = parseDccSend(payload, nick: nick);
    if (send != null) {
      // A port answer for one of our reverse offers is not a new offer.
      final transferId = _reverseTokens[send.fileName.toLowerCase()];
      final waiter = transferId == null ? null : _reverseOffers[transferId];
      if (waiter != null && !waiter.isCompleted && send.port != 0) {
        waiter.complete((host: send.address, port: send.port, token: send.token));
        return true;
      }
      receiveOffer(send);
      return true;
    }

    final resume = parseDccResume(payload);
    if (resume != null) {
      final sending = _sendingTransferFor(resume.fileName);
      if (sending != null && resume.position < sending.size) {
        _resumeOffsets[sending.id] = resume.position;
        _sendCtcp(
          sending.peer,
          buildDccAccept(
            fileName: resume.fileName,
            port: resume.port,
            position: resume.position,
            token: resume.token,
          ),
        );
      }
      return true;
    }

    final accept = parseDccAccept(payload);
    if (accept != null) {
      for (final entry in _resumeWaiters.entries) {
        if (!entry.value.isCompleted) {
          entry.value.complete(accept.position);
          break;
        }
      }
      return true;
    }
    return false;
  }

  DccTransfer? _sendingTransferFor(String fileName) {
    for (final transfer in _transfers) {
      if (transfer.direction == DccDirection.send &&
          transfer.state != DccState.completed &&
          transfer.state != DccState.cancelled &&
          transfer.state != DccState.failed &&
          transfer.fileName.toLowerCase() == sanitiseFileName(fileName).toLowerCase()) {
        return transfer;
      }
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------------

  Future<void> cancel(String id) async {
    final transfer = byId(id);
    if (transfer == null) return;
    transfer.state = DccState.cancelled;
    notifyListeners();
    await _release(id);
    await _listeners.remove(id)?.close();
    _offers.remove(id);
  }

  void clearFinished() {
    _transfers.removeWhere((transfer) => !transfer.isActive);
    notifyListeners();
  }

  Future<void> _release(String id) async {
    await _subscriptions.remove(id)?.cancel();
    final raf = _files.remove(id);
    try {
      await raf?.close();
    } catch (_) {
      // Closing a file the OS already flushed is fine.
    }
    final channel = _channels.remove(id);
    try {
      await channel?.close();
    } catch (_) {
      // A dead socket throws on close; nothing to recover.
    }
    await _listeners.remove(id)?.close();
    final waiter = _resumeWaiters.remove(id);
    if (waiter != null && !waiter.isCompleted) waiter.complete(0);
  }

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final id in _channels.keys.toList()) {
      unawaited(_release(id));
    }
    for (final listener in _listeners.values) {
      unawaited(listener.close());
    }
    _listeners.clear();
    super.dispose();
  }

  /// Describes a transfer for `/dcc list`.
  List<String> describeActive() => [
        for (final transfer in active)
          '${transfer.id} ${transfer.direction == DccDirection.send ? '→' : '←'} '
              '${transfer.peer} ${transfer.fileName} '
              '${(transfer.progress * 100).toStringAsFixed(0)}% '
              '${formatBytes(transfer.speed.round())}/s',
      ];
}

class DccException implements Exception {
  const DccException(this.message);

  final String message;

  @override
  String toString() => message;
}
