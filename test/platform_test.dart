import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:frek_irc/notify/notification_service.dart';
import 'package:frek_irc/platform/file_manager.dart';
import 'package:frek_irc/platform/host_os.dart';
import 'package:frek_irc/update/update_service.dart';

/// Phase 6: the per-platform seams. Every command line and manifest decision is
/// a pure function here, so what Windows and Linux will do is pinned by tests
/// even though neither binary can be launched from this Mac.
void main() {
  const sha = 'a1946ac92492d2347c6235b4d2611184b1946ac92492d2347c6235b4d26111ff';

  group('host platform', () {
    test('detects each OS from the platform string', () {
      expect(detectHostOs('macos'), HostOs.macos);
      expect(detectHostOs('windows'), HostOs.windows);
      expect(detectHostOs('linux'), HostOs.linux);
      expect(detectHostOs('fuchsia'), HostOs.other);
    });

    test('names the artefact kind each platform ships', () {
      expect(detectHostOs('macos') == HostOs.macos, isTrue);
      expect(hostOsLabel, isNotEmpty);
      expect(updateAssetExtension, isIn(['dmg', 'zip', 'tar.gz']));
      expect(updatePlatformKey, isIn(['macos', 'windows', 'linux']));
    });
  });

  group('file manager commands', () {
    test('reveal uses each platform file manager', () {
      expect(revealCommand(HostOs.macos, '/tmp/a.png'), ['open', '-R', '/tmp/a.png']);
      expect(revealCommand(HostOs.windows, r'C:\tmp\a.png'),
          ['explorer.exe', r'/select,C:\tmp\a.png']);
      final linux = revealCommand(HostOs.linux, '/tmp/a.png');
      expect(linux.first, 'dbus-send');
      expect(linux.join(' '), contains('org.freedesktop.FileManager1'));
      expect(linux.last, 'string:');
    });

    test('open uses each platform opener', () {
      expect(openPathCommand(HostOs.macos, '/tmp/a.png'), ['open', '/tmp/a.png']);
      expect(openPathCommand(HostOs.windows, r'C:\tmp\a.zip'),
          ['cmd', '/c', 'start', '', r'C:\tmp\a.zip']);
      expect(openPathCommand(HostOs.linux, '/tmp/a.tar.gz'), ['xdg-open', '/tmp/a.tar.gz']);
    });

    test('revealing an empty path is a no-op', () async {
      expect(await FileManager.reveal(''), isFalse);
      expect(await FileManager.open(''), isFalse);
    });
  });

  group('notifications', () {
    test('Linux shells out to notify-send with the app name', () {
      final command = notificationCommand(HostOs.linux, title: 'ada in #frek-irc', body: 'hello');
      expect(command.first, 'notify-send');
      expect(command, contains('Frek IRC'));
      expect(command.last, 'hello');
    });

    test('Windows posts a WinRT toast through PowerShell', () {
      final command = notificationCommand(HostOs.windows, title: 't', body: 'b');
      expect(command.first, 'powershell');
      expect(command, contains('-NoProfile'));
      expect(command.last, contains('ToastNotificationManager'));
      expect(command.last, contains('FREK_TOAST_TITLE'));
    });

    test('macOS keeps the Swift bridge and has no command line', () {
      expect(notificationCommand(HostOs.macos, title: 't', body: 'b'), isEmpty);
    });

    test('the badge is macOS-only', () {
      expect(NotificationService(os: HostOs.macos).supportsBadge, isTrue);
      expect(NotificationService(os: HostOs.linux).supportsBadge, isFalse);
      expect(NotificationService(os: HostOs.windows).supportsBadge, isFalse);
      expect(NotificationService(os: HostOs.linux).supported, isTrue);
    });
  });

  group('multi-platform update manifests', () {
    Map<String, Object?> manifestJson({bool withPlatforms = true}) {
      final json = <String, Object?>{
        'version': '0.6.0',
        'build': 6,
        'published_at': '2026-12-13T10:00:00Z',
        'notes': 'unsigned',
        'url': 'https://example.test/Frek-IRC-0.6.0.dmg',
        'sha256': sha,
        'size': 100,
      };
      if (withPlatforms) {
        json['platforms'] = <String, Object?>{
          'macos': <String, Object?>{
            'url': 'https://example.test/Frek-IRC-0.6.0.dmg',
            'sha256': sha,
            'size': 100,
            'kind': 'dmg',
          },
          'windows': <String, Object?>{
            'url': 'https://example.test/Frek-IRC-0.6.0-windows-x64.zip',
            'sha256': sha,
            'size': 200,
            'kind': 'zip',
          },
          'linux': <String, Object?>{
            'url': 'https://example.test/Frek-IRC-0.6.0-linux-x64.tar.gz',
            'sha256': sha,
            'size': 300,
            'kind': 'tar.gz',
          },
        };
      }
      return json;
    }

    test('each platform picks its own artefact', () {
      final mac = UpdateManifest.fromJson(manifestJson(), os: HostOs.macos);
      expect(mac.kind, 'dmg');
      expect(mac.url, endsWith('.dmg'));

      final windows = UpdateManifest.fromJson(manifestJson(), os: HostOs.windows);
      expect(windows.kind, 'zip');
      expect(windows.url, endsWith('-windows-x64.zip'));
      expect(windows.sizeBytes, 200);

      final linux = UpdateManifest.fromJson(manifestJson(), os: HostOs.linux);
      expect(linux.kind, 'tar.gz');
      expect(linux.url, endsWith('-linux-x64.tar.gz'));
      expect(linux.sizeBytes, 300);
    });

    test('a platform with no artefact fails loudly instead of offering a DMG', () {
      final json = manifestJson()..remove('platforms');
      // The flat form is the macOS DMG older releases shipped: macOS may still
      // use it, but Windows and Linux must not be handed a DMG.
      expect(UpdateManifest.fromJson(json, os: HostOs.macos).kind, 'dmg');
      expect(() => UpdateManifest.fromJson(json, os: HostOs.linux), throwsFormatException);
      expect(() => UpdateManifest.fromJson(json, os: HostOs.windows), throwsFormatException);
      expect(UpdateManifest.fromJson(manifestJson(), os: HostOs.windows).platforms.keys,
          containsAll(['macos', 'windows', 'linux']));
    });

    test('older manifests without a platforms map still parse for macOS', () {
      final manifest = UpdateManifest.fromJson(manifestJson(withPlatforms: false), os: HostOs.macos);
      expect(manifest.url, endsWith('.dmg'));
      expect(manifest.sha256, sha);
      expect(manifest.platforms, isEmpty);
      expect(manifest.forPlatform(HostOs.windows), isNull);
    });

    test('forPlatform gives the same release seen from another OS', () {
      final mac = UpdateManifest.fromJson(manifestJson(), os: HostOs.macos);
      final windows = mac.forPlatform(HostOs.windows);
      expect(windows, isNotNull);
      expect(windows!.version, mac.version);
      expect(windows.build, mac.build);
      expect(windows.kind, 'zip');
    });

    test('a manifest with no usable asset anywhere is rejected', () {
      expect(
        () => UpdateManifest.fromJson(<String, Object?>{'version': '0.6.0'}, os: HostOs.macos),
        throwsFormatException,
      );
      expect(
        () => UpdateManifest.fromJson(<String, Object?>{
          'version': '0.6.0',
          'platforms': <String, Object?>{
            'windows': <String, Object?>{'url': 'https://x.test/a.zip', 'sha256': 'nope'},
          },
        }, os: HostOs.windows),
        throwsFormatException,
      );
    });

    test('the published shape round-trips through JSON', () {
      final parsed = UpdateManifest.parse(jsonEncode(manifestJson()), os: HostOs.linux);
      expect(parsed.version, '0.6.0');
      expect(parsed.build, 6);
      expect(parsed.publishedAt, DateTime.utc(2026, 12, 13, 10));
      expect(parsed.isNewerThan(version: '0.5.0', build: 5), isTrue);
      expect(parsed.isNewerThan(version: '0.6.0', build: 6), isFalse);
    });
  });
}
