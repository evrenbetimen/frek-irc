/// Native macOS notifications and the dock badge.
library;

import 'dart:io';

import 'package:flutter/services.dart';

class NotificationService {
  NotificationService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('frek/notifications');

  final MethodChannel _channel;
  void Function(String payload)? onOpen;

  bool get supported => Platform.isMacOS;

  Future<bool> requestPermission() async {
    if (!supported) return false;
    try {
      final granted = await _channel.invokeMethod<bool>('requestPermission');
      return granted ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> show({
    required String title,
    required String body,
    String payload = '',
  }) async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('show', <String, Object?>{
        'title': title,
        'body': body,
        'payload': payload,
      });
    } catch (_) {
      // Notifications are a nicety: a missing channel must never break chat.
    }
  }

  Future<void> setBadge(int count) async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('badge', <String, Object?>{'count': count});
    } catch (_) {
      // Ignore a missing bridge.
    }
  }

  void attach() {
    if (!supported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'clicked') {
        final payload = call.arguments is String ? call.arguments as String : '';
        onOpen?.call(payload);
      }
      return null;
    });
  }

  void dispose() {
    if (!supported) return;
    _channel.setMethodCallHandler(null);
  }
}
