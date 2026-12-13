import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'package:frek_irc/app_info.dart';
import 'package:frek_irc/platform/file_manager.dart';
import 'package:frek_irc/platform/host_os.dart';

/// One downloadable artefact for a platform.
class UpdateAsset {
  const UpdateAsset({
    required this.url,
    required this.sha256,
    this.sizeBytes,
    this.name = '',
    this.kind = 'dmg',
  });

  final String url;
  final String sha256;
  final int? sizeBytes;

  /// File name the asset is saved as, when the manifest names one.
  final String name;

  /// `dmg`, `zip`, `tar.gz` or `deb` — decides how the file is opened.
  final String kind;

  static UpdateAsset? tryParse(Object? raw, {String kind = 'dmg'}) {
    if (raw is! Map) return null;
    final url = (raw['url'] as String?)?.trim();
    final sha = (raw['sha256'] as String?)?.trim().toLowerCase();
    if (url == null || url.isEmpty) return null;
    if (sha == null || !RegExp(r'^[0-9a-f]{64}$').hasMatch(sha)) return null;
    final size = raw['size'];
    final name = (raw['name'] as String?)?.trim();
    final declaredKind = (raw['kind'] as String?)?.trim();
    return UpdateAsset(
      url: url,
      sha256: sha,
      sizeBytes: size is int ? size : int.tryParse('$size'),
      name: name ?? '',
      kind: declaredKind == null || declaredKind.isEmpty ? kind : declaredKind,
    );
  }
}

/// The manifest published next to each release.
///
/// Older releases carried the macOS download at the top level; newer ones list
/// every platform under `platforms`. Both shapes parse, and a platform with no
/// artefact of its own falls back to the top-level file only when that file is
/// the right kind for it.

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
    this.platforms = const <String, UpdateAsset>{},
    this.name = '',
    this.kind = 'dmg',
  });

  final String version;
  final int build;

  /// The asset selected for the platform that parsed the manifest.
  final String url;
  final String sha256;
  final int? sizeBytes;
  final String name;
  final String kind;

  final String? notes;
  final DateTime? publishedAt;

  /// Every platform the release lists, keyed `macos`, `windows`, `linux`.
  final Map<String, UpdateAsset> platforms;

  UpdateAsset? assetFor(HostOs os) => platforms[switch (os) {
        HostOs.macos => 'macos',
        HostOs.windows => 'windows',
        HostOs.linux => 'linux',
        HostOs.other => 'other',
      }];

  /// Parses a manifest body, throwing [FormatException] on anything unusable so
  /// the caller can report a broken feed instead of silently staying quiet.
  factory UpdateManifest.parse(String body, {HostOs? os}) {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('update manifest is not a JSON object');
    }
    return UpdateManifest.fromJson(decoded, os: os);
  }

  factory UpdateManifest.fromJson(Map<String, dynamic> json, {HostOs? os}) {
    final version = (json['version'] as String?)?.trim();
    if (version == null || version.isEmpty) {
      throw const FormatException('update manifest has no version');
    }
    final platform = os ?? hostOs;
    final platforms = <String, UpdateAsset>{};
    final rawPlatforms = json['platforms'];
    if (rawPlatforms is Map) {
      for (final entry in rawPlatforms.entries) {
        final asset = UpdateAsset.tryParse(entry.value);
        if (asset != null) platforms['${entry.key}'.toLowerCase()] = asset;
      }
    }
    final flat = UpdateAsset.tryParse(json, kind: 'dmg');
    final key = switch (platform) {
      HostOs.macos => 'macos',
      HostOs.windows => 'windows',
      HostOs.linux => 'linux',
      HostOs.other => 'other',
    };
    // A flat top-level download is the macOS DMG older releases shipped; other
    // platforms must have their own artefact rather than fetching a DMG.
    final selected = platforms[key] ?? (platform == HostOs.macos ? flat : null);
    if (selected == null) {
      throw FormatException(
        'update manifest has no download for ${platform.name}',
      );
    }
    final build = json['build'];
    final published = json['published_at'] as String?;
    return UpdateManifest(
      version: version.startsWith('v') ? version.substring(1) : version,
      build: build is int ? build : int.tryParse('$build') ?? 0,
      url: selected.url,
      sha256: selected.sha256,
      sizeBytes: selected.sizeBytes,
      name: selected.name,
      kind: selected.kind,
      notes: json['notes'] as String?,
      publishedAt: published == null ? null : DateTime.tryParse(published),
      platforms: platforms,
    );
  }

  /// The same release seen from another platform, or null when it has no
  /// artefact for it.
  UpdateManifest? forPlatform(HostOs os) {
    final key = switch (os) {
      HostOs.macos => 'macos',
      HostOs.windows => 'windows',
      HostOs.linux => 'linux',
      HostOs.other => 'other',
    };
    final asset = platforms[key];
    if (asset == null) return null;
    return UpdateManifest(
      version: version,
      build: build,
      url: asset.url,
      sha256: asset.sha256,
      sizeBytes: asset.sizeBytes,
      name: asset.name,
      kind: asset.kind,
      notes: notes,
      publishedAt: publishedAt,
      platforms: platforms,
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
    HostOs? os,
  }) : _os = os;

  final String manifestUrl;
  final String currentVersion;
  final int currentBuild;
  final Duration timeout;
  final HostOs? _os;

  /// The platform this service is packaging for; the real app takes the host.
  HostOs get os => _os ?? hostOs;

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
      final manifest = UpdateManifest.parse(body, os: os);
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
  static Future<bool> reveal(File file) => FileManager.reveal(file.path);

  /// Opens the verified download with the OS: a DMG mounts the drag-to-
  /// Applications window, a zip or tar opens the archive, and a .deb opens the
  /// package installer.
  static Future<bool> openInstaller(File file) => FileManager.open(file.path);
}

class _DigestSink implements Sink<Digest> {
  late Digest value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
