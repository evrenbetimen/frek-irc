import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frek_irc/irc/capabilities.dart';
import 'package:frek_irc/irc/sasl.dart';

void main() {
  group('CAP negotiation', () {
    test('requests only advertised capabilities and finishes the handshake', () {
      final negotiator = CapNegotiator(wanted: const ['server-time', 'echo-message', 'bogus']);

      expect(negotiator.begin(), ['CAP LS 302']);

      final listing = negotiator.handleCap(['*', 'LS', 'server-time echo-message away-notify']);
      expect(listing.lines, ['CAP REQ :server-time echo-message']);
      expect(negotiator.available, {'server-time', 'echo-message', 'away-notify'});

      final ack = negotiator.handleCap(['*', 'ACK', 'server-time echo-message']);
      expect(ack.lines, ['CAP END']);
      expect(ack.completed, isTrue);
      expect(negotiator.enabled, {'server-time', 'echo-message'});
      expect(negotiator.negotiationComplete, isTrue);
    });

    test('collects multi-line LS before requesting', () {
      final negotiator = CapNegotiator(wanted: const ['batch', 'chathistory']);
      negotiator.begin();

      final first = negotiator.handleCap(['*', 'LS', '*', 'batch']);
      expect(first.lines, isEmpty);

      final second = negotiator.handleCap(['*', 'LS', 'chathistory sasl']);
      expect(second.lines, ['CAP REQ :batch chathistory']);
    });

    test('skips SASL when no credentials are configured', () {
      final negotiator = CapNegotiator(wanted: const ['server-time', 'sasl']);
      negotiator.begin();
      final listing = negotiator.handleCap(['*', 'LS', 'server-time sasl']);
      expect(listing.lines, ['CAP REQ :server-time']);
    });

    test('runs SASL PLAIN to completion', () {
      final negotiator = CapNegotiator(
        wanted: const ['sasl', 'server-time'],
        credentials: const SaslCredentials(
          mechanism: SaslMechanism.plain,
          account: 'frek',
          password: 'hunter2',
        ),
      );
      negotiator.begin();

      negotiator.handleCap(['*', 'LS', 'sasl server-time']);
      final ack = negotiator.handleCap(['*', 'ACK', 'sasl server-time']);
      expect(ack.lines, ['AUTHENTICATE PLAIN']);
      expect(ack.saslStarted, isTrue);

      final challenge = negotiator.handleAuthenticate('+');
      expect(challenge.lines, hasLength(1));
      final payload = challenge.lines.single.replaceFirst('AUTHENTICATE ', '');
      expect(payload, SaslCodec.plainPayload(account: 'frek', password: 'hunter2'));

      final success = negotiator.handleNumeric(903, 'SASL authentication successful', account: 'frek');
      expect(success.lines, ['CAP END']);
      expect(success.saslSucceeded, isTrue);
      expect(success.account, 'frek');
      expect(negotiator.negotiationComplete, isTrue);
    });

    test('SASL EXTERNAL sends an empty response', () {
      final negotiator = CapNegotiator(
        wanted: const ['sasl'],
        credentials: const SaslCredentials(mechanism: SaslMechanism.external),
      );
      negotiator.begin();
      negotiator.handleCap(['*', 'LS', 'sasl']);
      final ack = negotiator.handleCap(['*', 'ACK', 'sasl']);
      expect(ack.lines, ['AUTHENTICATE EXTERNAL']);
      final response = negotiator.handleAuthenticate('+');
      expect(response.lines, ['AUTHENTICATE +']);
    });

    test('reports SASL failure and still ends negotiation', () {
      final negotiator = CapNegotiator(
        wanted: const ['sasl'],
        credentials: const SaslCredentials(
          mechanism: SaslMechanism.plain,
          account: 'frek',
          password: 'wrong',
        ),
      );
      negotiator.begin();
      negotiator.handleCap(['*', 'LS', 'sasl']);
      negotiator.handleCap(['*', 'ACK', 'sasl']);
      negotiator.handleAuthenticate('+');

      final failure = negotiator.handleNumeric(904, 'SASL authentication failed');
      expect(failure.saslFailure, contains('SASL'));
      expect(failure.lines, ['CAP END']);
      expect(negotiator.saslActive, isFalse);
    });

    test('a NAK removes the capability and keeps going', () {
      final negotiator = CapNegotiator(wanted: const ['server-time', 'batch', 'chathistory']);
      negotiator.begin();
      negotiator.handleCap(['*', 'LS', 'server-time batch chathistory']);

      final nak = negotiator.handleCap(['*', 'NAK', 'batch chathistory']);
      expect(nak.rejected, {'batch', 'chathistory'});
      expect(nak.lines, ['CAP REQ :server-time']);
      expect(negotiator.enabled, isEmpty);
    });

    test('degrades when the server does not know CAP', () {
      final negotiator = CapNegotiator(wanted: const ['server-time']);
      negotiator.begin();
      final result = negotiator.handleCapUnsupported();
      expect(result.completed, isTrue);
      expect(result.rejected, {'server-time'});
      expect(result.lines, ['CAP END']);
      expect(negotiator.negotiationComplete, isTrue);
    });

    test('tracks CAP NEW and DEL after registration', () {
      final negotiator = CapNegotiator(wanted: const ['server-time']);
      negotiator.begin();
      negotiator.handleCap(['*', 'LS', 'server-time']);
      negotiator.handleCap(['*', 'ACK', 'server-time']);

      final added = negotiator.handleCap(['*', 'NEW', 'draft/typing']);
      expect(negotiator.available, contains('draft/typing'));
      expect(added.warnings.single, contains('draft/typing'));

      negotiator.handleCap(['*', 'DEL', 'server-time']);
      expect(negotiator.available, isNot(contains('server-time')));
      expect(negotiator.enabled, isNot(contains('server-time')));
    });

    test('caps are chunked into request lines under the protocol limit', () {
      final many = List<String>.generate(40, (i) => 'draft/very-long-capability-name-$i');
      final lines = buildCapRequests(many);
      expect(lines.length, greaterThan(1));
      for (final line in lines) {
        expect(line.length, lessThan(460));
        expect(line, startsWith('CAP REQ :'));
      }
      final flattened = lines
          .map((line) => line.substring('CAP REQ :'.length))
          .expand((caps) => caps.split(' '))
          .toList();
      expect(flattened, many);
    });
  });

  group('SASL codec', () {
    test('PLAIN payload is authzid NUL authcid NUL password', () {
      final encoded = SaslCodec.plainPayload(account: 'alice', password: 's3cret');
      expect(encoded, base64Encode(utf8.encode('\u0000alice\u0000s3cret')));
    });

    test('honours an authorization identity', () {
      final encoded = SaslCodec.plainPayload(
        account: 'alice',
        password: 'pw',
        authorizeAs: 'admin',
      );
      expect(encoded, base64Encode(utf8.encode('admin\u0000alice\u0000pw')));
    });

    test('splits long payloads into 400 byte chunks with a terminator', () {
      final payload = 'a' * 800;
      final lines = SaslCodec.authenticateLines(payload);
      expect(lines, hasLength(3));
      expect(lines[0].length, 'AUTHENTICATE '.length + 400);
      expect(lines[1].length, 'AUTHENTICATE '.length + 400);
      expect(lines[2], 'AUTHENTICATE +');
    });
  });
}
