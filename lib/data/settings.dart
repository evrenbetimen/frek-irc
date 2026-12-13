/// Person-level preferences for media, DCC and notifications, persisted in the
/// archive's settings table.
library;

import 'dart:convert';
import 'dart:io';

import 'package:frek_irc/dcc/dcc_manager.dart';

class AppSettings {
  const AppSettings({
    this.mediaPreviews = true,
    this.linkPreviews = true,
    this.uploadEndpoint = '',
    this.dccEnabled = true,
    this.dccDirectory = '',
    this.dccMaxBytes = 512 * 1024 * 1024,
    this.dccRateLimit = 0,
    this.notifyMentions = true,
    this.notifyPrivateMessages = true,
    this.notifyDockBadge = true,
    this.doNotDisturb = false,
    this.mutedNetworks = const <String>{},
    this.scriptSockets = false,
  });

  final bool mediaPreviews;
  final bool linkPreviews;

  /// Empty means uploads are off; `https://0x0.st` style endpoints are supported.
  final String uploadEndpoint;

  final bool dccEnabled;
  final String dccDirectory;
  final int dccMaxBytes;

  /// 0 means unlimited.
  final int dccRateLimit;

  final bool notifyMentions;
  final bool notifyPrivateMessages;
  final bool notifyDockBadge;
  final bool doNotDisturb;
  final Set<String> mutedNetworks;

  /// Off by default: scripts may not open network connections until the person
  /// both flips this and approves the individual script.
  final bool scriptSockets;

  bool get uploadsEnabled => uploadEndpoint.trim().isNotEmpty;

  DccLimits get dccLimits => DccLimits(
        enabled: dccEnabled,
        downloadDirectory: resolvedDownloadDirectory,
        maxBytes: dccMaxBytes,
        maxBytesPerSecond: dccRateLimit,
      );

  String get resolvedDownloadDirectory {
    if (dccDirectory.trim().isNotEmpty) return dccDirectory.trim();
    final home = Platform.environment['HOME'];
    if (home == null || home.isEmpty) return Directory.systemTemp.path;
    return '$home${Platform.pathSeparator}Downloads${Platform.pathSeparator}frek';
  }

  bool isNetworkMuted(String networkId) => mutedNetworks.contains(networkId);

  bool wantsNotification({
    required String networkId,
    required bool isMention,
    required bool isPrivate,
  }) {
    if (doNotDisturb || isNetworkMuted(networkId)) return false;
    if (isPrivate) return notifyPrivateMessages;
    if (isMention) return notifyMentions;
    return false;
  }

  AppSettings copyWith({
    bool? mediaPreviews,
    bool? linkPreviews,
    String? uploadEndpoint,
    bool? dccEnabled,
    String? dccDirectory,
    int? dccMaxBytes,
    int? dccRateLimit,
    bool? notifyMentions,
    bool? notifyPrivateMessages,
    bool? notifyDockBadge,
    bool? doNotDisturb,
    Set<String>? mutedNetworks,
    bool? scriptSockets,
  }) {
    return AppSettings(
      mediaPreviews: mediaPreviews ?? this.mediaPreviews,
      linkPreviews: linkPreviews ?? this.linkPreviews,
      uploadEndpoint: uploadEndpoint ?? this.uploadEndpoint,
      dccEnabled: dccEnabled ?? this.dccEnabled,
      dccDirectory: dccDirectory ?? this.dccDirectory,
      dccMaxBytes: dccMaxBytes ?? this.dccMaxBytes,
      dccRateLimit: dccRateLimit ?? this.dccRateLimit,
      notifyMentions: notifyMentions ?? this.notifyMentions,
      notifyPrivateMessages: notifyPrivateMessages ?? this.notifyPrivateMessages,
      notifyDockBadge: notifyDockBadge ?? this.notifyDockBadge,
      doNotDisturb: doNotDisturb ?? this.doNotDisturb,
      mutedNetworks: mutedNetworks ?? this.mutedNetworks,
      scriptSockets: scriptSockets ?? this.scriptSockets,
    );
  }

  AppSettings toggleMute(String networkId) {
    final muted = Set<String>.of(mutedNetworks);
    if (!muted.remove(networkId)) muted.add(networkId);
    return copyWith(mutedNetworks: muted);
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'mediaPreviews': mediaPreviews,
        'linkPreviews': linkPreviews,
        'uploadEndpoint': uploadEndpoint,
        'dccEnabled': dccEnabled,
        'dccDirectory': dccDirectory,
        'dccMaxBytes': dccMaxBytes,
        'dccRateLimit': dccRateLimit,
        'notifyMentions': notifyMentions,
        'notifyPrivateMessages': notifyPrivateMessages,
        'notifyDockBadge': notifyDockBadge,
        'doNotDisturb': doNotDisturb,
        'mutedNetworks': mutedNetworks.toList(),
        'scriptSockets': scriptSockets,
      };

  String encode() => jsonEncode(toJson());

  static AppSettings decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const AppSettings();
    try {
      final json = jsonDecode(raw);
      if (json is! Map<String, Object?>) return const AppSettings();
      bool flag(String key, bool fallback) => json[key] is bool ? json[key]! as bool : fallback;
      int number(String key, int fallback) => json[key] is int ? json[key]! as int : fallback;
      String text(String key, String fallback) =>
          json[key] is String ? json[key]! as String : fallback;
      final muted = json['mutedNetworks'];
      return AppSettings(
        mediaPreviews: flag('mediaPreviews', true),
        linkPreviews: flag('linkPreviews', true),
        uploadEndpoint: text('uploadEndpoint', ''),
        dccEnabled: flag('dccEnabled', true),
        dccDirectory: text('dccDirectory', ''),
        dccMaxBytes: number('dccMaxBytes', 512 * 1024 * 1024),
        dccRateLimit: number('dccRateLimit', 0),
        notifyMentions: flag('notifyMentions', true),
        notifyPrivateMessages: flag('notifyPrivateMessages', true),
        notifyDockBadge: flag('notifyDockBadge', true),
        doNotDisturb: flag('doNotDisturb', false),
        mutedNetworks: muted is List ? muted.whereType<String>().toSet() : const <String>{},
        scriptSockets: flag('scriptSockets', false),
      );
    } catch (_) {
      return const AppSettings();
    }
  }
}
