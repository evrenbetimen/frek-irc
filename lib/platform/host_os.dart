/// Small platform helpers shared by the file manager, notifications and the
/// updater, so the rest of the app never branches on `Platform.isMacOS` itself.
library;

import 'dart:io';

enum HostOs { macos, windows, linux, other }

HostOs detectHostOs([String? override]) {
  final name = override ?? Platform.operatingSystem;
  switch (name) {
    case 'macos':
      return HostOs.macos;
    case 'windows':
      return HostOs.windows;
    case 'linux':
      return HostOs.linux;
    default:
      return HostOs.other;
  }
}

HostOs get hostOs => detectHostOs();

String get hostOsLabel => switch (hostOs) {
      HostOs.macos => 'macOS',
      HostOs.windows => 'Windows',
      HostOs.linux => 'Linux',
      HostOs.other => 'this platform',
    };

/// The file an update ships as on this platform.
String get updateAssetExtension => switch (hostOs) {
      HostOs.macos => 'dmg',
      HostOs.windows => 'zip',
      HostOs.linux => 'tar.gz',
      HostOs.other => 'zip',
    };

/// Key used in the release manifest for this platform.
String get updatePlatformKey => switch (hostOs) {
      HostOs.macos => 'macos',
      HostOs.windows => 'windows',
      HostOs.linux => 'linux',
      HostOs.other => 'windows',
    };
