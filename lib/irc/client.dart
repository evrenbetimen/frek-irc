/// The IRC engine: one connection, CAP negotiation, protocol state and a typed
/// event stream. No Flutter imports live in this directory.
library;

import 'dart:async';
import 'dart:math';

import 'capabilities.dart';
import 'events.dart';
import 'irc_message.dart';
import 'isupport.dart';
import 'sasl.dart';
import 'transport.dart';

class IrcClientConfig {
  const IrcClientConfig({
    required this.host,
    required this.nick,
    this.port = 6697,
    this.useTls = true,
    this.allowInvalidCertificate = false,
    this.altNick,
    this.username,
    this.realName,
    this.password,
    this.sasl,
    this.clientCertificatePath,
    this.clientKeyPath,
    this.disconnectOnSaslFailure = false,
    this.requestedCapabilities = kRequestedCapabilities,
    this.registrationTimeout = const Duration(seconds: 30),
    this.pingInterval = const Duration(seconds: 45),
    this.idleTimeout = const Duration(seconds: 150),
    this.autoReconnect = true,
  });

  final String host;
  final int port;
  final bool useTls;
  final bool allowInvalidCertificate;
  final String nick;
  final String? altNick;
  final String? username;
  final String? realName;
  final String? password;
  final SaslCredentials? sasl;
  final String? clientCertificatePath;
  final String? clientKeyPath;
  final bool disconnectOnSaslFailure;
  final List<String> requestedCapabilities;
  final Duration registrationTimeout;
  final Duration pingInterval;
  final Duration idleTimeout;
  final bool autoReconnect;
}

/// Exponential backoff with jitter.
class ReconnectPolicy {
  ReconnectPolicy({
    this.initialDelay = const Duration(seconds: 1),
    this.maxDelay = const Duration(seconds: 60),
    this.jitter = 0.2,
    Random? random,
  }) : _random = random ?? Random();

  final Duration initialDelay;
  final Duration maxDelay;
  final double jitter;
  final Random _random;

  Duration delayFor(int attempt) {
    if (attempt <= 1) return initialDelay;
    final exponent = min(attempt - 1, 10);
    final raw = initialDelay.inMilliseconds * (1 << exponent);
    final capped = min(raw, maxDelay.inMilliseconds);
    final wobble = (capped * jitter * (_random.nextDouble() * 2 - 1)).round();
    return Duration(milliseconds: max(0, capped + wobble));
  }
}

/// Mutable per-channel state tracked by the engine.
class IrcChannelState {
  IrcChannelState(this.name);

  final String name;
  String topic = '';
  String? topicSetBy;
  final Map<String, IrcMember> members = <String, IrcMember>{};
  bool joined = false;

  List<IrcMember> sortedMembers(PrefixSpec prefixes) {
    final list = members.values.toList();
    list.sort((a, b) {
      final byPrefix = prefixes.compare(
        prefixes.symbolForModes(a.modes) + a.nick,
        prefixes.symbolForModes(b.modes) + b.nick,
      );
      return byPrefix;
    });
    return list;
  }
}

class _BatchInfo {
  _BatchInfo({
    required this.id,
    required this.type,
    required this.params,
    this.parentId,
  });

  final String id;
  final String type;
  final List<String> params;
  final String? parentId;
}

class IrcClient {
  IrcClient({
    required this.config,
    IrcTransportFactory? transportFactory,
    ReconnectPolicy? reconnectPolicy,
  })  : _transportFactory = transportFactory ?? SocketTransport.new,
        reconnectPolicy = reconnectPolicy ?? ReconnectPolicy();

  final IrcClientConfig config;
  final IrcTransportFactory _transportFactory;
  final ReconnectPolicy reconnectPolicy;

  final StreamController<IrcEvent> _events = StreamController<IrcEvent>.broadcast();
  Stream<IrcEvent> get events => _events.stream;

  final Isupport isupport = Isupport();
  final Map<String, IrcChannelState> _channels = <String, IrcChannelState>{};
  final Map<String, _BatchInfo> _batches = <String, _BatchInfo>{};

  IrcTransport? _transport;
  StreamSubscription<String>? _lineSub;
  CapNegotiator? _caps;

  ConnectionPhase _phase = ConnectionPhase.idle;
  ConnectionPhase get phase => _phase;

  String _nick = '';
  String get nick => _nick.isEmpty ? config.nick : _nick;

  String _serverName = '';
  String get serverName => _serverName;

  Set<String> get enabledCapabilities => _caps?.enabled ?? const <String>{};
  Set<String> get availableCapabilities => _caps?.available ?? const <String>{};
  bool hasCapability(String capability) => enabledCapabilities.contains(capability);

  bool _wantConnection = false;
  bool _connecting = false;
  bool _reconnectScheduled = false;
  int _attempt = 0;
  int _nickAttempt = 0;
  DateTime _lastInbound = DateTime.now();
  Timer? _registrationTimer;
  Timer? _heartbeatTimer;
  Timer? _reconnectTimer;

  List<IrcChannelState> get channels => _channels.values.toList(growable: false);

  IrcChannelState? channel(String name) => _channels[isupport.fold(name)];

  /// Connects, or reconnects, to the configured endpoint.
  Future<void> connect() async {
    if (_connecting || _phase == ConnectionPhase.connected) return;
    _wantConnection = true;
    _connecting = true;
    _reconnectScheduled = false;
    _batches.clear();
    isupport.tokens.clear();
    _setPhase(ConnectionPhase.connecting);

    final transport = _transportFactory();
    _transport = transport;
    _lineSub = transport.lines.listen(
      _onLine,
      onError: (Object error, StackTrace _) => _handleDisconnect('$error'),
      onDone: () => _handleDisconnect('connection closed'),
    );

    try {
      await transport.connect(
        IrcEndpoint(
          host: config.host,
          port: config.port,
          useTls: config.useTls,
          allowInvalidCertificate: config.allowInvalidCertificate,
          clientCertificatePath: config.clientCertificatePath,
          clientKeyPath: config.clientKeyPath,
        ),
      );
    } catch (error) {
      _connecting = false;
      _handleDisconnect('$error');
      return;
    }
    _connecting = false;
    _lastInbound = DateTime.now();
    _nick = config.nick;
    _nickAttempt = 0;
    _caps = CapNegotiator(
      wanted: config.requestedCapabilities,
      credentials: config.sasl,
      disconnectOnSaslFailure: config.disconnectOnSaslFailure,
    );

    final password = config.password;
    if (password != null && password.isNotEmpty) {
      _write('PASS $password');
    }
    for (final line in _caps!.begin()) {
      _write(line);
    }
    _write('NICK $_nick');
    _write('USER ${config.username ?? _nick} 0 * :${config.realName ?? _nick}');
    _setPhase(ConnectionPhase.registering);
    _registrationTimer = Timer(config.registrationTimeout, () {
      if (_phase != ConnectionPhase.connected) {
        _handleDisconnect('registration timed out');
      }
    });
  }

  /// Closes the connection and stops reconnecting.
  Future<void> disconnect({String message = 'Frek IRC'}) async {
    _wantConnection = false;
    _reconnectScheduled = false;
    _stopTimers();
    if (_transport != null && _transport!.isOpen) {
      _write('QUIT :$message');
    }
    await _teardown();
    _channels.clear();
    _setPhase(ConnectionPhase.disconnected, detail: message);
  }

  Future<void> dispose() async {
    _wantConnection = false;
    _stopTimers();
    await _teardown();
    await _events.close();
  }

  // ---------------------------------------------------------------------------
  // Outbound commands
  // ---------------------------------------------------------------------------

  void raw(String line) => _write(line);

  void join(String channel, {String? key}) {
    _write(key == null || key.isEmpty ? 'JOIN $channel' : 'JOIN $channel $key');
  }

  void part(String channel, {String reason = 'Leaving'}) {
    _write('PART $channel${reason.isEmpty ? '' : ' :$reason'}');
  }

  void privmsg(String target, String text, {String? replyTo}) {
    _sendChat('PRIVMSG', target, text, replyTo: replyTo);
  }

  void notice(String target, String text) => _sendChat('NOTICE', target, text);

  void action(String target, String text) {
    for (final line in _splitOutbound(text)) {
      _write('PRIVMSG $target :\x01ACTION $line\x01');
    }
  }

  void setNick(String newNick) => _write('NICK $newNick');

  void setTopic(String channel, String topic) => _write('TOPIC $channel :$topic');

  void setMode(String target, String modes) => _write('MODE $target $modes');

  void kick(String channel, String target, {String reason = ''}) {
    _write('KICK $channel $target${reason.isEmpty ? '' : ' :$reason'}');
  }

  void invite(String channel, String target) => _write('INVITE $target $channel');

  void away([String? message]) {
    if (message == null || message.isEmpty) {
      _write('AWAY');
    } else {
      _write('AWAY :$message');
    }
  }

  void whois(String target) => _write('WHOIS $target');

  void who(String channel) => _write('WHO $channel');

  void quit([String reason = 'Leaving']) {
    _wantConnection = false;
    _write('QUIT :$reason');
  }

  void setName(String realName) {
    if (hasCapability(CapNames.setname)) {
      _write('SETNAME :$realName');
    } else {
      _write('SETNAME $realName');
    }
  }

  void monitorAdd(Iterable<String> nicks) {
    final list = nicks.where((n) => n.isNotEmpty).toList();
    if (list.isEmpty) return;
    _write('MONITOR + ${list.join(',')}');
  }

  void monitorRemove(Iterable<String> nicks) {
    final list = nicks.where((n) => n.isNotEmpty).toList();
    if (list.isEmpty) return;
    _write('MONITOR - ${list.join(',')}');
  }

  void typing(String target, bool active) {
    if (!hasCapability(CapNames.typing)) return;
    _write('@+typing=${active ? 'active' : 'done'} TAGMSG $target');
  }

  void react(String target, String msgid, String reaction) {
    if (!hasCapability(CapNames.react)) return;
    _write('@+draft/react=${_escapeTag(reaction)};+draft/reply=$msgid TAGMSG $target');
  }

  void sendReadMarker(String target, DateTime at) {
    if (!hasCapability(CapNames.readMarker)) return;
    _write('MARKREAD $target timestamp=${at.toUtc().toIso8601String()}');
  }

  void _sendChat(String command, String target, String text, {String? replyTo}) {
    final tags = replyTo == null || !hasCapability(CapNames.reply)
        ? ''
        : '@+draft/reply=$replyTo ';
    for (final line in _splitOutbound(text)) {
      _write('$tags$command $target :$line');
    }
  }

  Iterable<String> _splitOutbound(String text) {
    final lines = text.split('\n').map((line) => line.replaceAll('\r', ''));
    final result = <String>[];
    for (var line in lines) {
      if (line.length > 400) line = line.substring(0, 400);
      if (line.isNotEmpty || lines.length == 1) result.add(line);
    }
    return result;
  }

  static String _escapeTag(String value) =>
      value.replaceAll(r'\', r'\\').replaceAll(';', r'\:').replaceAll(' ', r'\s');

  void _write(String line) {
    final safe = line.length > 500 ? line.substring(0, 500) : line;
    _emit(RawEvent(safe, outgoing: true));
    _transport?.send(safe.replaceAll('\r', '').replaceAll('\n', ''));
  }

  // ---------------------------------------------------------------------------
  // Inbound dispatch
  // ---------------------------------------------------------------------------

  void _onLine(String line) {
    _lastInbound = DateTime.now();
    _emit(RawEvent(line, outgoing: false));
    final message = IrcMessage.tryParse(line);
    if (message == null) return;
    _dispatch(message);
  }

  void _dispatch(IrcMessage message) {
    switch (message.command) {
      case 'PING':
        _write('PONG :${message.params.isEmpty ? 'frek' : message.params.last}');
        return;
      case 'CAP':
        _handleCap(message);
        return;
      case 'AUTHENTICATE':
        _handleAuthenticate(message);
        return;
      case 'BATCH':
        _handleBatch(message);
        return;
      case 'ERROR':
        _emit(ServerNoticeEvent('Server error: ${message.trailing}', numeric: 0));
        _handleDisconnect('server closed the link: ${message.trailing}');
        return;
    }

    final numeric = message.numeric;
    if (numeric != null) {
      _handleNumeric(numeric, message);
      return;
    }

    switch (message.command) {
      case 'PRIVMSG':
        _handleChat(message, ChatKind.message);
      case 'NOTICE':
        _handleNotice(message);
      case 'JOIN':
        _handleJoin(message);
      case 'PART':
        _handlePart(message);
      case 'QUIT':
        _handleQuit(message);
      case 'KICK':
        _handleKick(message);
      case 'NICK':
        _handleNick(message);
      case 'MODE':
        _handleMode(message);
      case 'TOPIC':
        _handleTopic(message);
      case 'AWAY':
        _handleAway(message);
      case 'TAGMSG':
        _handleTagMsg(message);
      case 'SETNAME':
        _handleSetname(message);
      case 'ACCOUNT':
        _handleAccount(message);
      case 'FAIL':
      case 'WARN':
      case 'NOTE':
        _emit(ServerNoticeEvent(
          message.params.isEmpty ? message.command : message.params.join(' '),
        ));
      default:
        _emit(ServerNoticeEvent('Unhandled ${message.command}: ${message.toLine()}'));
    }
  }

  // ---------------------------------------------------------------------------
  // CAP and SASL
  // ---------------------------------------------------------------------------

  void _handleCap(IrcMessage message) {
    final negotiator = _caps;
    if (negotiator == null) return;
    final result = negotiator.handleCap(message.params);
    if (result.rejected.isNotEmpty && negotiator.saslFailure == null) {
      _emit(ServerNoticeEvent(
        'Server declined capabilities: ${result.rejected.join(' ')}',
      ));
    }
    _applyCapResult(result);
  }

  void _handleAuthenticate(IrcMessage message) {
    final negotiator = _caps;
    if (negotiator == null) return;
    _applyCapResult(negotiator.handleAuthenticate(message.param(0)));
  }

  void _applyCapResult(CapResult result) {
    for (final line in result.lines) {
      _write(line);
    }
    for (final warning in result.warnings) {
      _emit(ServerNoticeEvent(warning));
    }
    if (result.enabledNow.isNotEmpty) {
      _emit(CapabilitiesEvent(
        available: availableCapabilities,
        enabled: enabledCapabilities,
      ));
    }
    if (result.saslStarted) {
      _setPhase(ConnectionPhase.authenticating);
    }
    if (result.saslSucceeded) {
      _emit(const SaslEvent(SaslOutcome.success));
    }
    final failure = result.saslFailure;
    if (failure != null) {
      _emit(SaslEvent(SaslOutcome.failed, detail: failure));
      if (config.disconnectOnSaslFailure) {
        unawaited(disconnect(message: 'SASL failed'));
      }
    }
    if (result.completed && _phase == ConnectionPhase.registering) {
      _setPhase(ConnectionPhase.registering);
    }
  }

  // ---------------------------------------------------------------------------
  // Numerics
  // ---------------------------------------------------------------------------

  void _handleNumeric(int numeric, IrcMessage message) {
    switch (numeric) {
      case 1:
        _onWelcome(message);
      case 5:
        isupport.absorb(_isupportTokens(message));
        _emit(IsupportEvent(Map<String, String?>.of(isupport.tokens)));
      case 2:
      case 3:
      case 4:
      case 371:
      case 372:
      case 375:
      case 376:
      case 377:
        final text = message.params.length > 1 ? message.params.last : '';
        if (text.isNotEmpty) {
          _emit(ServerNoticeEvent(text, numeric: numeric));
        }
      case 10:
      case 20:
        _emit(ServerNoticeEvent(message.params.join(' '), numeric: numeric));
      case 301:
        final nick = message.param(1);
        final awayMessage = message.param(2);
        _emit(ServerNoticeEvent('$nick is away: $awayMessage', numeric: numeric));
      case 324:
        final channel = message.param(1);
        final modes = message.param(2);
        final args = message.params.length > 3 ? message.params.sublist(3) : const <String>[];
        final changes = _parseModeChanges(modes, args, channel: true);
        _emit(ModeEvent(
          target: channel,
          by: _serverName,
          changes: changes,
          time: DateTime.now().toUtc(),
        ));
      case 331:
        final channel = message.param(1);
        _channel(channel).topic = '';
        _emit(TopicEvent(
          channel: channel,
          topic: '',
          time: DateTime.now().toUtc(),
          isInitial: true,
        ));
      case 332:
        final channel = message.param(1);
        final topic = message.param(2);
        final state = _channel(channel)..topic = topic;
        _emit(TopicEvent(
          channel: channel,
          topic: topic,
          time: DateTime.now().toUtc(),
          by: state.topicSetBy,
          isInitial: true,
        ));
      case 333:
        final channel = message.param(1);
        final state = _channel(channel);
        state.topicSetBy = message.param(2);
        _emit(TopicEvent(
          channel: channel,
          topic: state.topic,
          time: DateTime.now().toUtc(),
          by: state.topicSetBy,
          isInitial: true,
        ));
      case 352:
        _handleWhoReply(message);
      case 353:
        _handleNames(message);
      case 366:
        final channel = message.param(1);
        _emit(MembersEvent(
          channel: channel,
          members: _sortedMembers(channel),
        ));
      case 305:
        _emit(const AwayEvent(nick: '', away: false));
      case 306:
        _emit(const AwayEvent(nick: '', away: true));
      case 311:
        _emit(ServerNoticeEvent(
          '${message.param(1)} is ${message.param(2)}@${message.param(3)} (${message.param(5)})',
          numeric: numeric,
        ));
      case 312:
        _emit(ServerNoticeEvent(
          '${message.param(1)} is connected via ${message.param(2)}',
          numeric: numeric,
        ));
      case 313:
        _emit(ServerNoticeEvent('${message.param(1)} is an IRC operator', numeric: numeric));
      case 317:
        _emit(ServerNoticeEvent(
          '${message.param(1)} idle for ${message.param(2)}s',
          numeric: numeric,
        ));
      case 319:
        _emit(ServerNoticeEvent(
          '${message.param(1)} on ${message.param(2)}',
          numeric: numeric,
        ));
      case 330:
        _emit(ServerNoticeEvent(
          '${message.param(1)} logged in as ${message.param(2)}',
          numeric: numeric,
        ));
      case 671:
        _emit(ServerNoticeEvent('${message.param(1)} is using a secure connection', numeric: numeric));
      case 433:
      case 432:
      case 436:
        _handleNickInUse(message);
      case 900:
      case 902:
      case 903:
      case 904:
      case 905:
      case 906:
      case 907:
        final account =
            numeric == 900 && message.params.length > 2 ? message.params[2] : null;
        _applyCapResult(
          _caps?.handleNumeric(numeric, message.trailing, account: account) ??
              const CapResult(),
        );
      case 730:
        _emit(ServerNoticeEvent('${message.param(1)} is online', numeric: numeric));
      case 731:
        _emit(ServerNoticeEvent('${message.param(1)} is offline', numeric: numeric));
      case 421:
        if (message.param(1).toUpperCase() == 'CAP') {
          _applyCapResult(_caps?.handleCapUnsupported() ?? const CapResult());
        } else {
          _emit(ServerNoticeEvent('Unknown command: ${message.param(1)}', numeric: numeric));
        }
      case 400:
      case 401:
      case 402:
      case 403:
      case 404:
      case 405:
      case 407:
      case 409:
      case 411:
      case 412:
      case 431:
      case 442:
      case 443:
      case 451:
      case 461:
      case 462:
      case 464:
      case 465:
      case 471:
      case 473:
      case 474:
      case 475:
      case 476:
      case 477:
      case 481:
      case 482:
      case 502:
        _emit(ServerNoticeEvent(
          message.params.length > 1 ? message.params.sublist(1).join(' ') : message.trailing,
          numeric: numeric,
        ));
      default:
        if (message.params.isNotEmpty) {
          _emit(ServerNoticeEvent(
            message.params.length > 1 ? message.params.sublist(1).join(' ') : message.trailing,
            numeric: numeric,
          ));
        }
    }
  }

  List<String> _isupportTokens(IrcMessage message) {
    if (message.params.length <= 2) return const [];
    return message.params.sublist(1, message.params.length - 1);
  }

  void _onWelcome(IrcMessage message) {
    _registrationTimer?.cancel();
    _registrationTimer = null;
    _nick = message.params.isEmpty ? config.nick : message.params[0];
    _serverName = message.prefixNick;
    _attempt = 0;
    _setPhase(ConnectionPhase.connected);
    _startHeartbeat();
    _emit(LoggedInEvent(
      nick: _nick,
      serverName: _serverName,
      networkName: isupport.network,
      isupport: Map<String, String?>.of(isupport.tokens),
      enabledCapabilities: enabledCapabilities,
    ));
    _emit(CapabilitiesEvent(available: availableCapabilities, enabled: enabledCapabilities));
  }

  void _handleNickInUse(IrcMessage message) {
    final requested = message.param(1);
    if (requested.isNotEmpty && isupport.fold(requested) != isupport.fold(_nick)) {
      return;
    }
    final candidates = <String>[
      if (_nickAttempt == 0 && (config.altNick ?? '').isNotEmpty) config.altNick!,
      for (var i = 1; i <= 4; i++) '${config.altNick ?? config.nick}${'_' * i}',
    ];
    if (_nickAttempt >= candidates.length) {
      _emit(ServerNoticeEvent('Every fallback nick is taken; giving up', numeric: 433));
      unawaited(disconnect(message: 'nick unavailable'));
      return;
    }
    final next = candidates[_nickAttempt];
    _nickAttempt++;
    _nick = next;
    _write('NICK $next');
  }

  // ---------------------------------------------------------------------------
  // Channel membership
  // ---------------------------------------------------------------------------

  IrcChannelState _channel(String name) =>
      _channels.putIfAbsent(isupport.fold(name), () => IrcChannelState(name));

  List<IrcMember> _sortedMembers(String channel) {
    final state = _channels[isupport.fold(channel)];
    if (state == null) return const [];
    return state.sortedMembers(isupport.prefixes);
  }

  void _emitMembers(String channel, {bool complete = true}) {
    _emit(MembersEvent(channel: channel, members: _sortedMembers(channel), complete: complete));
  }

  void _handleNames(IrcMessage message) {
    final channel = message.param(2);
    final names = message.param(3);
    if (channel.isEmpty || names.isEmpty) return;
    final state = _channel(channel);
    final prefixes = isupport.prefixes;
    for (final token in names.split(' ')) {
      if (token.isEmpty) continue;
      final modes = prefixes.modesOf(token);
      final nick = prefixes.stripPrefixes(token);
      if (nick.isEmpty) continue;
      final key = isupport.fold(nick);
      final existing = state.members[key];
      state.members[key] = (existing ?? IrcMember(nick: nick)).copyWith(
        nick: nick,
        modes: modes,
      );
    }
    _emitMembers(channel, complete: false);
  }

  void _handleWhoReply(IrcMessage message) {
    final channel = message.param(1);
    final nick = message.param(5);
    final flags = message.param(6);
    if (channel.isEmpty || nick.isEmpty) return;
    final state = _channel(channel);
    final key = isupport.fold(nick);
    final member = state.members[key] ?? IrcMember(nick: nick);
    final modes = <String>{...member.modes};
    if (flags.contains('*')) modes.add('o');
    if (flags.contains('@')) modes.add('o');
    if (flags.contains('+')) modes.add('v');
    state.members[key] = member.copyWith(
      nick: nick,
      modes: modes,
      away: flags.startsWith('G'),
    );
    _emitMembers(channel, complete: false);
  }

  void _handleJoin(IrcMessage message) {
    final channel = message.param(0);
    final nick = message.prefixNick;
    if (channel.isEmpty || nick.isEmpty) return;
    final self = _isSelf(nick);
    final account = message.tag('account');
    final realName = message.params.length > 1 ? message.param(1) : null;
    final state = _channel(channel);
    state.members[isupport.fold(nick)] = IrcMember(
      nick: nick,
      account: account,
      realName: realName,
    );
    if (self) {
      state.joined = true;
      _nick = nick;
    }
    _emit(JoinEvent(
      channel: channel,
      nick: nick,
      time: _timeOf(message),
      account: account,
      realName: realName,
      isSelf: self,
    ));
    _emitMembers(channel);
  }

  void _handlePart(IrcMessage message) {
    final channel = message.param(0);
    final nick = message.prefixNick;
    if (channel.isEmpty || nick.isEmpty) return;
    final self = _isSelf(nick);
    final state = _channels[isupport.fold(channel)];
    state?.members.remove(isupport.fold(nick));
    if (self && state != null) state.joined = false;
    _emit(PartEvent(
      channel: channel,
      nick: nick,
      reason: message.params.length > 1 ? message.param(1) : '',
      time: _timeOf(message),
      isSelf: self,
    ));
    _emitMembers(channel);
  }

  void _handleQuit(IrcMessage message) {
    final nick = message.prefixNick;
    if (nick.isEmpty) return;
    final self = _isSelf(nick);
    final reason = message.params.isEmpty ? '' : message.trailing;
    for (final state in _channels.values) {
      if (state.members.remove(isupport.fold(nick)) != null) {
        _emitMembers(state.name, complete: false);
      }
    }
    _emit(QuitEvent(nick: nick, reason: reason, time: _timeOf(message), isSelf: self));
  }

  void _handleKick(IrcMessage message) {
    final channel = message.param(0);
    final target = message.param(1);
    if (channel.isEmpty || target.isEmpty) return;
    final self = _isSelf(target);
    final state = _channels[isupport.fold(channel)];
    state?.members.remove(isupport.fold(target));
    if (self && state != null) state.joined = false;
    _emit(KickEvent(
      channel: channel,
      nick: target,
      by: message.prefixNick,
      reason: message.params.length > 2 ? message.param(2) : '',
      time: _timeOf(message),
      isSelf: self,
    ));
    _emitMembers(channel);
  }

  void _handleNick(IrcMessage message) {
    final newNick = message.param(0);
    final oldNick = message.prefixNick;
    if (newNick.isEmpty || oldNick.isEmpty) return;
    final self = _isSelf(oldNick);
    for (final state in _channels.values) {
      final key = isupport.fold(oldNick);
      final member = state.members.remove(key);
      if (member != null) {
        state.members[isupport.fold(newNick)] = member.copyWith(nick: newNick);
        _emitMembers(state.name, complete: false);
      }
    }
    if (self) _nick = newNick;
    _emit(NickChangeEvent(
      oldNick: oldNick,
      newNick: newNick,
      time: _timeOf(message),
      isSelf: self,
    ));
  }

  void _handleMode(IrcMessage message) {
    final target = message.param(0);
    if (target.isEmpty) return;
    final by = message.prefixNick;
    final modeString = message.param(1);
    final args = message.params.length > 2 ? message.params.sublist(2) : const <String>[];
    final isChannel = isupport.isChannel(target);
    final changes = _parseModeChanges(modeString, args, channel: isChannel);

    final state = isChannel ? _channels[isupport.fold(target)] : null;
    if (state != null) {
      final prefixes = isupport.prefixes;
      for (final change in changes) {
        final argument = change.argument;
        if (argument == null) continue;
        final mode = change.mode;
        if (!prefixes.modes.contains(mode)) continue;
        final key = isupport.fold(argument);
        final member = state.members[key];
        if (member == null) continue;
        final modes = <String>{...member.modes};
        if (change.adding) {
          modes.add(mode);
        } else {
          modes.remove(mode);
        }
        state.members[key] = member.copyWith(modes: modes);
      }
      _emitMembers(target, complete: false);
    }
    _emit(ModeEvent(
      target: target,
      by: by,
      changes: changes,
      time: _timeOf(message),
    ));
  }

  List<ModeChange> _parseModeChanges(
    String modeString,
    List<String> args, {
    required bool channel,
  }) {
    final changes = <ModeChange>[];
    final groups = (isupport['CHANMODES'] ?? 'b,e,I,k,l,imnpst').split(',');
    final typeA = (groups.isNotEmpty ? groups[0] : 'b,e,I').split('').toSet();
    final typeB = (groups.length > 1 ? groups[1] : 'k').split('').toSet();
    final typeC = (groups.length > 2 ? groups[2] : 'l').split('').toSet();
    final prefixModes = isupport.prefixes.modes.toSet();
    var adding = true;
    var argIndex = 0;
    for (var i = 0; i < modeString.length; i++) {
      final char = modeString[i];
      if (char == '+') {
        adding = true;
        continue;
      }
      if (char == '-') {
        adding = false;
        continue;
      }
      final needsArg = channel &&
          (prefixModes.contains(char) ||
              typeA.contains(char) ||
              (adding ? typeB.contains(char) : typeC.contains(char)));
      String? argument;
      if (needsArg && argIndex < args.length) {
        argument = args[argIndex++];
      }
      changes.add(ModeChange(mode: char, adding: adding, argument: argument));
    }
    return changes;
  }

  void _handleTopic(IrcMessage message) {
    final channel = message.param(0);
    if (channel.isEmpty) return;
    final topic = message.params.length > 1 ? message.param(1) : '';
    final state = _channel(channel)..topic = topic;
    state.topicSetBy = message.prefixNick;
    _emit(TopicEvent(
      channel: channel,
      topic: topic,
      by: message.prefixNick,
      time: _timeOf(message),
    ));
  }

  void _handleAway(IrcMessage message) {
    final nick = message.prefixNick;
    if (nick.isEmpty) return;
    final away = message.params.isNotEmpty && message.trailing.isNotEmpty;
    _applyAway(nick, away, message.trailing);
  }

  void _applyAway(String nick, bool away, String reason) {
    for (final state in _channels.values) {
      final key = isupport.fold(nick);
      final member = state.members[key];
      if (member != null && member.away != away) {
        state.members[key] = member.copyWith(away: away);
        _emitMembers(state.name, complete: false);
      }
    }
    _emit(AwayEvent(nick: nick, away: away, message: reason));
  }

  void _handleTagMsg(IrcMessage message) {
    final target = message.param(0);
    final nick = message.prefixNick;
    if (target.isEmpty) return;
    final typing = message.tag('+typing');
    if (typing != null) {
      _emit(TypingEvent(
        target: _isSelf(nick) ? target : nick,
        nick: nick,
        state: typing,
      ));
      return;
    }
    final reaction = message.tag('+draft/react');
    if (reaction != null) {
      _emit(ReactionEvent(
        target: target,
        nick: nick,
        msgid: message.tag('+draft/reply') ?? '',
        reaction: reaction,
        removed: message.hasTag('-draft/react') || reaction.isEmpty,
      ));
      return;
    }
    _emit(TagMessageEvent(target: target, nick: nick, tags: message.tags));
  }

  void _handleSetname(IrcMessage message) {
    final nick = message.prefixNick;
    final realName = message.trailing;
    if (nick.isEmpty) return;
    for (final state in _channels.values) {
      final key = isupport.fold(nick);
      final member = state.members[key];
      if (member != null) {
        state.members[key] = member.copyWith(realName: realName);
        _emitMembers(state.name, complete: false);
      }
    }
  }

  void _handleAccount(IrcMessage message) {
    final nick = message.prefixNick;
    final account = message.param(0);
    if (nick.isEmpty) return;
    for (final state in _channels.values) {
      final key = isupport.fold(nick);
      final member = state.members[key];
      if (member != null) {
        state.members[key] = member.copyWith(account: account);
        _emitMembers(state.name, complete: false);
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Chat
  // ---------------------------------------------------------------------------

  void _handleNotice(IrcMessage message) {
    final target = message.param(0);
    final text = message.params.length > 1 ? message.param(1) : message.trailing;
    final nick = message.prefixNick;
    if (nick.isEmpty || target == '*' || target == 'AUTH' || _isServerPrefix(message)) {
      _emit(ServerNoticeEvent(text));
      return;
    }
    if (text.startsWith('\x01') && text.endsWith('\x01') && text.length >= 2) {
      final inner = text.substring(1, text.length - 1);
      final space = inner.indexOf(' ');
      final verb = (space < 0 ? inner : inner.substring(0, space)).toUpperCase();
      if (verb == 'VERSION' || verb == 'PING' || verb == 'TIME' || verb == 'CLIENTINFO') {
        _emit(ServerNoticeEvent('CTCP $verb from $nick'));
        return;
      }
    }
    _emit(ChatEvent(
      target: _dmTarget(nick, target),
      nick: nick,
      text: text,
      time: _timeOf(message),
      kind: ChatKind.notice,
      msgid: message.tag('msgid'),
      account: message.tag('account'),
      isSelf: _isSelf(nick),
      tags: message.tags,
    ));
  }

  /// Server notices arrive from a bare hostname (`:irc.libera.chat NOTICE`),
  /// with no user or host part of their own.
  bool _isServerPrefix(IrcMessage message) {
    if (message.prefixUser != null) return false;
    final nick = message.prefixNick;
    return nick == _serverName || nick.contains('.') || nick.contains(':');
  }

  void _handleChat(IrcMessage message, ChatKind kind) {
    final target = message.param(0);
    final rawText = message.params.length > 1 ? message.param(1) : '';
    final nick = message.prefixNick;
    if (target.isEmpty || nick.isEmpty) return;

    if (rawText.startsWith('\x01') && rawText.endsWith('\x01') && rawText.length >= 2) {
      final inner = rawText.substring(1, rawText.length - 1);
      final space = inner.indexOf(' ');
      final verb = (space < 0 ? inner : inner.substring(0, space)).toUpperCase();
      final rest = space < 0 ? '' : inner.substring(space + 1);
      if (verb == 'ACTION') {
        _emit(ChatEvent(
          target: _dmTarget(nick, target),
          nick: nick,
          text: rest,
          time: _timeOf(message),
          kind: ChatKind.action,
          msgid: message.tag('msgid'),
          account: message.tag('account'),
          isHistory: _isHistory(message),
          isSelf: _isSelf(nick),
          tags: message.tags,
        ));
        return;
      }
      _handleCtcp(nick, target, verb, rest);
      return;
    }

    _emit(ChatEvent(
      target: _dmTarget(nick, target),
      nick: nick,
      text: rawText,
      time: _timeOf(message),
      kind: kind,
      msgid: message.tag('msgid'),
      replyTo: message.tag('+draft/reply') ?? message.tag('+reply'),
      account: message.tag('account'),
      isHistory: _isHistory(message),
      isSelf: _isSelf(nick),
      tags: message.tags,
    ));
  }

  void _handleCtcp(String nick, String target, String verb, String rest) {
    switch (verb) {
      case 'VERSION':
        notice(nick, '\x01VERSION frek 0.1 IRCv3\x01');
      case 'PING':
        notice(nick, '\x01PING $rest\x01');
      case 'TIME':
        notice(nick, '\x01TIME ${DateTime.now().toUtc().toIso8601String()}\x01');
      case 'CLIENTINFO':
        notice(nick, '\x01CLIENTINFO ACTION VERSION PING TIME\x01');
      default:
        _emit(CtcpEvent(nick: nick, target: target, verb: verb, argument: rest));
        if (verb != 'DCC') {
          _emit(ServerNoticeEvent('CTCP $verb from $nick${rest.isEmpty ? '' : ': $rest'}'));
        }
    }
  }

  String _dmTarget(String nick, String target) {
    if (isupport.isChannel(target)) return target;
    return _isSelf(nick) ? target : nick;
  }

  bool _isSelf(String nick) => isupport.fold(nick) == isupport.fold(this.nick);

  DateTime _timeOf(IrcMessage message) => message.serverTime ?? DateTime.now().toUtc();

  _BatchInfo? _activeBatch(IrcMessage message) {
    final id = message.tag('batch');
    if (id == null) return null;
    return _batches[id];
  }

  bool _isHistory(IrcMessage message) {
    var batch = _activeBatch(message);
    var guard = 0;
    while (batch != null && guard++ < 8) {
      if (batch.type == 'chathistory' || batch.type == 'history') return true;
      final parent = batch.parentId;
      batch = parent == null ? null : _batches[parent];
    }
    return false;
  }

  void _handleBatch(IrcMessage message) {
    final token = message.param(0);
    if (token.length < 2) return;
    final reference = token.substring(1);
    if (token.startsWith('+')) {
      _batches[reference] = _BatchInfo(
        id: reference,
        type: message.param(1).toLowerCase(),
        params: message.params.length > 2 ? message.params.sublist(2) : const [],
        parentId: message.tag('batch'),
      );
    } else if (token.startsWith('-')) {
      _batches.remove(reference);
    }
  }

  // ---------------------------------------------------------------------------
  // Connection lifecycle
  // ---------------------------------------------------------------------------

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(config.pingInterval, (_) {
      final idle = DateTime.now().difference(_lastInbound);
      if (idle > config.idleTimeout) {
        _handleDisconnect('no data for ${idle.inSeconds}s');
        return;
      }
      _write('PING :frek-${DateTime.now().millisecondsSinceEpoch ~/ 1000}');
    });
  }

  void _handleDisconnect(String reason) {
    final wasLive = _phase == ConnectionPhase.connected ||
        _phase == ConnectionPhase.registering ||
        _phase == ConnectionPhase.authenticating ||
        _phase == ConnectionPhase.connecting;
    _stopTimers();
    unawaited(_teardown());
    if (!_wantConnection) {
      if (wasLive) _setPhase(ConnectionPhase.disconnected, detail: reason);
      return;
    }
    if (!config.autoReconnect) {
      _wantConnection = false;
      _setPhase(ConnectionPhase.disconnected, detail: reason);
      return;
    }
    if (_reconnectScheduled) return;
    _reconnectScheduled = true;
    _attempt++;
    final delay = reconnectPolicy.delayFor(_attempt);
    _setPhase(ConnectionPhase.reconnecting, detail: reason, retryIn: delay);
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      connect();
    });
  }

  void _stopTimers() {
    _registrationTimer?.cancel();
    _registrationTimer = null;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  Future<void> _teardown() async {
    final sub = _lineSub;
    _lineSub = null;
    if (sub != null) {
      await sub.cancel();
    }
    final transport = _transport;
    _transport = null;
    if (transport != null) {
      await transport.close();
    }
  }

  void _setPhase(ConnectionPhase phase, {String? detail, Duration? retryIn}) {
    _phase = phase;
    _emit(PhaseEvent(phase, detail: detail, retryIn: retryIn));
  }

  void _emit(IrcEvent event) {
    if (_events.isClosed) return;
    _events.add(event);
  }
}
