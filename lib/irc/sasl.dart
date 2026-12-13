/// SASL authentication: PLAIN and EXTERNAL.
library;

import 'dart:convert';

import 'capabilities.dart';

enum SaslMechanism {
  plain('PLAIN'),
  external('EXTERNAL');

  const SaslMechanism(this.wireName);

  final String wireName;
}

class SaslCredentials {
  const SaslCredentials({
    required this.mechanism,
    this.account = '',
    this.password = '',
    this.authorizeAs,
  });

  final SaslMechanism mechanism;
  final String account;
  final String password;
  final String? authorizeAs;

  /// Payload for the first `AUTHENTICATE` reply. EXTERNAL sends an empty
  /// response unless an authorization identity was configured.
  String get initialResponse {
    switch (mechanism) {
      case SaslMechanism.plain:
        return SaslCodec.plainPayload(
          account: account,
          password: password,
          authorizeAs: authorizeAs,
        );
      case SaslMechanism.external:
        final id = authorizeAs;
        return id == null || id.isEmpty ? '' : base64Encode(utf8.encode(id));
    }
  }
}

class SaslCodec {
  const SaslCodec._();

  /// `authzid \0 authcid \0 password`, base64 encoded.
  static String plainPayload({
    required String account,
    required String password,
    String? authorizeAs,
  }) {
    final payload = '${authorizeAs ?? ''}\u0000$account\u0000$password';
    return base64Encode(utf8.encode(payload));
  }

  /// SASL payloads go out in 400 byte chunks, and a payload that is empty or
  /// an exact multiple of 400 needs a terminating `+`.
  static List<String> authenticateLines(String payload) {
    if (payload.isEmpty) return const ['AUTHENTICATE +'];
    final lines = <String>[];
    for (var offset = 0; offset < payload.length; offset += 400) {
      final end = (offset + 400).clamp(0, payload.length);
      lines.add('AUTHENTICATE ${payload.substring(offset, end)}');
    }
    if (payload.length % 400 == 0) {
      lines.add('AUTHENTICATE +');
    }
    return lines;
  }
}

/// Result of feeding one CAP/AUTHENTICATE/numeric line into [CapNegotiator].
class CapResult {
  const CapResult({
    this.lines = const <String>[],
    this.rejected = const <String>{},
    this.enabledNow = const <String>{},
    this.saslStarted = false,
    this.saslSucceeded = false,
    this.account,
    this.saslFailure,
    this.completed = false,
    this.warnings = const <String>[],
  });

  final List<String> lines;
  final Set<String> rejected;
  final Set<String> enabledNow;
  final bool saslStarted;
  final bool saslSucceeded;
  final String? account;
  final String? saslFailure;
  final bool completed;
  final List<String> warnings;

  bool get isEmpty => lines.isEmpty && !saslStarted && !completed && saslFailure == null;
}

enum CapPhase { idle, listing, requesting, authenticating, done }

/// CAP 302 negotiation state machine.
///
/// Pure logic: it takes parsed server messages in and returns the lines the
/// client must write. That keeps the whole handshake unit-testable without a
/// socket and without widgets.
class CapNegotiator {
  CapNegotiator({
    required Iterable<String> wanted,
    this.credentials,
    this.disconnectOnSaslFailure = false,
  }) : wanted = List<String>.unmodifiable(wanted);

  final List<String> wanted;
  final SaslCredentials? credentials;
  final bool disconnectOnSaslFailure;

  CapPhase phase = CapPhase.idle;
  final Set<String> available = <String>{};
  final Set<String> enabled = <String>{};
  final Set<String> rejected = <String>{};

  bool _saslRequested = false;
  bool _saslSucceeded = false;
  String? _saslFailure;
  bool _sentEnd = false;
  bool _saslAvailable = false;

  bool get negotiationComplete => phase == CapPhase.done;
  bool get saslSupported => _saslAvailable;
  bool get saslActive => _saslRequested && !_saslSucceeded && _saslFailure == null;

  /// Human readable reason when SASL failed or was rejected.
  String? get saslFailure => _saslFailure;

  /// First line to send after the TCP connection opens.
  List<String> begin() {
    if (phase != CapPhase.idle) return const [];
    phase = CapPhase.listing;
    return const ['CAP LS 302'];
  }

  /// Feeds a `CAP` message.
  CapResult handleCap(List<String> params) {
    if (params.length < 2) return const CapResult();
    final subcommand = params[1].toUpperCase();
    final multiLine = params.length >= 4 && params[2] == '*';
    final payload = params.last;

    switch (subcommand) {
      case 'LS':
        available.addAll(_splitCaps(payload));
        _saslAvailable = available.contains(CapNames.sasl);
        if (multiLine) return const CapResult();
        final lines = _requestAvailable();
        return CapResult(lines: lines, completed: _sentEnd);
      case 'ACK':
        final acked = _splitCaps(payload);
        enabled.addAll(acked);
        _saslRequested = _saslRequested || acked.contains(CapNames.sasl);
        final lines = <String>[];
        if (acked.contains(CapNames.sasl) && !_saslSucceeded && _saslFailure == null) {
          lines.addAll(_startSasl());
        }
        if (!_saslRequested) {
          lines.addAll(_finish());
        }
        return CapResult(
          lines: lines,
          enabledNow: acked.toSet(),
          saslStarted: acked.contains(CapNames.sasl),
          completed: _sentEnd,
        );
      case 'NAK':
        final nacked = _splitCaps(payload);
        rejected.addAll(nacked);
        enabled.removeAll(nacked);
        _saslFailure ??= nacked.contains(CapNames.sasl) ? 'server rejected SASL' : null;
        final lines = <String>[];
        final remaining = wanted.where(
          (cap) => available.contains(cap) && !rejected.contains(cap) && !enabled.contains(cap),
        );
        if (remaining.isNotEmpty) {
          lines.addAll(buildCapRequests(remaining));
        } else {
          lines.addAll(_finish());
        }
        return CapResult(
          lines: lines,
          rejected: nacked.toSet(),
          saslFailure: nacked.contains(CapNames.sasl) ? 'server rejected SASL' : null,
          completed: _sentEnd,
        );
      case 'NEW':
        final added = _splitCaps(payload);
        available.addAll(added);
        return CapResult(enabledNow: const {}, warnings: ['server added caps: ${added.join(' ')}']);
      case 'DEL':
        final removed = _splitCaps(payload);
        available.removeAll(removed);
        enabled.removeAll(removed);
        return CapResult(warnings: ['server removed caps: ${removed.join(' ')}']);
      default:
        return const CapResult();
    }
  }

  /// Feeds an `AUTHENTICATE <challenge>` line from the server.
  CapResult handleAuthenticate(String challenge) {
    final credentials = this.credentials;
    if (credentials == null || !_saslRequested) {
      return const CapResult();
    }
    if (phase == CapPhase.done) return const CapResult();
    phase = CapPhase.authenticating;
    if (challenge == '*') {
      _saslFailure = 'server aborted SASL';
      return CapResult(
        lines: _finish(),
        saslFailure: _saslFailure,
        completed: _sentEnd,
      );
    }
    return CapResult(
      lines: SaslCodec.authenticateLines(credentials.initialResponse),
      saslStarted: true,
    );
  }

  /// Feeds SASL related numerics: 900, 903, 904, 905, 906, 907.
  CapResult handleNumeric(int numeric, String text, {String? account}) {
    switch (numeric) {
      case 900:
      case 903:
        _saslSucceeded = true;
        final lines = <String>[];
        if (!_sentEnd) lines.addAll(_finish());
        return CapResult(
          lines: lines,
          saslSucceeded: true,
          account: account,
          completed: _sentEnd,
        );
      case 904:
      case 905:
      case 906:
      case 907:
        _saslFailure = text.isEmpty ? 'SASL authentication failed ($numeric)' : text;
        final lines = <String>[];
        if (!_sentEnd) lines.addAll(_finish());
        return CapResult(lines: lines, saslFailure: _saslFailure, completed: _sentEnd);
      default:
        return const CapResult();
    }
  }

  /// Called when the server answers `CAP` with 421 (unknown command).
  CapResult handleCapUnsupported() {
    if (_sentEnd) return const CapResult();
    for (final capability in wanted) {
      rejected.add(capability);
    }
    return CapResult(lines: _finish(), completed: true, rejected: wanted.toSet());
  }

  List<String> _requestAvailable() {
    phase = CapPhase.requesting;
    final request = <String>[];
    for (final capability in wanted) {
      if (!available.contains(capability)) continue;
      if (capability == CapNames.sasl && credentials == null) continue;
      request.add(capability);
    }
    if (request.isEmpty) return _finish();
    return buildCapRequests(request);
  }

  List<String> _startSasl() {
    final credentials = this.credentials;
    if (credentials == null) return const [];
    phase = CapPhase.authenticating;
    _saslRequested = true;
    return <String>['AUTHENTICATE ${credentials.mechanism.wireName}'];
  }

  List<String> _finish() {
    if (_sentEnd) return const [];
    _sentEnd = true;
    phase = CapPhase.done;
    return const ['CAP END'];
  }

  static List<String> _splitCaps(String payload) {
    return payload
        .split(' ')
        .map((cap) => cap.trim())
        .where((cap) => cap.isNotEmpty && cap != '*')
        .toList(growable: false);
  }
}
