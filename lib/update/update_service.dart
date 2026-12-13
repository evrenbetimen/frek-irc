import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'package:frek_irc/app_info.dart';

/// The manifest published next to each release DMG.
class UpdateManifest {
  const UpdateManifest({
    required this.version,
    required this.build,
    required this.url,
    required this.sha256,
    this.sizeBytes,
    this.notes,
    this.publishedAt,
  });

  final String version;
  final int build;
  final String url;
  final String sha256;
  final int? sizeBytes;
  final String? notes;
  final DateTime? publishedAt;

  /// Parses a manifest body, throwing [FormatException] on anything unusable so
  /// the caller can report a broken feed instead of silently staying quiet.
  factory UpdateManifest.parse(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('update manifest is not a JSON object');
    }
    return UpdateManifest.fromJson(decoded);
  }

  factory UpdateManifest.fromJson(Map<String, dynamic> json) {
    final version = (json['version'] as String?)?.trim();
    final url = (json['url'] as String?)?.trim();
    final sha = (json['sha256'] as String?)?.trim().toLowerCase();
    if (version == null || version.isEmpty) {
      throw const FormatException('update manifest has no version');
    }
    if (url == null || url.isEmpty) {
      throw const FormatException('update manifest has no download url');
    }
    if (sha == null || !RegExp(r'^[0-9a-f]{64}$').hasMatch(sha)) {
      throw const FormatException('update manifest has no sha256');
    }
    final build = json['build'];
    final size = json['size'];
    final published = json['published_at'] as String?;
    return UpdateManifest(
      version: version.startsWith('v') ? version.substring(1) : version,
      build: build is int ? build : int.tryParse('$build') ?? 0,
      url: url,
      sha256: sha,
      sizeBytes: size is int ? size : int.tryParse('$size'),
      notes: json['notes'] as String?,
      publishedAt: published == null ? null : DateTime.tryParse(published),
    );
  }

  bool isNewerThan({required String version, required int build}) {
    final order = compareVersions(this.version, version);
    if (order != 0) return order > 0;
    return this.build > build;
  }
}

/// Compares dotted versions numerically, ignoring a leading `v` and any
/// `-prerelease`/`+build` suffix. A prerelease sorts below its release.
int compareVersions(String a, String b) {
  final left = _parse(a);
  final right = _parse(b);
  final length = left.numbers.length > right.numbers.length
      ? left.numbers.length
      : right.numbers.length;
  for (var i = 0; i < length; i++) {
    final l = i < left.numbers.length ? left.numbers[i] : 0;
    final r = i < right.numbers.length ? right.numbers[i] : 0;
    if (l != r) return l > r ? 1 : -1;
  }
  if (left.prerelease == right.prerelease) return 0;
  if (left.prerelease.isEmpty) return 1;
  if (right.prerelease.isEmpty) return -1;
  return left.prerelease.compareTo(right.prerelease);
}

({List<int> numbers, String prerelease}) _parse(String version) {
  var value = version.trim();
  if (value.startsWith('v') || value.startsWith('V')) value = value.substring(1);
  final plus = value.indexOf('+');
  if (plus >= 0) value = value.substring(0, plus);
  var prerelease = '';
  final dash = value.indexOf('-');
  if (dash >= 0) {
    prerelease = value.substring(dash + 1);
    value = value.substring(0, dash);
  }
  final numbers = value
      .split('.')
      .map((part) => int.tryParse(part.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
      .toList();
  if (numbers.isEmpty) numbers.add(0);
  return (numbers: numbers, prerelease: prerelease);
}

enum UpdateStatus { idle, checking, available, downloading, ready, failed }

/// Where a check landed, so the About panel can render one line per state.
class UpdateResult {
  const UpdateResult({
    required this.status,
    this.manifest,
    this.message,
    this.file,
    this.verified = false,
    this.progress = 0,
  });

  final UpdateStatus status;
  final UpdateManifest? manifest;
  final String? message;
  final File? file;
  final bool verified;
  final double progress;

  bool get updateAvailable => manifest != null && status != UpdateStatus.idle;
}

/// Checks the release feed, downloads the DMG and verifies it before anything
/// is opened. Nothing here talks to the network outside [fetchLatest] and
/// [download].
class UpdateService {
  UpdateService({
    this.manifestUrl = AppInfo.updateManifestUrl,
    this.currentVersion = AppInfo.version,
    this.currentBuild = AppInfo.build,
    this.timeout = const Duration(seconds: 10),
  });

  final String manifestUrl;
  final String currentVersion;
  final int currentBuild;
  final Duration timeout;

  /// Returns the manifest only when it is newer than this build, so a stale
  /// feed never nags.
  Future<UpdateResult> check() async {
    final fetched = await fetchLatest();
    if (fetched.status == UpdateStatus.failed) return fetched;
    final manifest = fetched.manifest;
    if (manifest == null || !manifest.isNewerThan(version: currentVersion, build: currentBuild)) {
      return UpdateResult(
        status: UpdateStatus.idle,
        message: fetched.message ?? 'Frek IRC $currentVersion is the latest release.',
      );
    }
    return UpdateResult(status: UpdateStatus.available, manifest: manifest);
  }

  Future<UpdateResult> fetchLatest() async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client.getUrl(Uri.parse(manifestUrl)).timeout(timeout);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        return UpdateResult(
          status: UpdateStatus.failed,
          message: 'The release feed answered ${response.statusCode}.',
        );
      }
      final body = await response.transform(utf8.decoder).join().timeout(timeout);
      final manifest = UpdateManifest.parse(body);
      return UpdateResult(status: UpdateStatus.available, manifest: manifest);
    } on TimeoutException {
      return const UpdateResult(status: UpdateStatus.failed, message: 'The release feed timed out.');
    } on FormatException catch (error) {
      return UpdateResult(status: UpdateStatus.failed, message: 'Unreadable release feed: ${error.message}');
    } catch (error) {
      return UpdateResult(
        status: UpdateStatus.failed,
        message: 'Could not reach the release feed ($error).',
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Streams the DMG into [directory], hashing as it goes, and deletes the file
  /// when the digest does not match.
  Future<UpdateResult> download(
    UpdateManifest manifest, {
    required Directory directory,
    void Function(double progress)? onProgress,
  }) async {
    final name = Uri.parse(manifest.url).pathSegments.isEmpty
        ? 'Frek-IRC-${manifest.version}.dmg'
        : Uri.parse(manifest.url).pathSegments.last;
    final target = File('${directory.path}${Platform.pathSeparator}$name');
    if (await target.exists()) await target.delete();

    final client = HttpClient()..connectionTimeout = timeout;
    IOSink? sink;
    try {
      final request = await client.getUrl(Uri.parse(manifest.url)).timeout(timeout);
      final response = await request.close().timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        return UpdateResult(
          status: UpdateStatus.failed,
          manifest: manifest,
          message: 'The download answered ${response.statusCode}.',
        );
      }
      sink = target.openWrite();
      final digestSink = _DigestSink();
      final digestInput = sha256.startChunkedConversion(digestSink);
      final expected = manifest.sizeBytes ?? response.contentLength;
      var received = 0;
      await for (final chunk in response) {
        digestInput.add(chunk);
        sink.add(chunk);
        received += chunk.length;
        if (expected > 0) onProgress?.call(received / expected);
      }
      await sink.flush();
      await sink.close();
      sink = null;
      digestInput.close();

      final actual = digestSink.value.toString();
      if (actual != manifest.sha256) {
        await target.delete();
        return UpdateResult(
          status: UpdateStatus.failed,
          manifest: manifest,
          message: 'Checksum mismatch: expected ${manifest.sha256.substring(0, 12)}…, got ${actual.substring(0, 12)}….',
        );
      }
      onProgress?.call(1);
      return UpdateResult(
        status: UpdateStatus.ready,
        manifest: manifest,
        file: target,
        verified: true,
        message: 'Verified sha256 and saved to ${target.path}',
      );
    } on TimeoutException {
      return UpdateResult(
        status: UpdateStatus.failed,
        manifest: manifest,
        message: 'The download timed out.',
      );
    } catch (error) {
      return UpdateResult(
        status: UpdateStatus.failed,
        manifest: manifest,
        message: 'The download failed ($error).',
      );
    } finally {
      await sink?.close();
      client.close(force: true);
    }
  }

  static Future<String> sha256OfFile(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  /// Opens a downloaded, verified DMG in Finder.
  static Future<bool> reveal(File file) async {
    try {
      final result = await Process.run('open', ['-R', file.path]);
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  /// Mounts a verified DMG, which is where the drag-to-Applications window is.
  static Future<bool> openInstaller(File file) async {
    try {
      final result = await Process.run('open', [file.path]);
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }
}

class _DigestSink implements Sink<Digest> {
  late Digest value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
