/// DCC transfer models shared by the engine and the transfers panel.
library;

enum DccDirection { send, receive }

enum DccState {
  offering,
  connecting,
  transferring,
  completed,
  failed,
  cancelled,
}

class DccOffer {
  const DccOffer({
    required this.nick,
    required this.fileName,
    required this.address,
    required this.port,
    required this.size,
    this.token = '',
  });

  final String nick;
  final String fileName;

  /// Dotted IPv4 address of the sender, or an empty string for reverse DCC.
  final String address;
  final int port;
  final int size;
  final String token;

  /// `DCC SEND file ip 0 size token` reverses the connection.
  bool get reverse => port == 0;

  /// Resume/accept lines address the offer by file name and the port we know.
  String get resumeKey => '$fileName|${port == 0 ? token : port}';
}

class DccTransfer {
  DccTransfer({
    required this.id,
    required this.direction,
    required this.peer,
    required this.fileName,
    required this.path,
    required this.size,
    this.state = DccState.offering,
    this.transferred = 0,
    this.startedAt,
    this.error,
    this.resumedFrom = 0,
  });

  final String id;
  final DccDirection direction;

  /// The other side's nick.
  final String peer;

  /// Sanitised name shown in the panel and used on disk.
  final String fileName;
  final String path;
  final int size;

  DccState state;
  int transferred;
  DateTime? startedAt;
  String? error;

  /// Bytes that were already on disk when a resume started.
  int resumedFrom;

  double get progress => size <= 0 ? 0 : (transferred / size).clamp(0.0, 1.0);

  bool get isActive =>
      state == DccState.offering || state == DccState.connecting || state == DccState.transferring;

  Duration? get eta {
    final rate = speed;
    if (rate <= 0 || !isActive) return null;
    final remaining = size - transferred;
    if (remaining <= 0) return Duration.zero;
    return Duration(seconds: (remaining / rate).ceil());
  }

  /// Bytes per second over the life of the transfer.
  double get speed {
    final start = startedAt;
    if (start == null || transferred <= resumedFrom) return 0;
    final seconds = DateTime.now().difference(start).inMilliseconds / 1000;
    if (seconds <= 0) return 0;
    return (transferred - resumedFrom) / seconds;
  }

  String describeState() => switch (state) {
        DccState.offering => direction == DccDirection.receive ? 'waiting' : 'offering',
        DccState.connecting => 'connecting',
        DccState.transferring => direction == DccDirection.send ? 'sending' : 'receiving',
        DccState.completed => 'done',
        DccState.failed => error ?? 'failed',
        DccState.cancelled => 'cancelled',
      };
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  const units = <String>['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024;
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(value >= 10 ? 0 : 1)} ${units[unit]}';
}

String formatDuration(Duration duration) {
  if (duration.inHours > 0) return '${duration.inHours}h ${duration.inMinutes % 60}m';
  if (duration.inMinutes > 0) return '${duration.inMinutes}m ${duration.inSeconds % 60}s';
  return '${duration.inSeconds}s';
}
