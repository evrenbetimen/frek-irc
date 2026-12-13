/// Opening files and revealing them in the system file manager, per platform.
///
/// The command lines live in pure functions so the per-OS behaviour is tested
/// without running anything; the wrappers only add process spawning.
library;

import 'dart:io';

import 'host_os.dart';

/// `open -R` highlights the file in Finder, `explorer /select,` does the same in
/// Explorer, and the freedesktop file manager can be asked to show items through
/// D-Bus. Linux falls back to opening the containing folder when D-Bus is absent.
List<String> revealCommand(HostOs os, String path) {
  switch (os) {
    case HostOs.macos:
      return <String>['open', '-R', path];
    case HostOs.windows:
      return <String>['explorer.exe', '/select,$path'];
    case HostOs.linux:
      return <String>[
        'dbus-send',
        '--session',
        '--dest=org.freedesktop.FileManager1',
        '--type=method_call',
        '/org/freedesktop/FileManager1',
        'org.freedesktop.FileManager1.ShowItems',
        'array:string:file://${Uri.file(path).path}',
        'string:',
      ];
    case HostOs.other:
      return <String>['xdg-open', path];
  }
}

/// Opens a file or folder with its default application.
List<String> openPathCommand(HostOs os, String path) {
  switch (os) {
    case HostOs.macos:
      return <String>['open', path];
    case HostOs.windows:
      return <String>['cmd', '/c', 'start', '', path];
    case HostOs.linux:
      return <String>['xdg-open', path];
    case HostOs.other:
      return <String>['xdg-open', path];
  }
}

class FileManager {
  const FileManager._();

  /// Reveals [path] in the OS file manager. Returns false when no handler could
  /// run, so callers can fall back to opening the folder.
  static Future<bool> reveal(String path) async {
    if (path.isEmpty) return false;
    final exists = File(path).existsSync() || Directory(path).existsSync();
    final target = exists ? path : File(path).parent.path;
    if (target.isEmpty) return false;
    if (await _run(revealCommand(hostOs, target))) return true;
    // The freedesktop bridge is not on every Linux desktop.
    if (hostOs == HostOs.linux) {
      final folder = File(target).existsSync() ? File(target).parent.path : target;
      return _run(openPathCommand(hostOs, folder));
    }
    return false;
  }

  static Future<bool> open(String path) async {
    if (path.isEmpty) return false;
    return _run(openPathCommand(hostOs, path));
  }

  static Future<bool> _run(List<String> command) async {
    try {
      final result = await Process.run(command.first, command.sublist(1));
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }
}
