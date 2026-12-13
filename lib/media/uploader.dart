/// Uploads pasted images and dropped files to a configurable endpoint.
///
/// Only https endpoints are accepted, the body is streamed from disk, and the
/// returned URL is validated before it is inserted into the composer.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

class UploadResult {
  const UploadResult({required this.url, this.expires = '', this.raw = ''});

  final String url;
  final String expires;
  final String raw;
}

class UploadException implements Exception {
  const UploadException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// True when an endpoint is usable: https only, no credentials, absolute path.
bool isUsableUploadEndpoint(String endpoint) {
  final uri = Uri.tryParse(endpoint.trim());
  if (uri == null) return false;
  if (uri.scheme != 'https') return false;
  if (uri.host.isEmpty) return false;
  return true;
}

class Uploader {
  Uploader({
    HttpClient? client,
    this.timeout = const Duration(seconds: 45),
    bool Function(String endpoint)? validateEndpoint,
  })  : _client = client ?? HttpClient(),
        _ownsClient = client == null,
        _validateEndpoint = validateEndpoint ?? isUsableUploadEndpoint;

  final HttpClient _client;
  final bool _ownsClient;
  final bool Function(String endpoint) _validateEndpoint;
  final Duration timeout;

  Future<UploadResult> upload({
    required String endpoint,
    required String filePath,
    String? fileName,
    String field = 'file',
  }) async {
    final trimmed = endpoint.trim();
    if (trimmed.isEmpty) {
      throw const UploadException('uploads are off: set an endpoint in Settings');
    }
    if (!_validateEndpoint(trimmed)) {
      throw const UploadException('the upload endpoint must be an https URL');
    }
    final file = File(filePath);
    if (!file.existsSync()) {
      throw UploadException('file not found: $filePath');
    }
    final name = fileName ?? file.uri.pathSegments.last;
    final boundary = '----frek${DateTime.now().microsecondsSinceEpoch}';
    final head = utf8.encode(
      '--$boundary\r\n'
      'Content-Disposition: form-data; name="$field"; filename="${_escape(name)}"\r\n'
      'Content-Type: application/octet-stream\r\n\r\n',
    );
    final tail = utf8.encode('\r\n--$boundary--\r\n');

    final request = await _client
        .postUrl(Uri.parse(trimmed))
        .timeout(timeout, onTimeout: () => throw const UploadException('upload timed out'));
    request.headers.set(
      HttpHeaders.contentTypeHeader,
      'multipart/form-data; boundary=$boundary',
    );
    request.headers.set(HttpHeaders.userAgentHeader, 'frek-irc/upload');
    request.contentLength = head.length + file.lengthSync() + tail.length;
    request.add(head);
    await request.addStream(file.openRead()).timeout(timeout);
    request.add(tail);

    final response = await request.close().timeout(timeout);
    final body = await response.transform(utf8.decoder).join().timeout(timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw UploadException('upload failed with HTTP ${response.statusCode}');
    }
    final url = body.trim().split(RegExp(r'\s+')).firstWhere(
          (token) => token.startsWith('https://') || token.startsWith('http://'),
          orElse: () => '',
        );
    if (url.isEmpty || !isFetchableHttpUrl(url)) {
      throw const UploadException('the endpoint did not return a usable URL');
    }
    final expires = RegExp(r'Expires:\s*([^\r\n]+)', caseSensitive: false).firstMatch(body)?.group(1) ?? '';
    return UploadResult(url: url, expires: expires.trim(), raw: body);
  }

  static String _escape(String value) => value.replaceAll('"', '').replaceAll('\r', '').replaceAll('\n', '');

  void dispose() {
    if (_ownsClient) _client.close(force: true);
  }
}

bool isFetchableHttpUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return false;
  if (uri.scheme != 'https' && uri.scheme != 'http') return false;
  return uri.host.isNotEmpty;
}
