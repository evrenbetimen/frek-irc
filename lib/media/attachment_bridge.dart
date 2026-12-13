/// Native file picking, clipboard images and drag-and-drop for uploads.
library;

import 'dart:io';

import 'package:flutter/services.dart';

class AttachmentBridge {
  AttachmentBridge({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('frek/attachments');

  final MethodChannel _channel;
  void Function(List<String> paths)? onDropped;

  bool get supported => Platform.isMacOS;

  Future<String?> pickFile() async {
    if (!supported) return null;
    try {
      return await _channel.invokeMethod<String>('pickFile');
    } catch (_) {
      return null;
    }
  }

  /// Writes the clipboard image to a temporary PNG and returns its path.
  Future<String?> clipboardImage() async {
    if (!supported) return null;
    try {
      return await _channel.invokeMethod<String>('clipboardImage');
    } catch (_) {
      return null;
    }
  }

  void attach() {
    if (!supported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'dropped') {
        final args = call.arguments;
        final paths = args is List ? args.whereType<String>().toList() : <String>[];
        if (paths.isNotEmpty) onDropped?.call(paths);
      }
      return null;
    });
  }

  void dispose() {
    if (!supported) return;
    _channel.setMethodCallHandler(null);
  }
}
