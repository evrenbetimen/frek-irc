/// Parsing and formatting for CTCP DCC lines.
library;

import 'dart:convert';

import 'dcc_transfer.dart';

/// `DCC SEND` carries the file name, address, port, size and an optional token.
/// Names with spaces arrive either quoted or bare; both are handled.
DccOffer? parseDccSend(String body, {required String nick}) {
  final parsed = _split(body);
  if (parsed.length < 5) return null;
  if (parsed[0].toUpperCase() != 'SEND') return null;
  final fileName = parsed[1];
  if (fileName.isEmpty) return null;
  final port = int.tryParse(parsed[3]);
  final size = int.tryParse(parsed[4]);
  if (port == null || size == null || port < 0 || port > 65535 || size < 0) return null;
  return DccOffer(
    nick: nick,
    fileName: fileName,
    address: _decodeAddress(parsed[2]),
    port: port,
    size: size,
    token: parsed.length > 5 ? parsed[5] : '',
  );
}

/// `DCC RESUME <file> <port> <position> [token]`.
({String fileName, int port, int position, String token})? parseDccResume(String body) =>
    _parsePosition('RESUME', body);

/// `DCC ACCEPT <file> <port> <position> [token]`.
({String fileName, int port, int position, String token})? parseDccAccept(String body) =>
    _parsePosition('ACCEPT', body);

({String fileName, int port, int position, String token})? _parsePosition(
  String keyword,
  String body,
) {
  final parsed = _split(body);
  if (parsed.length < 4) return null;
  if (parsed[0].toUpperCase() != keyword) return null;
  final port = int.tryParse(parsed[2]);
  final position = int.tryParse(parsed[3]);
  if (port == null || position == null) return null;
  return (
    fileName: parsed[1],
    port: port,
    position: position,
    token: parsed.length > 4 ? parsed[4] : '',
  );
}

String buildDccSend({
  required String fileName,
  required String address,
  required int port,
  required int size,
  String token = '',
}) {
  final safeName = fileName.contains(' ') ? '"$fileName"' : fileName;
  final tokenPart = token.isEmpty ? '' : ' $token';
  return 'DCC SEND $safeName ${_encodeAddress(address)} $port $size$tokenPart';
}

String buildDccResume({
  required String fileName,
  required int port,
  required int position,
  String token = '',
}) {
  final safeName = fileName.contains(' ') ? '"$fileName"' : fileName;
  final tokenPart = token.isEmpty ? '' : ' $token';
  return 'DCC RESUME $safeName $port $position$tokenPart';
}

String buildDccAccept({
  required String fileName,
  required int port,
  required int position,
  String token = '',
}) {
  final safeName = fileName.contains(' ') ? '"$fileName"' : fileName;
  final tokenPart = token.isEmpty ? '' : ' $token';
  return 'DCC ACCEPT $safeName $port $position$tokenPart';
}

List<String> _split(String body) {
  final trimmed = body.trim();
  if (trimmed.isEmpty) return const <String>[];
  if (!trimmed.contains('"')) return trimmed.split(RegExp(r'\s+'));
  final out = <String>[];
  final buffer = StringBuffer();
  var quoted = false;
  for (final char in trimmed.split('')) {
    if (char == '"') {
      quoted = !quoted;
      continue;
    }
    if (!quoted && char == ' ') {
      if (buffer.isNotEmpty) {
        out.add(buffer.toString());
        buffer.clear();
      }
      continue;
    }
    buffer.write(char);
  }
  if (buffer.isNotEmpty) out.add(buffer.toString());
  return out;
}

String _decodeAddress(String value) {
  final numeric = int.tryParse(value);
  if (numeric == null || numeric < 0) return value;
  return '${(numeric >> 24) & 0xff}.${(numeric >> 16) & 0xff}.${(numeric >> 8) & 0xff}.${numeric & 0xff}';
}

String _encodeAddress(String value) {
  final parts = value.split('.');
  if (parts.length != 4) return value;
  var total = 0;
  for (final part in parts) {
    final octet = int.tryParse(part);
    if (octet == null || octet < 0 || octet > 255) return value;
    total = (total << 8) | octet;
  }
  return '$total';
}

/// A 4-byte big-endian acknowledgement carrying the cumulative byte count.
int decodeAck(List<int> bytes) {
  if (bytes.length < 4) return 0;
  return (bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3];
}

List<int> encodeAck(int position) => <int>[
      (position >> 24) & 0xff,
      (position >> 16) & 0xff,
      (position >> 8) & 0xff,
      position & 0xff,
    ];

/// Strips anything that could escape the download folder or confuse a shell.
String sanitiseFileName(String raw, {int maxLength = 140}) {
  var name = raw.split(RegExp(r'[\\/]')).last;
  name = name.replaceAll(RegExp(r'[\x00-\x1f\x7f<>:"|?*]'), '_');
  name = name.trim();
  while (name.startsWith('.')) {
    name = name.substring(1);
  }
  if (name.length > maxLength) {
    final dot = name.lastIndexOf('.');
    final extension = dot > 0 && name.length - dot <= 12 ? name.substring(dot) : '';
    name = name.substring(0, maxLength - extension.length) + extension;
  }
  if (name.isEmpty) name = 'download';
  return name;
}

bool looksLikeText(List<int> bytes) {
  for (final byte in bytes) {
    if (byte == 0) return false;
  }
  return true;
}

String utf8Preview(List<int> bytes, {int max = 80}) =>
    utf8.decode(bytes.take(max).toList(), allowMalformed: true);
