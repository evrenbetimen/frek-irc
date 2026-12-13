/// URL classification and Open Graph link previews.
///
/// Only public http(s) hosts are fetched: private ranges, loopback names and
/// non-http schemes never leave the machine.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class LinkPreview {
  const LinkPreview({
    required this.url,
    this.title = '',
    this.description = '',
    this.imageUrl = '',
    this.siteName = '',
  });

  final String url;
  final String title;
  final String description;
  final String imageUrl;
  final String siteName;

  bool get isEmpty => title.isEmpty && description.isEmpty && imageUrl.isEmpty && siteName.isEmpty;
}

enum MediaKind { image, video }

class MediaLink {
  const MediaLink(this.url, this.kind);

  final String url;
  final MediaKind kind;
}

const Set<String> _imageExtensions = <String>{
  'png',
  'jpg',
  'jpeg',
  'gif',
  'webp',
  'bmp',
  'avif',
  'heic',
};

const Set<String> _videoExtensions = <String>{'mp4', 'webm', 'mov', 'm4v'};

/// Finds the first http(s) URL in a message.
String? firstUrl(String text) {
  final match = RegExp(r'''https?://[^\s<>"']+''', caseSensitive: false).firstMatch(text);
  if (match == null) return null;
  var url = match.group(0)!;
  while (url.isNotEmpty && '.,);:!?'.contains(url[url.length - 1])) {
    url = url.substring(0, url.length - 1);
  }
  return url.isEmpty ? null : url;
}

List<String> allUrls(String text) {
  final out = <String>[];
  for (final match in RegExp(r'''https?://[^\s<>"']+''', caseSensitive: false).allMatches(text)) {
    var url = match.group(0)!;
    while (url.isNotEmpty && '.,);:!?'.contains(url[url.length - 1])) {
      url = url.substring(0, url.length - 1);
    }
    if (url.isNotEmpty) out.add(url);
  }
  return out;
}

MediaLink? firstMediaLink(String text) {
  for (final url in allUrls(text)) {
    final kind = mediaKindOf(url);
    if (kind != null) return MediaLink(url, kind);
  }
  return null;
}

MediaKind? mediaKindOf(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return null;
  final extension = uri.pathSegments.isEmpty ? '' : uri.pathSegments.last.split('.').last.toLowerCase();
  if (_imageExtensions.contains(extension)) return MediaKind.image;
  if (_videoExtensions.contains(extension)) return MediaKind.video;
  return null;
}

/// True for public http(s) URLs only.
bool isFetchableUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return false;
  if (uri.scheme != 'http' && uri.scheme != 'https') return false;
  final host = uri.host.toLowerCase();
  if (host.isEmpty) return false;
  if (host == 'localhost' || host.endsWith('.localhost') || host.endsWith('.local')) return false;
  if (host == '::1' || host == '[::1]') return false;
  if (host.startsWith('127.')) return false;
  if (host == '0.0.0.0') return false;
  if (host.startsWith('10.')) return false;
  if (host.startsWith('192.168.')) return false;
  if (host.startsWith('169.254.')) return false;
  if (RegExp(r'^172\.(1[6-9]|2[0-9]|3[01])\.').hasMatch(host)) return false;
  if (RegExp(r'^f[cd][0-9a-f]{2}:').hasMatch(host)) return false;
  if (RegExp(r'^fe80:').hasMatch(host)) return false;
  return true;
}

/// Reads Open Graph metadata with a hard timeout and a small read cap.
Future<LinkPreview?> fetchLinkPreview(
  String url, {
  Duration timeout = const Duration(seconds: 6),
  int maxBytes = 256 * 1024,
  HttpClient? client,
}) async {
  if (!isFetchableUrl(url)) return null;
  final http = client ?? HttpClient()..connectionTimeout = timeout;
  final owned = client == null;
  try {
    final request = await http.getUrl(Uri.parse(url)).timeout(timeout);
    request.headers.set(HttpHeaders.userAgentHeader, 'frek-irc/preview');
    final response = await request.close().timeout(timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) return null;
    final contentType = response.headers.contentType?.mimeType ?? '';
    if (!contentType.contains('html') && contentType.isNotEmpty && !contentType.contains('text')) {
      return null;
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(timeout)) {
      builder.add(chunk);
      if (builder.length >= maxBytes) break;
    }
    final body = utf8.decode(builder.takeBytes(), allowMalformed: true);
    return parseOpenGraph(url, body);
  } catch (_) {
    return null;
  } finally {
    if (owned) http.close(force: true);
  }
}

LinkPreview? parseOpenGraph(String url, String html) {
  String meta(String property) {
    final patterns = <RegExp>[
      RegExp(
        '<meta[^>]+property=["\\\']${RegExp.escape(property)}["\\\'][^>]*content=["\\\']([^"\\\']*)["\\\']',
        caseSensitive: false,
      ),
      RegExp(
        '<meta[^>]+content=["\\\']([^"\\\']*)["\\\'][^>]*property=["\\\']${RegExp.escape(property)}["\\\']',
        caseSensitive: false,
      ),
      RegExp(
        '<meta[^>]+name=["\\\']${RegExp.escape(property)}["\\\'][^>]*content=["\\\']([^"\\\']*)["\\\']',
        caseSensitive: false,
      ),
    ];
    for (final pattern in patterns) {
      final match = pattern.firstMatch(html);
      if (match != null) return _unescape(match.group(1) ?? '').trim();
    }
    return '';
  }

  String documentTitle() {
    final match = RegExp(r'<title[^>]*>(.*?)</title>', caseSensitive: false, dotAll: true)
        .firstMatch(html);
    return match == null ? '' : _unescape(match.group(1) ?? '').trim();
  }

  final preview = LinkPreview(
    url: url,
    title: meta('og:title').isEmpty ? documentTitle() : meta('og:title'),
    description: meta('og:description').isEmpty ? meta('description') : meta('og:description'),
    imageUrl: meta('og:image'),
    siteName: meta('og:site_name'),
  );
  return preview.isEmpty ? null : preview;
}

String _unescape(String value) => value
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&nbsp;', ' ');
