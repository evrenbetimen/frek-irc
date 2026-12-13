/// Desktop notifications and the taskbar/dock badge.
///
/// macOS goes through the Swift bridge in `macos/Runner/AppDelegate.swift`.
/// Linux shells out to `notify-send` (freedesktop notifications); Windows posts
/// a real WinRT toast through PowerShell so there is no extra dependency. When
/// neither is available the caller is told nothing was delivered and the app
/// falls back to its own in-app banner.
library;

import 'dart:io';

import 'package:flutter/services.dart';

import 'package:frek_irc/platform/host_os.dart';

class NotificationService {
  NotificationService({MethodChannel? channel, HostOs? os})
      : _channel = channel ?? const MethodChannel('frek/notifications'),
        _os = os ?? hostOs;

  final MethodChannel _channel;
  final HostOs _os;
  void Function(String payload)? onOpen;

  /// Whether this platform has a notification path at all.
  bool get supported => _os == HostOs.macos || _os == HostOs.linux || _os == HostOs.windows;

  /// Whether the OS can show a badge on its launcher icon.
  bool get supportsBadge => _os == HostOs.macos;

  Future<bool> requestPermission() async {
    if (_os != HostOs.macos) return supported;
    try {
      final granted = await _channel.invokeMethod<bool>('requestPermission');
      return granted ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Shows a notification. False means the OS refused or nothing is installed,
  /// which is the signal for the in-app fallback.
  Future<bool> show({
    required String title,
    required String body,
    String payload = '',
  }) async {
    if (!supported) return false;
    switch (_os) {
      case HostOs.macos:
        try {
          await _channel.invokeMethod<void>('show', <String, Object?>{
            'title': title,
            'body': body,
            'payload': payload,
          });
          return true;
        } catch (_) {
          return false;
        }
      case HostOs.linux:
        final command = notificationCommand(HostOs.linux, title: title, body: body);
        return _spawn(command.first, command.sublist(1));
      case HostOs.windows:
        final command = notificationCommand(HostOs.windows, title: title, body: body);
        return _spawn(
          command.first,
          command.sublist(1),
          environment: <String, String>{'FREK_TOAST_TITLE': title, 'FREK_TOAST_BODY': body},
        );
      case HostOs.other:
        return false;
    }
  }

  Future<void> setBadge(int count) async {
    if (!supportsBadge) return;
    try {
      await _channel.invokeMethod<void>('badge', <String, Object?>{'count': count});
    } catch (_) {
      // Ignore a missing bridge.
    }
  }

  void attach() {
    if (_os != HostOs.macos) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'clicked') {
        final payload = call.arguments is String ? call.arguments as String : '';
        onOpen?.call(payload);
      }
      return null;
    });
  }

  void dispose() {
    if (_os != HostOs.macos) return;
    _channel.setMethodCallHandler(null);
  }

  static Future<bool> _spawn(
    String executable,
    List<String> arguments, {
    Map<String, String>? environment,
  }) async {
    try {
      final result = await Process.run(executable, arguments, environment: environment);
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  /// WinRT toast through PowerShell: no NuGet module, no BurntToast, just the
  /// Windows Runtime types that ship with Windows 10 and 11. Title and body come
  /// in through the environment so their quoting never reaches the script.
  static const String windowsToastScript = r'''
$ErrorActionPreference = 'Stop'
$title = $env:FREK_TOAST_TITLE
$body = $env:FREK_TOAST_BODY
[Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null
[Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom, ContentType = WindowsRuntime] | Out-Null
$template = @"
<toast><visual><binding template="ToastGeneric"><text></text><text></text></binding></visual></toast>
"@
$xml = New-Object Windows.Data.Xml.Dom.XmlDocument
$xml.LoadXml($template)
$texts = $xml.GetElementsByTagName('text')
$texts.Item(0).AppendChild($xml.CreateTextNode($title)) | Out-Null
$texts.Item(1).AppendChild($xml.CreateTextNode($body)) | Out-Null
$toast = New-Object Windows.UI.Notifications.ToastNotification $xml
[Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier('Frek IRC').Show($toast)
''';
}

/// The command line a notification becomes on Linux and Windows, kept pure so
/// the per-platform behaviour is testable without spawning anything. macOS has
/// no entry here: it goes through the Swift bridge.
List<String> notificationCommand(HostOs os, {required String title, required String body}) {
  switch (os) {
    case HostOs.linux:
      return <String>['notify-send', '--app-name', 'Frek IRC', '--urgency', 'normal', title, body];
    case HostOs.windows:
      return <String>[
        'powershell',
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        NotificationService.windowsToastScript,
      ];
    case HostOs.macos:
    case HostOs.other:
      return const <String>[];
  }
}
