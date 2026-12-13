import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:frek_irc/app_info.dart';
import 'package:frek_irc/data/models.dart';
import 'package:frek_irc/platform/host_os.dart';
import 'package:frek_irc/update/update_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // flutter_test installs an HttpOverrides that answers every request with 400;
  // these tests talk to a real loopback server instead.
  setUpAll(() => HttpOverrides.global = null);

  group('build metadata', () {
    test('the compiled-in version matches pubspec.yaml', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final match = RegExp(r'^version:\s*([0-9.]+)\+([0-9]+)\s*$', multiLine: true)
          .firstMatch(pubspec);
      expect(match, isNotNull, reason: 'pubspec.yaml has no version line');
      expect(AppInfo.version, match!.group(1));
      expect(AppInfo.build, int.parse(match.group(2)!));
    });

    test('labels stay short enough for the About panel', () {
      expect(AppInfo.versionLabel, '${AppInfo.version} (${AppInfo.build})');
      expect(AppInfo.shortSha.length, lessThanOrEqualTo(7));
      expect(AppInfo.unsignedNotice, contains('unsigned'));
    });
  });

  group('versions', () {
    test('compare numerically, not lexically', () {
      expect(compareVersions('0.4.0', '0.3.9'), 1);
      expect(compareVersions('0.10.0', '0.9.9'), 1);
      expect(compareVersions('1.0.0', '1.0.0'), 0);
      expect(compareVersions('v0.4.1', '0.4.0'), 1);
      expect(compareVersions('0.4', '0.4.0'), 0);
    });

    test('a prerelease sorts below its release', () {
      expect(compareVersions('0.4.0-rc1', '0.4.0'), -1);
      expect(compareVersions('0.4.0', '0.4.0-rc1'), 1);
      expect(compareVersions('0.4.0+build7', '0.4.0'), 0);
    });

    test('the build number breaks a version tie', () {
      const manifest = UpdateManifest(
        version: '0.4.0',
        build: 9,
        url: 'https://example.test/Frek.dmg',
        sha256: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      );
      expect(manifest.isNewerThan(version: '0.4.0', build: 4), isTrue);
      expect(manifest.isNewerThan(version: '0.4.0', build: 9), isFalse);
      expect(manifest.isNewerThan(version: '0.4.1', build: 1), isFalse);
    });
  });

  group('manifest', () {
    const sha = 'b1946ac92492d2347c6235b4d2611184b1946ac92492d2347c6235b4d26111ff';

    test('parses a published manifest and normalises the version', () {
      // The flat form is what pre-Phase-6 releases published: a macOS DMG.
      final manifest = UpdateManifest.parse(os: HostOs.macos, jsonEncode({
        'version': 'v0.5.0',
        'build': 5,
        'url': 'https://example.test/Frek-IRC-0.5.0.dmg',
        'sha256': sha.toUpperCase(),
        'size': 1234,
        'published_at': '2026-12-01T10:00:00Z',
        'notes': 'Unsigned',
      }));
      expect(manifest.version, '0.5.0');
      expect(manifest.build, 5);
      expect(manifest.sha256, sha);
      expect(manifest.sizeBytes, 1234);
      expect(manifest.publishedAt, DateTime.utc(2026, 12, 1, 10));
    });

    test('rejects a manifest without a usable checksum or url', () {
      expect(
        () => UpdateManifest.parse('{"version":"0.5.0","url":"https://x.test/a.dmg"}'),
        throwsFormatException,
      );
      expect(
        () => UpdateManifest.parse('{"version":"0.5.0","sha256":"$sha"}'),
        throwsFormatException,
      );
      expect(() => UpdateManifest.parse('not json'), throwsFormatException);
      expect(() => UpdateManifest.parse('[]'), throwsFormatException);
    });
  });

  group('reply quoting', () {
    test('a reply without draft/reply quotes the original inline', () {
      const draft = ReplyDraft(
        networkId: 'net',
        target: '#frek-irc',
        msgId: 'abc',
        nick: 'ada',
        text: '  the archive\nis the point ',
      );
      final body = draft.quote('agreed');
      expect(body, '> ada: the archive is the point\nagreed');
      expect(draft.preview, 'the archive is the point');
    });
  });

  group('update service over a local feed', () {
    late HttpServer server;
    late Directory tmp;
    var serveManifest = <String, dynamic>{};
    var dmgBytes = <int>[];

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('frek-update-test');
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final response = request.response;
        if (request.uri.path == '/update.json') {
          response
            ..headers.contentType = ContentType.json
            ..write(jsonEncode(serveManifest));
          await response.close();
          return;
        }
        if (request.uri.path == '/Frek.dmg') {
          response.headers.contentLength = dmgBytes.length;
          response.add(dmgBytes);
          await response.close();
          return;
        }
        response.statusCode = HttpStatus.notFound;
        await response.close();
      });
    });

    tearDown(() async {
      await server.close(force: true);
      await tmp.delete(recursive: true);
    });

    // Pinned to macOS so the flat feed these tests serve keeps working on the
    // Linux and Windows CI runners; the per-platform selection is covered in
    // test/platform_test.dart.
    UpdateService serviceAt(String path) => UpdateService(
          manifestUrl: 'http://127.0.0.1:${server.port}$path',
          currentVersion: '0.4.0',
          currentBuild: 4,
          os: HostOs.macos,
        );

    test('offers a newer release and ignores the same or an older one', () async {
      serveManifest = {
        'version': '0.5.0',
        'build': 5,
        'url': 'http://127.0.0.1:${server.port}/Frek.dmg',
        'sha256': 'c' * 64,
      };
      final newer = await serviceAt('/update.json').check();
      expect(newer.status, UpdateStatus.available);
      expect(newer.manifest!.version, '0.5.0');

      serveManifest['version'] = '0.4.0';
      serveManifest['build'] = 4;
      final same = await serviceAt('/update.json').check();
      expect(same.manifest, isNull);
      expect(same.message, contains('latest'));

      serveManifest['version'] = '0.3.9';
      serveManifest['build'] = 99;
      final older = await serviceAt('/update.json').check();
      expect(older.manifest, isNull);
    });

    test('reports a missing feed instead of throwing', () async {
      final result = await serviceAt('/missing.json').check();
      expect(result.status, UpdateStatus.failed);
      expect(result.message, contains('404'));
    });

    test('downloads a DMG, verifies the sha256 and keeps it', () async {
      dmgBytes = List<int>.generate(64 * 1024, (index) => index % 251);
      final sha = await UpdateService.sha256OfFile(
        File('${tmp.path}/source.bin')..writeAsBytesSync(dmgBytes),
      );
      final manifest = UpdateManifest(
        version: '0.5.0',
        build: 5,
        url: 'http://127.0.0.1:${server.port}/Frek.dmg',
        sha256: sha,
        sizeBytes: dmgBytes.length,
      );
      final progress = <double>[];
      final result = await serviceAt('/update.json').download(
        manifest,
        directory: tmp,
        onProgress: progress.add,
      );
      expect(result.status, UpdateStatus.ready);
      expect(result.verified, isTrue);
      expect(result.file!.existsSync(), isTrue);
      expect(result.file!.lengthSync(), dmgBytes.length);
      expect(progress.last, 1);
    });

    test('a checksum mismatch deletes the download', () async {
      dmgBytes = utf8.encode('this is not the release you are looking for');
      final manifest = UpdateManifest(
        version: '0.5.0',
        build: 5,
        url: 'http://127.0.0.1:${server.port}/Frek.dmg',
        sha256: 'd' * 64,
      );
      final result = await serviceAt('/update.json').download(manifest, directory: tmp);
      expect(result.status, UpdateStatus.failed);
      expect(result.message, contains('Checksum mismatch'));
      expect(File('${tmp.path}/Frek.dmg').existsSync(), isFalse);
    });
  });
}
