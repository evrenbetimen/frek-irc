import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:frek_irc/dcc/dcc_manager.dart';
import 'package:frek_irc/dcc/dcc_protocol.dart';
import 'package:frek_irc/dcc/dcc_transfer.dart';

/// One end of an in-memory pipe: what one manager writes, the other reads.
class FakeChannel implements DccChannel {
  FakeChannel({this.remoteAddress = '127.0.0.1', this.remotePort = 5000});

  // Single-subscription so bytes that arrive before the reader attaches are
  // buffered, the way a socket behaves.
  final _incoming = StreamController<List<int>>();
  FakeChannel? peer;

  @override
  final String remoteAddress;

  @override
  final int remotePort;

  bool closed = false;

  @override
  Stream<List<int>> get data => _incoming.stream;

  @override
  void add(List<int> bytes) {
    if (closed) return;
    final target = peer;
    if (target == null || target.closed) return;
    // Deliver asynchronously, like a socket would.
    scheduleMicrotask(() {
      if (!target._incoming.isClosed) target._incoming.add(List<int>.of(bytes));
    });
  }

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    if (!_incoming.isClosed) await _incoming.close();
    // Closing one end of a socket also ends the far end's read stream, which is
    // how a receiver learns the transfer is over instead of waiting for bytes
    // that will never come.
    final other = peer;
    if (other != null && !other.closed) {
      other.closed = true;
      if (!other._incoming.isClosed) await other._incoming.close();
    }
  }
}

class FakeListener implements DccListener {
  FakeListener(this.port, this._channel);

  @override
  final int port;

  final FakeChannel _channel;

  @override
  Future<DccChannel> accept() async => _channel;

  @override
  Future<void> close() async {}
}

/// A tiny fake network: the sender's binder and the receiver's connector hand
/// out two ends of the same pipe.
class FakeNetwork {
  FakeChannel? _pending;

  DccBinder binderFor({int port = 42000}) {
    return () async {
      final listenerEnd = FakeChannel(remoteAddress: '127.0.0.1', remotePort: 51000);
      _pending = listenerEnd;
      return FakeListener(port, listenerEnd);
    };
  }

  DccConnector get connector => (String host, int port) async {
        final pending = _pending;
        if (pending == null) throw StateError('nothing listening on $host:$port');
        final dialerEnd = FakeChannel(remotePort: port);
        pending.peer = dialerEnd;
        dialerEnd.peer = pending;
        _pending = null;
        return dialerEnd;
      };
}

void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('frek-dcc-');
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  DccLimits limits({int maxBytes = 10 * 1024 * 1024}) => DccLimits(
        downloadDirectory: dir.path,
        maxBytes: maxBytes,
      );

  group('protocol', () {
    test('parses a plain DCC SEND', () {
      final offer = parseDccSend('SEND report.pdf 3232235777 5000 1024', nick: 'alice');
      expect(offer, isNotNull);
      expect(offer!.fileName, 'report.pdf');
      expect(offer.address, '192.168.1.1');
      expect(offer.port, 5000);
      expect(offer.size, 1024);
      expect(offer.reverse, isFalse);
    });

    test('parses a quoted name with spaces', () {
      final offer = parseDccSend('SEND "summer mix.mp3" 3232235777 5000 4096', nick: 'bob');
      expect(offer!.fileName, 'summer mix.mp3');
      expect(offer.size, 4096);
    });

    test('parses a reverse offer and carries the token', () {
      final offer = parseDccSend('SEND file.zip 3232235777 0 2048 abc123', nick: 'carol');
      expect(offer!.reverse, isTrue);
      expect(offer.token, 'abc123');
    });

    test('rejects malformed offers', () {
      expect(parseDccSend('SEND', nick: 'x'), isNull);
      expect(parseDccSend('CHAT hi 1234 1', nick: 'x'), isNull);
      expect(parseDccSend('SEND file 12345 notaport 10', nick: 'x'), isNull);
    });

    test('round-trips RESUME and ACCEPT', () {
      final resume = buildDccResume(
        fileName: 'movie.mkv',
        port: 5000,
        position: 4096,
        token: 'abc',
      );
      final parsed = parseDccResume(resume.replaceFirst('DCC ', ''))!;
      expect(parsed.fileName, 'movie.mkv');
      expect(parsed.port, 5000);
      expect(parsed.position, 4096);
      expect(parsed.token, 'abc');

      final accept = parseDccAccept(
        buildDccAccept(fileName: 'movie.mkv', port: 5000, position: 4096).replaceFirst('DCC ', ''),
      )!;
      expect(accept.position, 4096);
    });

    test('encodes and decodes acknowledgements', () {
      for (final value in <int>[0, 1, 4096, 0x01020304]) {
        expect(decodeAck(encodeAck(value)), value);
      }
    });

    test('sanitises hostile file names', () {
      expect(sanitiseFileName('../../etc/passwd'), 'passwd');
      expect(sanitiseFileName(r'C:\Windows\system32\evil.exe'), 'evil.exe');
      expect(sanitiseFileName('..hidden'), 'hidden');
      expect(sanitiseFileName('a\u0000b.txt'), 'a_b.txt');
      expect(sanitiseFileName(''), 'download');
      expect(sanitiseFileName('x' * 400).length, lessThanOrEqualTo(140));
    });
  });

  group('handshake', () {
    late List<String> outbound;
    late FakeNetwork network;
    late DccManager sender;
    late DccManager receiver;

    setUp(() {
      outbound = <String>[];
      network = FakeNetwork();
      late DccManager receiverRef;
      sender = DccManager(
        sendCtcp: (target, body) {
          outbound.add('$target|$body');
          scheduleMicrotask(() => receiverRef.handleCtcp(target, body));
        },
        localAddress: () => '10.0.0.2',
        limits: limits,
        binder: network.binderFor(),
      );
      receiver = DccManager(
        sendCtcp: (target, body) {
          outbound.add('$target|$body');
          scheduleMicrotask(() => sender.handleCtcp(target, body));
        },
        localAddress: () => '10.0.0.3',
        limits: limits,
        connector: network.connector,
      );
      receiverRef = receiver;
    });

    tearDown(() {
      sender.dispose();
      receiver.dispose();
    });

    test('a sender offers, the receiver accepts and bytes arrive intact', () async {
      final source = File('${dir.path}/payload.bin')
        ..writeAsBytesSync(List<int>.generate(40000, (index) => index % 251));

      final transfer = await sender.sendFile('alice', source.path);
      expect(transfer.state, isNot(DccState.completed));
      expect(
        outbound.firstWhere((line) => line.contains('DCC SEND')),
        startsWith('alice|DCC SEND payload.bin'),
      );

      // The receiver sees the offer through the CTCP callback the app uses.
      final offer = parseDccSend(
        outbound.firstWhere((line) => line.contains('DCC SEND')).split('|').last.substring(4),
        nick: 'frek',
      );
      final incoming = receiver.receiveOffer(offer!);
      expect(incoming, isNotNull);
      expect(incoming!.fileName, 'payload.bin');

      await receiver.accept(incoming.id);
      await _until(() => incoming.state == DccState.completed, 'receive completed');

      final saved = File(incoming.path).readAsBytesSync();
      expect(saved.length, 40000);
      expect(saved, source.readAsBytesSync());

      await _until(() => transfer.state == DccState.completed, 'send completed');
      expect(transfer.transferred, 40000);
    });

    test('a partial file resumes from the requested offset', () async {
      final source = File('${dir.path}/resume.bin')
        ..writeAsBytesSync(List<int>.generate(50000, (index) => (index * 7) % 256));
      final partial = List<int>.generate(20000, (index) => (index * 7) % 256);

      final transfer = await sender.sendFile('alice', source.path);
      final offer = parseDccSend(
        outbound.firstWhere((line) => line.contains('DCC SEND')).split('|').last.substring(4),
        nick: 'frek',
      )!;
      final incoming = receiver.receiveOffer(offer)!;
      // Pretend an earlier attempt wrote the first 20 000 bytes.
      File(incoming.path).writeAsBytesSync(partial);

      await receiver.accept(incoming.id);
      await _until(() => incoming.state == DccState.completed, 'resume completed');

      final saved = File(incoming.path).readAsBytesSync();
      expect(saved.length, 50000);
      expect(saved, source.readAsBytesSync());
      expect(incoming.resumedFrom, 20000);
      expect(outbound.any((line) => line.contains('RESUME')), isTrue);
      expect(outbound.any((line) => line.contains('ACCEPT')), isTrue);
      await _until(() => transfer.state == DccState.completed, 'sender finished');
    });

    test('a reverse offer makes the receiver listen and the sender dial back', () async {
      final source = File('${dir.path}/reverse.txt')..writeAsStringSync('hello over reverse dcc');
      final reverseNetwork = FakeNetwork();
      final sent = <String>[];
      late DccManager revSender;
      late DccManager revReceiver;
      revSender = DccManager(
        sendCtcp: (target, body) {
          sent.add(body);
          scheduleMicrotask(() => revReceiver.handleCtcp('frek', body));
        },
        localAddress: () => '10.0.0.2',
        limits: limits,
        connector: reverseNetwork.connector,
      );
      revReceiver = DccManager(
        sendCtcp: (target, body) {
          sent.add(body);
          scheduleMicrotask(() => revSender.handleCtcp('alice', body));
        },
        localAddress: () => '10.0.0.3',
        limits: limits,
        binder: reverseNetwork.binderFor(port: 47000),
      );
      addTearDown(revSender.dispose);
      addTearDown(revReceiver.dispose);

      final transfer = await revSender.sendFile('alice', source.path, reverse: true);
      expect(sent.first.contains(' 0 '), isTrue, reason: 'the offer has port 0');
      expect(transfer.state, isNot(DccState.completed));

      final offer = parseDccSend(sent.first.substring(4), nick: 'frek')!;
      final incoming = revReceiver.receiveOffer(offer)!;
      await revReceiver.accept(incoming.id);

      await _until(
        () => transfer.state == DccState.completed && incoming.state == DccState.completed,
        'reverse transfer completed',
        timeout: const Duration(seconds: 15),
      );
      expect(File(incoming.path).readAsStringSync(), 'hello over reverse dcc');
      expect(sent.any((body) => body.contains(' 47000 ')), isTrue);
    });

    test('an oversized offer is refused before any bytes move', () async {
      final small = DccManager(
        sendCtcp: (target, body) {},
        localAddress: () => '10.0.0.2',
        limits: () => limits(maxBytes: 1024),
      );
      addTearDown(small.dispose);
      final big = File('${dir.path}/big.bin')..writeAsBytesSync(List<int>.filled(4096, 1));
      expect(
        () => small.sendFile('alice', big.path),
        throwsA(isA<DccException>()),
      );
    });

    test('cancelling stops an in-flight transfer', () async {
      final source = File('${dir.path}/cancel.bin')
        ..writeAsBytesSync(List<int>.generate(200000, (index) => index % 199));
      final transfer = await sender.sendFile('alice', source.path);
      await receiver.accept(receiver.receiveOffer(
        parseDccSend(
          outbound.firstWhere((line) => line.contains('DCC SEND')).split('|').last.substring(4),
          nick: 'frek',
        )!,
      )!.id);
      await sender.cancel(transfer.id);
      expect(transfer.state, DccState.cancelled);
      // Cancelling has to close both ends' files: a handle left open keeps the
      // half-written download locked on Windows, where unlink is not enough.
      await _until(() {
        try {
          for (final entity in dir.listSync()) {
            entity.deleteSync(recursive: true);
          }
          return true;
        } on FileSystemException {
          return false;
        }
      }, 'both ends to release their files');
    });
  });

  test('formatBytes and formatDuration stay readable', () {
    expect(formatBytes(512), '512 B');
    expect(formatBytes(2048), '2.0 KB');
    expect(formatBytes(5 * 1024 * 1024), '5.0 MB');
    expect(formatDuration(const Duration(seconds: 30)), '30s');
    expect(formatDuration(const Duration(minutes: 3, seconds: 4)), '3m 4s');
  });
}

Future<void> _until(bool Function() condition, String what,
    {Duration timeout = const Duration(seconds: 10)}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('timed out waiting for $what');
}
