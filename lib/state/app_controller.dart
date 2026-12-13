/// Application controller: owns the IRC clients, mirrors their events into the
/// archive and exposes an immutable snapshot for the UI.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'package:frek_irc/data/database.dart';
import 'package:frek_irc/data/models.dart';
import 'package:frek_irc/data/settings.dart';
import 'package:frek_irc/dcc/dcc_manager.dart';
import 'package:frek_irc/dcc/dcc_transfer.dart';
import 'package:frek_irc/irc/client.dart';
import 'package:frek_irc/irc/events.dart';
import 'package:frek_irc/irc/formatting.dart';
import 'package:frek_irc/irc/sasl.dart';
import 'package:frek_irc/media/link_preview.dart';
import 'package:frek_irc/media/media_cache.dart';
import 'package:frek_irc/media/uploader.dart';
import 'package:frek_irc/notify/notification_service.dart';
import 'package:frek_irc/script/msl_gui.dart';
import 'package:frek_irc/script/msl_gui_commands.dart';
import 'package:frek_irc/script/msl_host.dart';
import 'package:frek_irc/script/msl_sockets.dart';
import 'package:frek_irc/state/network_script_host.dart';
import 'package:frek_irc/state/script_service.dart';
import 'package:frek_irc/state/secure_store.dart';

class TargetRuntime {
  TargetRuntime({required this.name, required this.isChannel});

  final String name;
  final bool isChannel;

  List<ChatMessage> messages = <ChatMessage>[];
  List<IrcMemberSnapshot> members = <IrcMemberSnapshot>[];
  String topic = '';
  String? topicSetBy;
  int unread = 0;
  int mentions = 0;
  bool joined = false;
  bool hasMore = false;
  bool loadingOlder = false;
  final Set<String> typing = <String>{};
  bool historyLoaded = false;

  String get key => name.toLowerCase();

  TargetView toView() => TargetView(
        name: name,
        messages: List<ChatMessage>.unmodifiable(messages),
        members: members,
        topic: topic,
        topicSetBy: topicSetBy,
        unread: unread,
        mentions: mentions,
        joined: joined,
        isChannel: isChannel,
        hasMoreHistory: hasMore,
        typing: typing.toList(growable: false),
      );
}

class NetworkRuntime {
  NetworkRuntime({required this.record, required this.channels});

  NetworkRecord record;
  List<ChannelRecord> channels;
  IrcClient? client;
  StreamSubscription<IrcEvent>? subscription;

  ConnectionPhase phase = ConnectionPhase.idle;
  String currentNick = '';
  String serverName = '';
  String? networkName;
  String? error;
  Duration? retryIn;
  Set<String> caps = <String>{};

  final Map<String, TargetRuntime> targets = <String, TargetRuntime>{};
  final List<String> order = <String>[];
  final List<ChatMessage> serverLog = <ChatMessage>[];

  String get id => record.id;

  TargetRuntime target(String name) {
    final key = name.toLowerCase();
    final existing = targets[key];
    if (existing != null) return existing;
    final runtime = TargetRuntime(name: name, isChannel: _channelish(name));
    targets[key] = runtime;
    order.add(key);
    return runtime;
  }

  static bool _channelish(String name) =>
      name.startsWith('#') || name.startsWith('&') || name.startsWith('+') || name.startsWith('!');

  NetworkView toView() => NetworkView(
        record: record,
        phase: phase,
        currentNick: currentNick.isEmpty ? record.nick : currentNick,
        serverName: serverName,
        networkName: networkName,
        error: error,
        retryIn: retryIn,
        targets: [
          for (final key in order)
            if (targets[key] != null) targets[key]!.toView(),
        ],
        enabledCaps: caps,
        serverMessages: serverLog,
      );
}

class AppController extends Notifier<AppSnapshot> {
  late final ArchiveDatabase _db;
  late final SecretStore _secrets;
  final Map<String, NetworkRuntime> _networks = <String, NetworkRuntime>{};
  final Map<String, List<String>> _composerHistory = <String, List<String>>{};
  final Map<String, List<SearchHit>> _searchHitsByTarget = <String, List<SearchHit>>{};
  Selection? _selection;
  bool _paletteOpen = false;
  String _searchQuery = '';
  List<ChatMessage> _searchResults = <ChatMessage>[];
  List<ChatMessage> _recentActivity = <ChatMessage>[];
  bool _searching = false;
  Timer? _publishTimer;
  Timer? _typingTimer;
  late final ScriptService _scripts;
  late final NotificationService _notifications;
  final Map<String, DccManager> _dcc = <String, DccManager>{};
  final Map<String, Future<LinkPreview?>> _linkInflight = <String, Future<LinkPreview?>>{};
  final Map<String, LinkPreview?> _linkCache = <String, LinkPreview?>{};
  AppSettings _settings = const AppSettings();
  ReplyDraft? _replyDraft;
  ThreadView? _thread;
  String? _focusedMessageId;
  Timer? _focusClearTimer;
  MediaCache? _mediaCache;
  Uploader? _uploader;
  final Map<String, MslScriptWindow> _scriptWindows = <String, MslScriptWindow>{};
  final Map<String, String> _scriptWindowNetworks = <String, String>{};
  final Map<String, MslDialogInstance> _scriptDialogs = <String, MslDialogInstance>{};
  final Map<String, String> _scriptDialogNetworks = <String, String>{};
  final Map<String, MslSocketManager> _scriptSocketManagers = <String, MslSocketManager>{};
  final Map<String, Timer> _dialogWatchdogs = <String, Timer>{};
  String? _activeScriptWindow;
  ScriptSocketPrompt? _socketPrompt;
  Completer<bool>? _socketAnswer;
  AppNotice? _notice;
  int _noticeSeq = 0;
  int _idSeq = 0;
  Timer? _noticeTimer;
  int _dccBadge = 0;
  bool _typingSent = false;
  bool _ready = false;
  bool _secureAvailable = true;
  bool _nickListVisible = true;
  int _searchToken = 0;

  static const int _memoryWindow = 2000;

  @override
  AppSnapshot build() {
    _db = ref.watch(archiveProvider);
    _secrets = ref.watch(secretStoreProvider);
    _scripts = ScriptService(
      hostFactory: (networkId) => NetworkScriptHost(this, networkId),
      db: _db,
    );
    _notifications = NotificationService()
      ..onOpen = (payload) {
        final parts = payload.split('|');
        if (parts.length == 2) unawaited(select(parts[0], parts[1]));
      }
      ..attach();
    ref.onDispose(_shutdown);
    Future<void>.microtask(_bootstrap);
    return const AppSnapshot();
  }

  ReplyDraft? get replyDraft => _replyDraft;

  ThreadView? get thread => _thread;

  /// Looks a message up in the in-memory window of its target.
  ChatMessage? messageByMsgId(String networkId, String targetName, String msgId) {
    if (msgId.isEmpty) return null;
    final target = _networks[networkId]?.targets[targetName.toLowerCase()];
    if (target == null) return null;
    for (final message in target.messages.reversed) {
      if (message.msgId == msgId) return message;
    }
    return null;
  }

  void startReply(ChatMessage message) {
    if (message.msgId == null || message.msgId!.isEmpty) {
      _logServer(_networks[message.networkId]!, 'reply',
          'this message has no msgid, so it cannot be referenced');
      _publish();
      return;
    }
    _replyDraft = ReplyDraft(
      networkId: message.networkId,
      target: message.target,
      msgId: message.msgId!,
      nick: message.nick,
      text: message.text,
    );
    _publish();
  }

  void cancelReply() {
    if (_replyDraft == null) return;
    _replyDraft = null;
    _publish();
  }

  Future<void> openThread(ChatMessage root) async {
    final networkId = root.networkId;
    _thread = ThreadView(
      networkId: networkId,
      target: root.target,
      root: root,
      replies: _knownReplies(root),
      loading: true,
    );
    _publish();
    final fetchId = root.msgId;
    List<ChatMessage> replies = const <ChatMessage>[];
    if (fetchId != null && fetchId.isNotEmpty) {
      replies = await _db.threadReplies(networkId: networkId, msgId: fetchId);
    }
    if (!ref.mounted) return;
    final current = _thread;
    if (current == null || current.root != root) return;
    final merged = <String, ChatMessage>{};
    for (final message in [..._knownReplies(root), ...replies]) {
      merged['${message.msgId ?? message.time.microsecondsSinceEpoch}'] = message;
    }
    final ordered = merged.values.toList()..sort((a, b) => a.time.compareTo(b.time));
    _thread = ThreadView(
      networkId: current.networkId,
      target: current.target,
      root: root,
      replies: ordered,
      available: true,
    );
    _publish();
  }

  List<ChatMessage> _knownReplies(ChatMessage root) {
    final msgId = root.msgId;
    if (msgId == null) return const <ChatMessage>[];
    final target = _networks[root.networkId]?.targets[root.target.toLowerCase()];
    if (target == null) return const <ChatMessage>[];
    final byId = <String, ChatMessage>{};
    for (final message in target.messages) {
      final id = message.msgId;
      if (id != null) byId[id] = message;
    }
    final out = <ChatMessage>[];
    final seen = <String>{msgId};
    var frontier = <String>[msgId];
    while (frontier.isNotEmpty) {
      final next = <String>[];
      for (final message in target.messages) {
        final replyTo = message.replyTo;
        if (replyTo == null || !frontier.contains(replyTo)) continue;
        final id = message.msgId;
        if (id != null && !seen.add(id)) continue;
        out.add(message);
        if (id != null) next.add(id);
      }
      frontier = next;
    }
    out.sort((a, b) => a.time.compareTo(b.time));
    return out;
  }

  void closeThread() {
    if (_thread == null) return;
    _thread = null;
    _publish();
  }

  void requestJump(String msgId) {
    _focusedMessageId = msgId;
    _focusClearTimer?.cancel();
    _focusClearTimer = Timer(const Duration(milliseconds: 1600), () {
      _focusedMessageId = null;
      _publish();
    });
    _publish();
  }

  void consumeJump() {
    if (_focusedMessageId == null) return;
    _focusedMessageId = null;
    _publish();
  }

  /// The mSL script layer, shared by the Scripts page and every network.
  ScriptService get scriptService => _scripts;

  AppSettings get settings => _settings;

  MediaCache? get mediaCache => _mediaCache;

  Uploader get uploader => _uploader ??= Uploader();

  NotificationService get notifications => _notifications;

  DccManager dccFor(String networkId) {
    return _dcc.putIfAbsent(networkId, () {
      final runtime = _networks[networkId];
      final manager = DccManager(
        sendCtcp: (target, body) {
          runtime?.client?.raw('PRIVMSG $target :\x01$body\x01');
        },
        localAddress: _localAddress,
        limits: () => _settings.dccLimits,
      );
      manager.addListener(_schedulePublish);
      return manager;
    });
  }

  /// The address peers should dial for a direct DCC connection.
  String _localAddress() {
    for (final interfaces in _cachedInterfaces) {
      for (final address in interfaces.addresses) {
        if (address.type == InternetAddressType.IPv4 && !address.isLoopback) {
          return address.address;
        }
      }
    }
    return '127.0.0.1';
  }

  List<NetworkInterface> _cachedInterfaces = const <NetworkInterface>[];

  Future<void> refreshLocalAddresses() async {
    try {
      _cachedInterfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
    } catch (_) {
      _cachedInterfaces = const <NetworkInterface>[];
    }
  }

  Future<void> updateSettings(AppSettings next) async {
    _settings = next;
    await _db.setSetting('app.settings', next.encode());
    _publish();
    unawaited(_syncDockBadge());
  }

  // ---------------------------------------------------------------------------
  // DCC
  // ---------------------------------------------------------------------------

  Future<DccTransfer> sendDccFile(
    String networkId,
    String nick,
    String filePath, {
    bool reverse = false,
  }) async {
    final runtime = _networks[networkId];
    if (runtime == null) throw const DccException('no such network');
    final target = nick.trim();
    if (target.isEmpty) throw const DccException('pick a nick first');
    final manager = dccFor(networkId);
    final transfer = await manager.sendFile(target, filePath, reverse: reverse);
    _publish();
    return transfer;
  }

  Future<void> acceptDcc(String networkId, String transferId) async {
    await dccFor(networkId).accept(transferId);
    _publish();
  }

  Future<void> cancelDcc(String networkId, String transferId) async {
    await dccFor(networkId).cancel(transferId);
    _publish();
  }

  DccTransfer? pendingDccOffer(String networkId, String nick, String fileName) {
    for (final transfer in dccFor(networkId).transfers) {
      if (transfer.direction != DccDirection.receive) continue;
      if (transfer.state != DccState.offering) continue;
      if (transfer.peer.toLowerCase() != nick.toLowerCase()) continue;
      if (transfer.fileName.toLowerCase() != fileName.split('/').last.toLowerCase()) continue;
      return transfer;
    }
    return null;
  }

  void clearFinishedDcc() {
    for (final manager in _dcc.values) {
      manager.clearFinished();
    }
    _publish();
  }

  List<TransferView> _transferViews() {
    final views = <TransferView>[];
    for (final entry in _dcc.entries) {
      for (final transfer in entry.value.transfers) {
        views.add(TransferView(
          networkId: entry.key,
          id: transfer.id,
          direction: transfer.direction == DccDirection.send ? 'send' : 'receive',
          peer: transfer.peer,
          fileName: transfer.fileName,
          path: transfer.path,
          size: transfer.size,
          transferred: transfer.transferred,
          state: transfer.state.name,
          speed: transfer.speed,
          label: transfer.describeState(),
          error: transfer.error,
        ));
      }
    }
    views.sort((a, b) => a.id.compareTo(b.id));
    return views.reversed.toList(growable: false);
  }

  // ---------------------------------------------------------------------------
  // Media
  // ---------------------------------------------------------------------------

  Future<LinkPreview?> linkPreview(String url) {
    if (_linkCache.containsKey(url)) return Future<LinkPreview?>.value(_linkCache[url]);
    return _linkInflight.putIfAbsent(url, () async {
      final preview = await fetchLinkPreview(url);
      _linkCache[url] = preview;
      _linkInflight.remove(url);
      _publish();
      return preview;
    });
  }

  Future<UploadResult> uploadFile(String path) => uploader.upload(
        endpoint: _settings.uploadEndpoint,
        filePath: path,
      );

  NetworkRuntime? networkRuntime(String networkId) => _networks[networkId];

  Selection? get currentSelection => _selection;

  void clearTargetMessages(String networkId, String targetName) {
    final target = _networks[networkId]?.targets[targetName.toLowerCase()];
    if (target == null) return;
    target.messages = <ChatMessage>[];
    _publish();
  }

  void closeTargetByName(String networkId, String targetName) {
    final runtime = _networks[networkId];
    final target = runtime?.targets[targetName.toLowerCase()];
    if (runtime == null || target == null) return;
    runtime.targets.remove(target.key);
    runtime.order.remove(target.key);
    if (_selection != null &&
        _selection!.networkId == networkId &&
        _selection!.target.toLowerCase() == target.key) {
      _selection = runtime.order.isEmpty
          ? null
          : Selection(
              networkId: networkId,
              target: runtime.targets[runtime.order.first]!.name,
            );
    }
    _publish();
  }

  /// Mirrors an outbound script message into the archive when the server will
  /// not echo it back.
  void scriptNoteOutgoing(
    String networkId,
    String targetName,
    String text, {
    MessageKind kind = MessageKind.message,
  }) {
    final runtime = _networks[networkId];
    if (runtime == null) return;
    final client = runtime.client;
    if (client != null && client.hasCapability('echo-message')) return;
    _ingest(
      runtime,
      targetName,
      ChatMessage(
        networkId: runtime.id,
        target: targetName,
        nick: runtime.currentNick.isEmpty ? runtime.record.nick : runtime.currentNick,
        text: text,
        kind: kind,
        time: DateTime.now().toUtc(),
        isSelf: true,
      ),
    );
    _publish();
  }

  /// Shows a script's `/echo` output in a window or the server log.
  void scriptEcho(String networkId, String text, {String? window}) {
    final runtime = _networks[networkId];
    if (runtime == null) return;
    final targetName = window ?? '*server*';
    if (targetName == '*server*' || targetName.isEmpty) {
      _logServer(runtime, 'script', text);
      _publish();
      return;
    }
    _ingest(
      runtime,
      targetName,
      ChatMessage(
        networkId: runtime.id,
        target: targetName,
        nick: 'script',
        text: text,
        kind: MessageKind.server,
        time: DateTime.now().toUtc(),
      ),
    );
    _publish();
  }

  // ---------------------------------------------------------------------------
  // Bootstrap
  // ---------------------------------------------------------------------------

  Future<void> _bootstrap() async {
    _secureAvailable = _secrets.available;
    _settings = AppSettings.decode(await _db.getSetting('app.settings'));
    await _prepareMediaCache();
    await refreshLocalAddresses();
    unawaited(_notifications.requestPermission());
    await _loadScripts();
    final networks = await _db.loadNetworks();
    final channels = await _db.loadChannels();

    for (final record in networks) {
      final runtime = NetworkRuntime(
        record: record,
        channels: channels.where((channel) => channel.networkId == record.id).toList(),
      );
      for (final channel in runtime.channels) {
        runtime.target(channel.name);
      }
      _networks[record.id] = runtime;
      await _restoreReadState(runtime);
    }

    _ready = true;
    final firstNetwork = _networks.values.isEmpty ? null : _networks.values.first;
    if (firstNetwork != null && firstNetwork.order.isNotEmpty) {
      await select(firstNetwork.id, firstNetwork.targets[firstNetwork.order.first]!.name);
    }
    _publish();

    for (final runtime in _networks.values) {
      if (runtime.record.autoConnect) {
        unawaited(connectNetwork(runtime.id));
      }
    }
  }

  Future<void> _prepareMediaCache() async {
    try {
      final support = await getApplicationSupportDirectory();
      final directory = Directory('${support.path}${Platform.pathSeparator}media-cache');
      if (!directory.existsSync()) directory.createSync(recursive: true);
      _mediaCache = MediaCache(directory: directory);
    } catch (_) {
      _mediaCache = null;
    }
  }

  Future<void> _loadScripts() async {
    try {
      final support = await getApplicationSupportDirectory();
      _scripts.filesDirectory = Directory('${support.path}${Platform.pathSeparator}script-files');
    } catch (_) {
      _scripts.filesDirectory = null;
    }
    await _scripts.load();
  }

  Future<void> _restoreReadState(NetworkRuntime runtime) async {
    final counts = await _db.unreadCounts(runtime.id);
    final lines = await _db.unreadLines(runtime.id);
    counts.forEach((key, value) {
      final target = runtime.targets[key];
      if (target != null) target.unread = value;
    });
    for (final line in lines) {
      final target = runtime.targets[line.targetKey];
      if (target == null) continue;
      if (_isMentionText(runtime, line.nick, line.text)) target.mentions++;
    }
  }

  /// The welcome screen's one-click path: Libera.Chat over TLS with #frek-irc,
  /// auto-connect and auto-join so the next launch just works.
  Future<void> startOnLibera() async {
    final existing = _networks.values
        .where((runtime) => runtime.record.host == 'irc.libera.chat')
        .firstOrNull;
    final record = existing?.record ??
        await addNetwork(
          name: 'Libera.Chat',
          host: 'irc.libera.chat',
          port: 6697,
          tls: true,
          allowInvalidCertificate: false,
          nick: 'frek_guest',
          altNick: 'frek_guest_',
          realName: 'Frek IRC user',
          autoConnect: true,
          connectNow: true,
        );
    await addChannel(record.id, '#frek-irc');
    await select(record.id, '#frek-irc');
    if (existing != null) await connectNetwork(record.id);
  }

  // ---------------------------------------------------------------------------
  // Snapshot plumbing
  // ---------------------------------------------------------------------------

  void _publish() {
    _publishTimer?.cancel();
    _publishTimer = null;
    if (!ref.mounted) return;
    state = AppSnapshot(
      networks: [for (final runtime in _networks.values) runtime.toView()],
      selection: _selection,
      ready: _ready,
      paletteOpen: _paletteOpen,
      secureStorageAvailable: _secureAvailable,
      searchResults: _searchResults,
      searchQuery: _searchQuery,
      searching: _searching,
      nickListVisible: _nickListVisible,
      recentActivity: _recentActivity,
      transfers: _transferViews(),
      settings: _settings,
      replyDraft: _replyDraft,
      thread: _thread,
      focusedMessageId: _focusedMessageId,
      scriptWindows: _scriptWindows.values.toList(growable: false),
      scriptDialogs: _scriptDialogs.values.toList(growable: false),
      activeScriptWindow: _activeScriptWindow,
      scriptSockets: [
        for (final manager in _scriptSocketManagers.values) ...manager.sockets,
      ],
      socketPrompt: _socketPrompt,
      notice: _notice,
    );
  }

  void _schedulePublish() {
    if (_publishTimer != null) return;
    _publishTimer = Timer(const Duration(milliseconds: 40), _publish);
  }

  void _shutdown() {
    _publishTimer?.cancel();
    _typingTimer?.cancel();
    for (final runtime in _networks.values) {
      runtime.subscription?.cancel();
      runtime.client?.dispose();
    }
    _scripts.dispose();
    for (final manager in _dcc.values) {
      manager.dispose();
    }
    _dcc.clear();
    _notifications.dispose();
    _mediaCache?.dispose();
  }

  // ---------------------------------------------------------------------------
  // Connections
  // ---------------------------------------------------------------------------

  Future<void> connectNetwork(String networkId) async {
    final runtime = _networks[networkId];
    if (runtime == null) return;
    final existing = runtime.client;
    if (existing != null) {
      await existing.dispose();
      runtime.client = null;
      runtime.subscription?.cancel();
      runtime.subscription = null;
    }
    final password = await _secrets.readPassword(networkId);
    final client = IrcClient(config: runtime.record.toClientConfig(password: password));
    runtime.client = client;
    runtime.phase = ConnectionPhase.connecting;
    runtime.error = null;
    runtime.subscription = client.events.listen((event) => _onEvent(runtime, event));
    _publish();
    await client.connect();
  }

  Future<void> disconnectNetwork(String networkId) async {
    final runtime = _networks[networkId];
    if (runtime == null) return;
    await runtime.client?.disconnect();
    runtime.phase = ConnectionPhase.disconnected;
    _publish();
  }

  void _onEvent(NetworkRuntime runtime, IrcEvent event) {
    unawaited(_dispatchScript(runtime, event));
    switch (event) {
      case PhaseEvent():
        runtime.phase = event.phase;
        runtime.error = event.detail;
        runtime.retryIn = event.retryIn;
        if (event.phase == ConnectionPhase.connected) runtime.error = null;
      case LoggedInEvent():
        runtime.currentNick = event.nick;
        runtime.serverName = event.serverName;
        runtime.networkName = event.networkName.isEmpty ? runtime.record.name : event.networkName;
        runtime.caps = event.enabledCapabilities;
        _joinConfiguredChannels(runtime);
      case IsupportEvent():
        final network = event.tokens['NETWORK'];
        if (network != null && network.isNotEmpty) runtime.networkName = network;
      case CapabilitiesEvent():
        runtime.caps = event.enabled;
      case ChatEvent():
        final message = ChatMessage(
          networkId: runtime.id,
          target: event.target,
          nick: event.nick,
          text: event.text,
          kind: switch (event.kind) {
            ChatKind.message => MessageKind.message,
            ChatKind.action => MessageKind.action,
            ChatKind.notice => MessageKind.notice,
            ChatKind.server => MessageKind.server,
          },
          time: event.time,
          msgId: event.msgid,
          replyTo: event.replyTo,
          account: event.account,
          isHistory: event.isHistory,
          isSelf: event.isSelf,
          tags: event.tags,
        );
        _ingest(runtime, event.target, message);
      case JoinEvent():
        final target = runtime.target(event.channel);
        if (event.isSelf) {
          target.joined = true;
          runtime.currentNick = event.nick;
        }
        _mergeMember(target, event.nick, account: event.account);
        _ingest(
          runtime,
          event.channel,
          _eventMessage(runtime, event.channel, event.nick, 'joined',
              account: event.account, time: event.time, isSelf: event.isSelf, event: 'join'),
        );
      case PartEvent():
        final target = runtime.target(event.channel);
        _removeMember(target, event.nick);
        if (event.isSelf) target.joined = false;
        _ingest(
          runtime,
          event.channel,
          _eventMessage(runtime, event.channel, event.nick,
              event.reason.isEmpty ? 'left' : 'left · ${event.reason}',
              time: event.time, isSelf: event.isSelf, event: 'part'),
        );
      case QuitEvent():
        for (final target in runtime.targets.values) {
          if (_removeMember(target, event.nick)) {
            _ingest(
              runtime,
              target.name,
              _eventMessage(runtime, target.name, event.nick,
                  event.reason.isEmpty ? 'quit' : 'quit · ${event.reason}',
                  time: event.time, isSelf: event.isSelf, event: 'quit'),
            );
          }
        }
      case KickEvent():
        final target = runtime.target(event.channel);
        _removeMember(target, event.nick);
        if (event.isSelf) target.joined = false;
        _ingest(
          runtime,
          event.channel,
          _eventMessage(runtime, event.channel, event.nick,
              'was kicked by ${event.by}${event.reason.isEmpty ? '' : ' · ${event.reason}'}',
              time: event.time, isSelf: event.isSelf, event: 'kick'),
        );
      case NickChangeEvent():
        for (final target in runtime.targets.values) {
          final index = target.members.indexWhere((member) => member.nick == event.oldNick);
          if (index >= 0) {
            final members = List<IrcMemberSnapshot>.of(target.members);
            members[index] = IrcMemberSnapshot(
              nick: event.newNick,
              modes: members[index].modes,
              away: members[index].away,
              account: members[index].account,
            );
            target.members = members;
          }
        }
        if (event.isSelf) runtime.currentNick = event.newNick;
        final channel = _channelForNick(runtime, event.oldNick);
        if (channel != null) {
          _ingest(
            runtime,
            channel,
            _eventMessage(runtime, channel, event.oldNick, 'is now known as ${event.newNick}',
                time: event.time, isSelf: event.isSelf, event: 'nick'),
          );
        }
      case ModeEvent():
        if (!event.target.startsWith('#') && !event.target.startsWith('&')) {
          final changes = event.changes.map((change) => change.toString()).join(' ');
          _logServer(runtime, event.by, 'set mode $changes on ${event.target}');
          break;
        }
        final changes = event.changes.map((change) => change.toString()).join(' ');
        _ingest(
          runtime,
          event.target,
          _eventMessage(runtime, event.target, event.by, 'set mode $changes',
              time: event.time, event: 'mode'),
        );
      case TopicEvent():
        final target = runtime.target(event.channel);
        target.topic = event.topic;
        target.topicSetBy = event.by;
        if (!event.isInitial) {
          _ingest(
            runtime,
            event.channel,
            _eventMessage(runtime, event.channel, event.by ?? 'server',
                'changed the topic to “${event.topic}”',
                time: event.time, event: 'topic'),
          );
        }
      case MembersEvent():
        final target = runtime.target(event.channel);
        target.members = [
          for (final member in event.members)
            IrcMemberSnapshot(
              nick: member.nick,
              modes: member.modes,
              away: member.away,
              account: member.account,
            ),
        ];
      case AwayEvent():
        for (final target in runtime.targets.values) {
          final index = target.members.indexWhere((member) => member.nick == event.nick);
          if (index >= 0) {
            final members = List<IrcMemberSnapshot>.of(target.members);
            members[index] = IrcMemberSnapshot(
              nick: members[index].nick,
              modes: members[index].modes,
              away: event.away,
              account: members[index].account,
            );
            target.members = members;
          }
        }
      case CtcpEvent():
        if (event.verb == 'DCC') {
          dccFor(runtime.id).handleCtcp(event.nick, event.body);
          _publish();
        }
      case ServerNoticeEvent():
        final line = ChatMessage(
          networkId: runtime.id,
          target: '*server*',
          nick: runtime.serverName.isEmpty ? runtime.record.name : runtime.serverName,
          text: event.text,
          kind: MessageKind.server,
          time: DateTime.now().toUtc(),
        );
        runtime.serverLog.add(line);
        if (runtime.serverLog.length > 400) runtime.serverLog.removeAt(0);
        if (event.text.toLowerCase().contains('error') ||
            (event.numeric != null && event.numeric! >= 400 && event.numeric! < 500)) {
          runtime.error = event.text;
        }
      case SaslEvent():
        final line = ChatMessage(
          networkId: runtime.id,
          target: '*server*',
          nick: 'sasl',
          text: switch (event.outcome) {
            SaslOutcome.success => 'authenticated${event.account == null ? '' : ' as ${event.account}'}',
            SaslOutcome.failed => 'failed: ${event.detail ?? 'unknown error'}',
            SaslOutcome.aborted => 'aborted',
          },
          kind: MessageKind.server,
          time: DateTime.now().toUtc(),
        );
        runtime.serverLog.add(line);
      case TypingEvent():
        final target = runtime.targets[event.target.toLowerCase()];
        if (target == null || event.nick == runtime.currentNick) break;
        if (event.state == 'active') {
          target.typing.add(event.nick);
          Timer(const Duration(seconds: 7), () {
            target.typing.remove(event.nick);
            _schedulePublish();
          });
        } else {
          target.typing.remove(event.nick);
        }
      case ReactionEvent():
      case ReadMarkerEvent():
      case TagMessageEvent():
      case RawEvent():
        break;
    }
    _schedulePublish();
  }

  void _logServer(NetworkRuntime runtime, String nick, String text) {
    runtime.serverLog.add(ChatMessage(
      networkId: runtime.id,
      target: '*server*',
      nick: nick,
      text: text,
      kind: MessageKind.server,
      time: DateTime.now().toUtc(),
    ));
    if (runtime.serverLog.length > 400) runtime.serverLog.removeAt(0);
  }

  ChatMessage _eventMessage(
    NetworkRuntime runtime,
    String target,
    String nick,
    String text, {
    required DateTime time,
    required String event,
    bool isSelf = false,
    String? account,
  }) {
    return ChatMessage(
      networkId: runtime.id,
      target: target,
      nick: nick,
      text: text,
      kind: MessageKind.event,
      event: event,
      time: time,
      isSelf: isSelf,
      account: account,
    );
  }

  void _ingest(NetworkRuntime runtime, String targetName, ChatMessage message) {
    if (targetName.isEmpty) return;
    final selfNick = runtime.currentNick.isEmpty ? runtime.record.nick : runtime.currentNick;
    if (targetName.toLowerCase() == selfNick.toLowerCase()) {
      // Server-side notices and mode changes addressed to us belong in the
      // server log, never in a direct message window with ourselves.
      _logServer(runtime, message.nick, message.text);
      return;
    }
    final target = runtime.target(targetName);
    final selected = _selection != null &&
        _selection!.networkId == runtime.id &&
        _selection!.target.toLowerCase() == target.key;
    final chatLike = message.kind == MessageKind.message ||
        message.kind == MessageKind.action ||
        message.kind == MessageKind.notice;
    final messages = List<ChatMessage>.of(target.messages)..add(message);
    if (messages.length > _memoryWindow) {
      messages.removeRange(0, messages.length - _memoryWindow);
      target.hasMore = true;
    }
    target.messages = messages;
    if (chatLike && !message.isSelf && !selected) {
      target.unread++;
      if (_isMentionText(runtime, message.nick, message.text)) target.mentions++;
    }
    if (chatLike && !message.isSelf) {
      _maybeNotify(runtime, target, message);
    }
    if (selected && chatLike && !message.isSelf) {
      unawaited(_db.markRead(
        networkId: runtime.id,
        targetKey: target.key,
        at: message.time,
      ));
    }
    unawaited(_db.insertMessage(message));
  }

  bool _isMentionText(NetworkRuntime runtime, String nick, String text) {
    final me = runtime.currentNick.isEmpty ? runtime.record.nick : runtime.currentNick;
    if (me.isEmpty) return false;
    final plain = IrcFormatting.strip(text);
    final pattern = RegExp(
      '(^|[^A-Za-z0-9_\\[\\]\\\\`^{}|-])${RegExp.escape(me)}([^A-Za-z0-9_\\[\\]\\\\`^{}|-]|\$)',
      caseSensitive: false,
    );
    return pattern.hasMatch(plain);
  }

  bool _mergeMember(TargetRuntime target, String nick, {String? account}) {
    final existing = target.members.indexWhere((member) => member.nick == nick);
    if (existing >= 0) return false;
    target.members = [
      ...target.members,
      IrcMemberSnapshot(nick: nick, account: account),
    ];
    return true;
  }

  bool _removeMember(TargetRuntime target, String nick) {
    final index = target.members.indexWhere((member) => member.nick == nick);
    if (index < 0) return false;
    final members = List<IrcMemberSnapshot>.of(target.members)..removeAt(index);
    target.members = members;
    return true;
  }

  String? _channelForNick(NetworkRuntime runtime, String nick) {
    for (final target in runtime.targets.values) {
      if (!target.isChannel) continue;
      if (target.members.any((member) => member.nick == nick)) return target.name;
    }
    return null;
  }

  void _joinConfiguredChannels(NetworkRuntime runtime) {
    final client = runtime.client;
    if (client == null) return;
    for (final channel in runtime.channels) {
      if (!channel.autoJoin) continue;
      runtime.target(channel.name);
      client.join(channel.name);
    }
  }

  // ---------------------------------------------------------------------------
  // Selection, history and read state
  // ---------------------------------------------------------------------------

  Future<void> select(String networkId, String target) async {
    final runtime = _networks[networkId];
    if (runtime == null) return;
    final view = runtime.target(target);
    _selection = Selection(networkId: networkId, target: view.name);
    if (!view.historyLoaded) {
      view.historyLoaded = true;
      if (view.messages.isEmpty) {
        final rows = await _db.recentMessages(
          networkId: networkId,
          targetKey: view.key,
          limit: 400,
        );
        view.messages = rows;
        view.hasMore = rows.length >= 400;
      }
    }
    view.unread = 0;
    view.mentions = 0;
    view.typing.clear();
    await _db.markRead(
      networkId: networkId,
      targetKey: view.key,
      at: DateTime.now().toUtc(),
    );
    _searchResults = <ChatMessage>[];
    _searchQuery = '';
    _publish();
  }

  Future<void> loadOlder() async {
    final current = _selection;
    if (current == null) return;
    final runtime = _networks[current.networkId];
    if (runtime == null) return;
    final target = runtime.targets[current.target.toLowerCase()];
    if (target == null || target.loadingOlder || !target.hasMore) return;
    target.loadingOlder = true;
    _schedulePublish();
    final earliest = target.messages.isEmpty ? null : target.messages.first.time;
    final rows = await _db.recentMessages(
      networkId: current.networkId,
      targetKey: target.key,
      limit: 200,
      beforeTime: earliest?.millisecondsSinceEpoch,
    );
    target.messages = [...rows, ...target.messages];
    target.hasMore = rows.length >= 200;
    target.loadingOlder = false;
    _publish();
  }

  Future<void> markSelectionRead() async {
    final current = _selection;
    if (current == null) return;
    final runtime = _networks[current.networkId];
    if (runtime == null) return;
    final target = runtime.targets[current.target.toLowerCase()];
    if (target == null) return;
    target.unread = 0;
    target.mentions = 0;
    await _db.markRead(
      networkId: current.networkId,
      targetKey: target.key,
      at: DateTime.now().toUtc(),
    );
    _schedulePublish();
  }

  void clearTarget() {
    final current = _selection;
    if (current == null) return;
    final runtime = _networks[current.networkId];
    final target = runtime?.targets[current.target.toLowerCase()];
    if (target == null) return;
    target.messages = <ChatMessage>[];
    _publish();
  }

  // ---------------------------------------------------------------------------
  // Sending
  // ---------------------------------------------------------------------------

  List<String> composerHistory(String networkId, String target) =>
      _composerHistory['$networkId/${target.toLowerCase()}'] ?? const [];

  Future<void> sendMessage(String raw) async {
    final current = _selection;
    if (current == null) return;
    final runtime = _networks[current.networkId];
    if (runtime == null) return;
    final target = runtime.targets[current.target.toLowerCase()];
    if (target == null) return;
    final text = raw.trimRight();
    if (text.trim().isEmpty) return;

    final history = _composerHistory.putIfAbsent(
      '${current.networkId}/${target.key}',
      () => <String>[],
    );
    if (history.isEmpty || history.last != text) {
      history.add(text);
      if (history.length > 100) history.removeAt(0);
    }

    _notifyTyping(runtime, target, false);

    if (text.startsWith('/')) {
      await _handleCommand(runtime, target, text.substring(1));
      return;
    }

    if (!_scripts.allowInput(runtime.id, target.name, text)) {
      _publish();
      return;
    }

    final client = runtime.client;
    if (!target.isChannel && !target.joined) {
      // A direct message window is always "open".
    } else if (target.isChannel && !target.joined) {
      client?.join(target.name);
    }

    final draft = _replyDraft;
    final replying = draft != null &&
        draft.networkId == runtime.id &&
        draft.target.toLowerCase() == target.key;
    _replyDraft = null;
    String outgoing = text;
    String? replyTo;
    if (replying) {
      if (client != null && client.hasCapability('draft/reply')) {
        replyTo = draft.msgId;
      } else {
        outgoing = draft.quote(text);
      }
    }
    client?.privmsg(target.name, outgoing, replyTo: replyTo);
    if (client == null || !client.hasCapability('echo-message')) {
      _ingest(
        runtime,
        target.name,
        ChatMessage(
          networkId: runtime.id,
          target: target.name,
          nick: runtime.currentNick.isEmpty ? runtime.record.nick : runtime.currentNick,
          text: outgoing,
          time: DateTime.now().toUtc(),
          replyTo: replyTo,
          isSelf: true,
        ),
      );
    }
    _publish();
  }

  /// Sends a reply into the open thread pane.
  Future<void> sendThreadReply(String text) async {
    final thread = _thread;
    if (thread == null) return;
    final body = text.trim();
    if (body.isEmpty) return;
    final runtime = _networks[thread.networkId];
    if (runtime == null) return;
    final client = runtime.client;
    final rootId = thread.root.msgId;
    String outgoing = body;
    String? replyTo;
    if (rootId != null && rootId.isNotEmpty && client != null &&
        client.hasCapability('draft/reply')) {
      replyTo = rootId;
    } else {
      outgoing = '> ${thread.root.nick}: '
          '${thread.root.text.replaceAll(RegExp(r'\s+'), ' ').trim()}\n$body';
    }
    client?.privmsg(thread.root.target, outgoing, replyTo: replyTo);
    final message = ChatMessage(
      networkId: runtime.id,
      target: thread.root.target,
      nick: runtime.currentNick.isEmpty ? runtime.record.nick : runtime.currentNick,
      text: outgoing,
      time: DateTime.now().toUtc(),
      replyTo: replyTo,
      isSelf: true,
    );
    if (client == null || !client.hasCapability('echo-message')) {
      _ingest(runtime, thread.root.target, message);
      _thread = ThreadView(
        networkId: thread.networkId,
        target: thread.target,
        root: thread.root,
        replies: [...thread.replies, message],
      );
    }
    _publish();
  }

  Future<void> _handleCommand(NetworkRuntime runtime, TargetRuntime target, String input) async {
    final space = input.indexOf(' ');
    final command = (space < 0 ? input : input.substring(0, space)).toLowerCase();
    final rest = space < 0 ? '' : input.substring(space + 1).trim();
    final client = runtime.client;

    void serverNotice(String text) {
      runtime.serverLog.add(ChatMessage(
        networkId: runtime.id,
        target: '*server*',
        nick: 'frek',
        text: text,
        kind: MessageKind.server,
        time: DateTime.now().toUtc(),
      ));
      if (runtime.serverLog.length > 400) runtime.serverLog.removeAt(0);
    }

    switch (command) {
      case 'join':
        final parts = rest.split(RegExp(r'\s+'));
        final channel = parts.first;
        if (channel.isEmpty) return;
        final key = parts.length > 1 ? parts[1] : null;
        final normalized = channel.startsWith('#') || channel.startsWith('&') ? channel : '#$channel';
        await addChannel(runtime.id, normalized, joinNow: false);
        client?.join(normalized, key: key);
        await select(runtime.id, normalized);
      case 'part':
        final channel = rest.isEmpty ? target.name : rest.split(' ').first;
        client?.part(channel);
        final parted = runtime.targets[channel.toLowerCase()];
        if (parted != null) parted.joined = false;
      case 'hop':
        client?.part(target.name, reason: 'hopping');
        client?.join(target.name);
      case 'msg':
      case 'query':
        final parts = rest.split(' ');
        if (parts.length < 2) return;
        final nick = parts.first;
        final body = rest.substring(nick.length + 1);
        final dm = runtime.target(nick)..historyLoaded = true;
        await select(runtime.id, nick);
        client?.privmsg(nick, body);
        if (client == null || !client.hasCapability('echo-message')) {
          _ingest(
            runtime,
            nick,
            ChatMessage(
              networkId: runtime.id,
              target: nick,
              nick: runtime.currentNick.isEmpty ? runtime.record.nick : runtime.currentNick,
              text: body,
              time: DateTime.now().toUtc(),
              isSelf: true,
            ),
          );
        }
        dm.unread = 0;
      case 'me':
        client?.action(target.name, rest);
        if (client == null || !client.hasCapability('echo-message')) {
          _ingest(
            runtime,
            target.name,
            ChatMessage(
              networkId: runtime.id,
              target: target.name,
              nick: runtime.currentNick.isEmpty ? runtime.record.nick : runtime.currentNick,
              text: rest,
              kind: MessageKind.action,
              time: DateTime.now().toUtc(),
              isSelf: true,
            ),
          );
        }
      case 'notice':
        final parts = rest.split(' ');
        if (parts.length < 2) return;
        client?.notice(parts.first, rest.substring(parts.first.length + 1));
      case 'nick':
        if (rest.isEmpty) return;
        client?.setNick(rest);
      case 'topic':
        final spaceIndex = rest.indexOf(' ');
        if (spaceIndex < 0) {
          if (rest.isNotEmpty) client?.setTopic(target.name, rest);
          return;
        }
        final channel = rest.substring(0, spaceIndex);
        final topic = rest.substring(spaceIndex + 1);
        client?.setTopic(runtime.target(channel).name, topic);
      case 'away':
        client?.away(rest.isEmpty ? null : rest);
        serverNotice(rest.isEmpty ? 'Away status cleared' : 'Away: $rest');
      case 'quit':
        await disconnectNetwork(runtime.id);
      case 'raw':
      case 'quote':
        if (rest.isNotEmpty) client?.raw(rest);
      case 'whois':
        if (rest.isNotEmpty) client?.whois(rest);
      case 'kick':
        final parts = rest.split(' ');
        if (parts.length < 2) return;
        client?.kick(parts.first, parts[1],
            reason: parts.length > 2 ? parts.sublist(2).join(' ') : '');
      case 'invite':
        if (rest.isNotEmpty) client?.invite(target.name, rest);
      case 'clear':
        clearTarget();
      case 'close':
        closeTarget();
      case 'monitor':
        if (rest.isNotEmpty) client?.monitorAdd(rest.split(' '));
      case 'help':
        serverNotice(
          'Commands: /join /part /hop /msg /query /me /notice /nick /topic /away /quit '
          '/raw /whois /kick /invite /clear /close /monitor, plus your own mSL aliases',
        );
      default:
        if (_scripts.runAliasCommand(runtime.id, target.name, input)) {
          _publish();
          return;
        }
        serverNotice('Unknown command /$command — try /help');
    }
    _publish();
  }

  Future<void> _dispatchScript(NetworkRuntime runtime, IrcEvent event) async {
    if (!_scripts.loaded) return;
    try {
      _scripts.dispatch(runtime.id, event);
    } catch (error) {
      _scripts.log.add(MslLogLevel.error, 'frek.mrc', 'script failed on ${event.runtimeType}: $error');
    }
  }

  void _maybeNotify(NetworkRuntime runtime, TargetRuntime target, ChatMessage message) {
    if (!message.kind.name.startsWith('mess') &&
        message.kind != MessageKind.message &&
        message.kind != MessageKind.action &&
        message.kind != MessageKind.notice) {
      return;
    }
    final selected = _selection != null &&
        _selection!.networkId == runtime.id &&
        _selection!.target.toLowerCase() == target.key;
    final mention = _isMentionText(runtime, message.nick, message.text);
    final isPrivate = !target.isChannel;
    if (!_settings.wantsNotification(
      networkId: runtime.id,
      isMention: mention,
      isPrivate: isPrivate,
    )) {
      return;
    }
    if (selected) return;
    final title = isPrivate ? '${message.nick} · private message' : '${message.nick} in ${target.name}';
    final preview = message.text.length > 160 ? '${message.text.substring(0, 160)}…' : message.text;
    final payload = '${runtime.id}|${target.name}';
    unawaited(_notifications.show(title: title, body: preview, payload: payload).then((delivered) {
      // No native path (or the OS refused): show it inside the window instead,
      // so a mention is never silently dropped on a platform without a toast.
      if (!delivered) _showInAppNotice(title, preview, payload);
    }));
    unawaited(_syncDockBadge());
  }

  Future<void> _syncDockBadge() async {
    var mentions = 0;
    for (final runtime in _networks.values) {
      for (final target in runtime.targets.values) {
        mentions += target.mentions;
      }
    }
    _dccBadge = _dcc.values.fold<int>(0, (sum, manager) => sum + 0);
    await _notifications.setBadge(
      _settings.notifyDockBadge ? mentions + _dccBadge : 0,
    );
  }

  void _showInAppNotice(String title, String body, String payload) {
    if (!ref.mounted) return;
    _notice = AppNotice(id: ++_noticeSeq, title: title, body: body, payload: payload);
    _noticeTimer?.cancel();
    _noticeTimer = Timer(const Duration(seconds: 8), () {
      if (!ref.mounted) return;
      _notice = null;
      _publish();
    });
    _publish();
  }

  void dismissNotice() {
    _noticeTimer?.cancel();
    _notice = null;
    _publish();
  }

  /// Opens the target a notice came from and clears the banner.
  Future<void> openNotice() async {
    final notice = _notice;
    dismissNotice();
    if (notice == null || notice.payload.isEmpty) return;
    final parts = notice.payload.split('|');
    if (parts.length < 2) return;
    if (_networks.containsKey(parts[0])) await select(parts[0], parts[1]);
  }

  void _notifyTyping(NetworkRuntime runtime, TargetRuntime target, bool active) {
    final client = runtime.client;
    if (client == null || !client.hasCapability('draft/typing')) return;
    if (active == _typingSent) return;
    _typingSent = active;
    _typingTimer?.cancel();
    client.typing(target.name, active);
    if (active) {
      _typingTimer = Timer(const Duration(seconds: 4), () {
        _typingSent = false;
        client.typing(target.name, false);
      });
    }
  }

  void composerChanged() {
    final current = _selection;
    if (current == null) return;
    final runtime = _networks[current.networkId];
    final target = runtime?.targets[current.target.toLowerCase()];
    if (runtime == null || target == null) return;
    _notifyTyping(runtime, target, true);
  }

  void closeTarget() {
    final current = _selection;
    if (current == null) return;
    final runtime = _networks[current.networkId];
    if (runtime == null) return;
    final target = runtime.targets[current.target.toLowerCase()];
    if (target == null) return;
    runtime.targets.remove(target.key);
    runtime.order.remove(target.key);
    if (runtime.order.isNotEmpty) {
      _selection = Selection(networkId: runtime.id, target: runtime.targets[runtime.order.first]!.name);
    } else {
      _selection = null;
    }
    _publish();
  }

  // ---------------------------------------------------------------------------
  // Network and channel management
  // ---------------------------------------------------------------------------

  Future<NetworkRecord> addNetwork({
    required String name,
    required String host,
    required int port,
    required bool tls,
    required bool allowInvalidCertificate,
    required String nick,
    String? altNick,
    String? realName,
    String? saslAccount,
    SaslMechanism? saslMechanism,
    String? password,
    bool autoConnect = true,
    bool connectNow = false,
  }) async {
    final id = 'net-${DateTime.now().microsecondsSinceEpoch}-${_idSeq++}';
    final record = NetworkRecord(
      id: id,
      name: name.isEmpty ? host : name,
      host: host,
      port: port,
      tls: tls,
      allowInvalidCertificate: allowInvalidCertificate,
      nick: nick,
      altNick: altNick,
      realName: realName,
      saslAccount: saslAccount,
      saslMechanism: saslMechanism,
      autoConnect: autoConnect,
      sortOrder: _networks.length,
    );
    await _db.saveNetwork(record);
    if (password != null && password.isNotEmpty) {
      await _secrets.writePassword(id, password);
    }
    final runtime = NetworkRuntime(record: record, channels: <ChannelRecord>[]);
    _networks[id] = runtime;
    _publish();
    if (connectNow || autoConnect) {
      unawaited(connectNetwork(id));
    }
    return record;
  }

  Future<void> updateNetwork(
    NetworkRecord record, {
    String? password,
    bool reconnect = false,
  }) async {
    await _db.saveNetwork(record);
    if (password != null) {
      if (password.isEmpty) {
        await _secrets.deletePassword(record.id);
      } else {
        await _secrets.writePassword(record.id, password);
      }
    }
    final runtime = _networks[record.id];
    if (runtime != null) {
      runtime.record = record;
      runtime.channels = runtime.channels;
    }
    _publish();
    if (reconnect && runtime != null) {
      await connectNetwork(record.id);
    }
  }

  Future<void> removeNetwork(String id) async {
    final runtime = _networks.remove(id);
    await runtime?.client?.dispose();
    await runtime?.subscription?.cancel();
    await _secrets.deletePassword(id);
    await _db.deleteNetwork(id);
    if (_selection?.networkId == id) {
      _selection = _networks.isEmpty
          ? null
          : Selection(
              networkId: _networks.values.first.id,
              target: _networks.values.first.targets.isEmpty
                  ? '*server*'
                  : _networks.values.first.targets.values.first.name,
            );
    }
    _publish();
  }

  Future<void> addChannel(
    String networkId,
    String name, {
    bool autoJoin = true,
    bool joinNow = true,
  }) async {
    final runtime = _networks[networkId];
    if (runtime == null) return;
    final normalized = name.startsWith('#') || name.startsWith('&') ? name : '#$name';
    if (runtime.channels.any((channel) => channel.name.toLowerCase() == normalized.toLowerCase())) {
      return;
    }
    final record = ChannelRecord(
      id: 'chan-${DateTime.now().microsecondsSinceEpoch}-${_idSeq++}',
      networkId: networkId,
      name: normalized,
      autoJoin: autoJoin,
      sortOrder: runtime.channels.length,
    );
    await _db.saveChannel(record);
    runtime.channels = [...runtime.channels, record];
    runtime.target(normalized);
    if (joinNow && autoJoin && runtime.client?.phase == ConnectionPhase.connected) {
      runtime.client?.join(normalized);
    }
    _publish();
  }

  Future<void> removeChannel(String networkId, String channelId) async {
    final runtime = _networks[networkId];
    if (runtime == null) return;
    final index = runtime.channels.indexWhere((item) => item.id == channelId);
    if (index < 0) return;
    await _db.deleteChannel(channelId);
    runtime.channels = runtime.channels.where((item) => item.id != channelId).toList();
    _publish();
  }

  Future<void> setChannelAutoJoin(String networkId, String channelId, bool autoJoin) async {
    final runtime = _networks[networkId];
    if (runtime == null) return;
    final index = runtime.channels.indexWhere((item) => item.id == channelId);
    if (index < 0) return;
    final updated = runtime.channels[index].copyWith(autoJoin: autoJoin);
    await _db.saveChannel(updated);
    runtime.channels = [...runtime.channels]..[index] = updated;
    _publish();
  }

  Future<void> openDirectMessage(String networkId, String nick) async {
    await select(networkId, nick);
  }

  Future<void> sendRaw(String networkId, String line) async {
    _networks[networkId]?.client?.raw(line);
  }

  // ---------------------------------------------------------------------------
  // Palette and search
  // ---------------------------------------------------------------------------

  void openPalette() {
    _paletteOpen = true;
    _publish();
    unawaited(_loadRecentActivity());
  }

  Future<void> _loadRecentActivity() async {
    final rows = await _db.recentActivity(limit: 8);
    if (!ref.mounted) return;
    _recentActivity = rows;
    if (_paletteOpen && _searchQuery.isEmpty) _publish();
  }

  void closePalette() {
    _paletteOpen = false;
    _searchQuery = '';
    _searchResults = <ChatMessage>[];
    _publish();
  }

  void togglePalette() => _paletteOpen ? closePalette() : openPalette();

  void toggleNickList() {
    _nickListVisible = !_nickListVisible;
    _publish();
  }

  Future<void> search(String query) async {
    _searchQuery = query;
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      _searchResults = <ChatMessage>[];
      _searching = false;
      _publish();
      return;
    }
    final token = ++_searchToken;
    _searching = true;
    _publish();
    final hits = await _db.search(trimmed, limit: 60);
    if (token != _searchToken || !ref.mounted) return;
    _searchResults = hits.map((hit) => hit.message).toList();
    _searching = false;
    _publish();
  }

  /// Jump to a message found by the palette.
  Future<void> revealMessage(ChatMessage message) async {
    await select(message.networkId, message.target);
    _paletteOpen = false;
    _publish();
  }

  List<String> get networkIds => _networks.keys.toList();

  NetworkRuntime? runtimeFor(String networkId) => _networks[networkId];

  List<SearchHit> searchHits(String targetKey) => _searchHitsByTarget[targetKey] ?? const [];

  Future<bool> hasPassword(String networkId) async {
    final value = await _secrets.readPassword(networkId);
    return value != null && value.isNotEmpty;
  }

  /// Test seam: inject archived messages without a server.
  void ingestForTest(NetworkRuntime runtime, String target, ChatMessage message) =>
      _ingest(runtime, target, message);

  Future<void> reloadAll() async {
    final networks = await _db.loadNetworks();
    for (final record in networks) {
      final runtime = _networks[record.id];
      runtime?.record = record;
    }
    _publish();
  }

  Future<void> reconnectAll() async {
    for (final runtime in _networks.values) {
      if (runtime.record.autoConnect) {
        await connectNetwork(runtime.id);
      }
    }
  }

  int get maxNetworks => 32;


  // ---------------------------------------------------------------------------
  // Script surface: custom windows, dialogs and socket permissions
  // ---------------------------------------------------------------------------

  static String _windowKey(String name) =>
      name.startsWith('@') ? name.toLowerCase() : '@${name.toLowerCase()}';

  List<MslScriptWindow> get scriptWindows => _scriptWindows.values.toList(growable: false);

  MslScriptWindow? scriptWindowNamed(String name) => _scriptWindows[_windowKey(name)];

  MslScriptWindow scriptWindowCreate({
    required String name,
    MslWindowKind kind = MslWindowKind.listbox,
    String? title,
    bool hidden = false,
    bool minimized = false,
    String? associated,
    int? x,
    int? y,
    int? w,
    int? h,
    String scriptId = '',
    String scriptName = 'script',
    String networkId = '',
  }) {
    final key = _windowKey(name);
    final existing = _scriptWindows[key];
    if (existing != null) {
      existing.kind = kind;
      if (title != null && title.isNotEmpty) existing.title = title;
      existing.hidden = hidden;
      existing.minimized = minimized;
      if (associated != null) existing.associated = associated;
      existing.x = x ?? existing.x;
      existing.y = y ?? existing.y;
      existing.w = w ?? existing.w;
      existing.h = h ?? existing.h;
      _publish();
      return existing;
    }
    final window = MslScriptWindow(
      name: key,
      kind: kind,
      title: title ?? key,
      hidden: hidden,
      minimized: minimized,
      associated: associated,
      x: x ?? 80,
      y: y ?? 80,
      w: w ?? 460,
      h: h ?? 320,
      scriptId: scriptId,
      scriptName: scriptName,
    );
    _scriptWindows[key] = window;
    _scriptWindowNetworks[key] = networkId;
    _publish();
    return window;
  }

  void scriptWindowMutated(MslScriptWindow window) => _schedulePublish();

  void scriptWindowClose(String name) {
    final key = _windowKey(name);
    if (_scriptWindows.remove(key) == null) return;
    _scriptWindowNetworks.remove(key);
    if (_activeScriptWindow == key) _activeScriptWindow = null;
    final selection = _selection;
    if (selection != null && selection.target.toLowerCase() == key) {
      final network = _networks[selection.networkId];
      if (network != null && network.order.isNotEmpty) {
        final first = network.targets[network.order.first];
        if (first != null) unawaited(select(network.id, first.name));
      }
    }
    _publish();
  }

  String? get activeScriptWindowName => _activeScriptWindow;

  Future<void> scriptWindowActivate(String name) async {
    final key = _windowKey(name);
    final window = _scriptWindows[key];
    if (window == null) return;
    window.hidden = false;
    window.minimized = false;
    _activeScriptWindow = key;
    final networkId = _scriptWindowNetworks[key] ??
        _selection?.networkId ??
        (_networks.keys.isEmpty ? null : _networks.keys.first);
    if (networkId != null) await select(networkId, key);
    _publish();
  }

  void scriptWindowSelect(String name, int index) {
    final window = _scriptWindows[_windowKey(name)];
    if (window == null) return;
    window.selected = index;
    _publish();
  }

  void scriptWindowEditText(String name, String text) {
    final window = _scriptWindows[_windowKey(name)];
    if (window == null) return;
    window.editText = text;
  }

  /// An editbox line: fires `on INPUT:@win:*` so the script decides what to do,
  /// then clears the box, which is what mIRC's custom editbox does.
  void scriptWindowSubmit(String name, String text) {
    final key = _windowKey(name);
    final window = _scriptWindows[key];
    if (window == null) return;
    window.editText = '';
    final networkId = _scriptWindowNetworks[key] ??
        _selection?.networkId ??
        (_networks.keys.isEmpty ? null : _networks.keys.first);
    _publish();
    if (networkId == null) return;
    _scripts.runtimeFor(networkId).dispatch(MslEvent(
          name: 'INPUT',
          nick: _networks[networkId]?.currentNick ?? '',
          text: text,
          channel: key,
          target: key,
        ));
  }

  void setActiveScriptWindow(String? name) {
    _activeScriptWindow = name == null ? null : _windowKey(name);
    _publish();
  }

  List<String> get scriptDialogTables => [
        for (final script in _scripts.scripts)
          for (final dialog in script.dialogs) dialog.name,
      ];

  bool scriptHasDialogTable(String table) {
    final wanted = table.toLowerCase();
    for (final script in _scripts.scripts) {
      for (final dialog in script.dialogs) {
        if (dialog.name.toLowerCase() == wanted) return true;
      }
    }
    return false;
  }

  MslDialogInstance? scriptDialogNamed(String name) => _scriptDialogs[name.toLowerCase()];

  List<MslDialogInstance> get openScriptDialogs => _scriptDialogs.values.toList(growable: false);

  MslDialogInstance? scriptDialogOpen({
    required String table,
    String? asName,
    bool modal = false,
    String scriptId = '',
    String scriptName = 'script',
    String networkId = '',
  }) {
    final wanted = table.toLowerCase();
    MslDialogLayout? layout;
    for (final script in _scripts.scripts) {
      for (final dialog in script.dialogs) {
        if (dialog.name.toLowerCase() == wanted) layout = dialog;
      }
    }
    if (layout == null) return null;
    final name = (asName == null || asName.isEmpty) ? layout.name : asName;
    final key = name.toLowerCase();
    final existing = _scriptDialogs[key];
    if (existing != null) {
      existing.activeId = 0;
      if (layout.title.isNotEmpty) existing.layout.title = layout.title;
      _publish();
      return existing;
    }
    final instance = MslDialogInstance(
      layout: layout.copyFor(name),
      modal: modal,
      openedAt: DateTime.now(),
    );
    _scriptDialogs[key] = instance;
    _scriptDialogNetworks[key] = networkId;
    if (modal) {
      // A modal dialog never blocks the interpreter, but it may not sit on
      // screen forever either: after two minutes it is dismissed.
      _dialogWatchdogs[key] = Timer(const Duration(minutes: 2), () {
        if (_scriptDialogs.containsKey(key)) {
          _scripts.log.add(
            MslLogLevel.warning,
            scriptName,
            'modal dialog "$name" closed after 120s without an answer',
          );
          scriptDialogClose(name);
        }
      });
    }
    _publish();
    _dispatchDialogEvent(name, 'init', null);
    return instance;
  }

  void scriptDialogMutated(MslDialogInstance dialog) => _schedulePublish();

  void scriptDialogClose(String name) {
    final key = name.toLowerCase();
    _dialogWatchdogs.remove(key)?.cancel();
    final instance = _scriptDialogs.remove(key);
    if (instance == null) return;
    _dispatchDialogEvent(instance.name, 'close', null);
    _scriptDialogNetworks.remove(key);
    _publish();
  }

  /// Called by the dialog widget when the person clicks, edits or closes.
  void scriptDialogEvent(String name, String subEvent, {int? id, String? text}) {
    final instance = _scriptDialogs[name.toLowerCase()];
    if (instance == null) return;
    if (id != null) {
      instance.activeId = id;
      final control = instance.control(id);
      if (control != null && text != null) {
        control.value = text;
        if (control.kind == MslControlKind.edit ||
            control.kind == MslControlKind.editMultiline ||
            control.kind == MslControlKind.combo) {
          control.text = text;
        }
        if (control.kind == MslControlKind.check || control.kind == MslControlKind.radio) {
          control.checked = text == '1' || text.toLowerCase() == 'true';
          if (control.kind == MslControlKind.radio && control.checked) {
            for (final other in instance.controls) {
              if (other.kind == MslControlKind.radio) other.checked = false;
            }
            control.checked = true;
          }
        }
        if (control.isList && text.isNotEmpty) {
          final index = control.items.indexOf(text);
          if (index >= 0) control.selected = index;
        }
      }
    }
    _schedulePublish();
    _dispatchDialogEvent(instance.name, subEvent, id);
  }

  void _dispatchDialogEvent(String dialogName, String subEvent, int? id) {
    final networkId = _scriptDialogNetworks[dialogName.toLowerCase()] ??
        _selection?.networkId ??
        (_networks.keys.isEmpty ? null : _networks.keys.first);
    if (networkId == null) return;
    _scripts.runtimeFor(networkId).dispatch(MslEvent(
          name: 'DIALOG',
          nick: dialogName,
          text: subEvent,
          channel: dialogName,
          target: dialogName,
          fields: <String, String>{'id': id == null ? '' : '$id'},
        ));
  }

  /// Dispatches an event the surface raised (a socket firing, a dialog click).
  void dispatchScriptEvent(String networkId, MslEvent event) {
    _scripts.runtimeFor(networkId).dispatch(event);
  }

  bool get scriptSocketsEnabled => _settings.scriptSockets;

  /// Candidates an `on TABCOMPLETE` handler returned, or an empty list.
  List<String> scriptTabCompletions(String networkId, String word, String target) {
    final value = _scripts.runtimeFor(networkId).tabComplete(MslEvent(
          name: 'TABCOMPLETE',
          nick: '',
          text: word,
          channel: target,
          target: target,
        ));
    if (value == null) return const <String>[];
    return MslGuiCommands.parseCompletionList(value);
  }

  void scriptSocketsChanged() => _publish();

  /// Called by each network host so Preferences can list and kill sockets.
  void registerScriptSockets(String networkId, MslSocketManager manager) {
    _scriptSocketManagers[networkId] = manager;
  }

  List<MslSocketInfo> get openScriptSockets => [
        for (final manager in _scriptSocketManagers.values) ...manager.sockets,
      ];

  void closeScriptSocket(String name) {
    for (final manager in _scriptSocketManagers.values) {
      if (manager.info(name) != null) manager.close(name, scriptName: 'preferences');
    }
    _publish();
  }

  void closeAllScriptSockets() {
    for (final manager in _scriptSocketManagers.values) {
      manager.closeAll();
    }
    _publish();
  }

  /// Revokes every per-script grant so the next socket asks again.
  void resetScriptSocketPermissions() {
    for (final manager in _scriptSocketManagers.values) {
      manager.resetPermissions();
    }
  }

  /// Asks the person once per script. Denies on timeout, so a script can never
  /// hold the app hostage waiting for an answer.
  Future<bool> requestScriptSocketPermission({
    required String scriptName,
    required String networkId,
    required String purpose,
  }) async {
    if (_socketAnswer != null) return false;
    final completer = Completer<bool>();
    _socketAnswer = completer;
    _socketPrompt = ScriptSocketPrompt(
      scriptName: scriptName,
      networkId: networkId,
      purpose: purpose,
    );
    _publish();
    final answer = await completer.future.timeout(
      const Duration(seconds: 120),
      onTimeout: () => false,
    );
    _socketPrompt = null;
    _socketAnswer = null;
    _publish();
    return answer;
  }

  void answerScriptSocketPrompt(bool allowed) {
    final completer = _socketAnswer;
    if (completer == null || completer.isCompleted) return;
    completer.complete(allowed);
  }

  static int get randomId => Random().nextInt(1 << 32);
}

final archiveProvider = Provider<ArchiveDatabase>((ref) {
  throw StateError('archiveProvider must be overridden at app start');
});

final secretStoreProvider = Provider<SecretStore>((ref) => KeychainSecretStore());

final appControllerProvider =
    NotifierProvider<AppController, AppSnapshot>(AppController.new);

final selectionProvider = Provider<Selection?>((ref) {
  return ref.watch(appControllerProvider).selection;
});

final scriptServiceProvider = Provider<ScriptService>((ref) {
  return ref.watch(appControllerProvider.notifier).scriptService;
});
