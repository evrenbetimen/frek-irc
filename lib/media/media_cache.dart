/// Disk cache for media thumbnails with a byte budget and a fetch size cap.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'link_preview.dart';

class MediaCache {
  MediaCache({
    required this.directory,
    this.maxBytes = 200 * 1024 * 1024,
    this.maxFileBytes = 12 * 1024 * 1024,
    HttpClient? client,
    this.timeout = const Duration(seconds: 15),
    bool Function(String url)? allowUrl,
  })  : _client = client ?? HttpClient(),
        _ownsClient = client == null,
        _allowUrl = allowUrl ?? isFetchableUrl;

  final Directory directory;
  final int maxBytes;
  final int maxFileBytes;
  final Duration timeout;
  final HttpClient _client;
  final bool _ownsClient;
  final bool Function(String url) _allowUrl;

  final Map<String, Future<File?>> _inflight = <String, Future<File?>>{};

  /// FNV-1a keeps cache keys stable and free of URL characters.
  static String keyFor(String url) {
    var hash = 0xcbf29ce484222325;
    for (final unit in url.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x100000001b3) & 0x7fffffffffffffff;
    }
    final extension = Uri.tryParse(url)?.pathSegments.isNotEmpty == true
        ? Uri.parse(url).pathSegments.last.split('.').last.toLowerCase()
        : '';
    final safeExtension = RegExp(r'^[a-z0-9]{1,5}$').hasMatch(extension) ? '.$extension' : '';
    return '${hash.toRadixString(16)}$safeExtension';
  }

  File fileFor(String url) => File('${directory.path}${Platform.pathSeparator}${keyFor(url)}');

  bool isCached(String url) => fileFor(url).existsSync();

  /// Downloads [url] once and returns the cached file, or null on any failure.
  Future<File?> fetch(String url) {
    if (!_allowUrl(url)) return Future<File?>.value();
    final cached = fileFor(url);
    if (cached.existsSync() && cached.lengthSync() > 0) {
      cached.setLastModifiedSync(DateTime.now());
      return Future<File?>.value(cached);
    }
    return _inflight.putIfAbsent(url, () => _download(url, cached).whenComplete(() {
          _inflight.remove(url);
        }));
  }

  Future<File?> _download(String url, File target) async {
    try {
      if (!directory.existsSync()) directory.createSync(recursive: true);
      final request = await _client.getUrl(Uri.parse(url)).timeout(timeout);
      request.headers.set(HttpHeaders.userAgentHeader, 'frek-irc/media');
      final response = await request.close().timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) return null;
      final declared = response.contentLength;
      if (declared > maxFileBytes) return null;

      final buffer = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(timeout)) {
        buffer.add(chunk);
        if (buffer.length > maxFileBytes) break;
      }
      final bytes = buffer.takeBytes();
      if (bytes.isEmpty || bytes.length > maxFileBytes) return null;
      final temporary = File('${target.path}.part');
      await temporary.writeAsBytes(bytes, flush: true);
      await temporary.rename(target.path);
      unawaited(_evictIfNeeded());
      return target;
    } catch (_) {
      return null;
    }
  }

  Future<void> _evictIfNeeded() async {
    try {
      if (!directory.existsSync()) return;
      final files = directory
          .listSync()
          .whereType<File>()
          .where((file) => !file.path.endsWith('.part'))
          .toList()
        ..sort((a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()));
      var total = files.fold<int>(0, (sum, file) => sum + file.lengthSync());
      for (final file in files) {
        if (total <= maxBytes) break;
        total -= file.lengthSync();
        try {
          file.deleteSync();
        } catch (_) {
          // A file in use is retried on the next pass.
        }
      }
    } catch (_) {
      // Eviction is best-effort.
    }
  }

  int get cachedBytes {
    if (!directory.existsSync()) return 0;
    return directory
        .listSync()
        .whereType<File>()
        .fold<int>(0, (sum, file) => sum + file.lengthSync());
  }

  void clear() {
    if (!directory.existsSync()) return;
    for (final file in directory.listSync().whereType<File>()) {
      try {
        file.deleteSync();
      } catch (_) {
        // Ignore files that are open.
      }
    }
  }

  void dispose() {
    if (_ownsClient) _client.close(force: true);
  }
}
