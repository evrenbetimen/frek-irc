/// IRCv3 capability list and CAP REQ chunking.
library;

/// Capabilities Frek asks for, most important first.
///
/// Unknown or unsupported capabilities degrade gracefully: the negotiator only
/// requests what the server advertised, and anything rejected is dropped.
const List<String> kRequestedCapabilities = <String>[
  'server-time',
  'message-tags',
  'echo-message',
  'batch',
  'labeled-response',
  'away-notify',
  'account-tag',
  'extended-join',
  'multi-prefix',
  'sasl',
  'cap-notify',
  'chathistory',
  'monitor',
  'setname',
  'draft/reply',
  'draft/react',
  'draft/read-marker',
  'draft/typing',
];

/// Capabilities that change how the engine must behave when present.
class CapNames {
  const CapNames._();

  static const String serverTime = 'server-time';
  static const String messageTags = 'message-tags';
  static const String echoMessage = 'echo-message';
  static const String batch = 'batch';
  static const String awayNotify = 'away-notify';
  static const String accountTag = 'account-tag';
  static const String extendedJoin = 'extended-join';
  static const String multiPrefix = 'multi-prefix';
  static const String sasl = 'sasl';
  static const String capNotify = 'cap-notify';
  static const String chathistory = 'chathistory';
  static const String monitor = 'monitor';
  static const String setname = 'setname';
  static const String reply = 'draft/reply';
  static const String react = 'draft/react';
  static const String readMarker = 'draft/read-marker';
  static const String typing = 'draft/typing';
}

/// Splits a capability set into `CAP REQ` lines that stay under the 512 byte
/// protocol limit even with a long nick and tags.
List<String> buildCapRequests(Iterable<String> capabilities, {int budget = 460}) {
  final out = <String>[];
  var current = <String>[];
  var length = 'CAP REQ :'.length;
  for (final capability in capabilities) {
    final addition = capability.length + (current.isEmpty ? 0 : 1);
    if (current.isNotEmpty && length + addition > budget) {
      out.add('CAP REQ :${current.join(' ')}');
      current = <String>[];
      length = 'CAP REQ :'.length;
    }
    length += current.isEmpty ? capability.length : addition;
    current.add(capability);
  }
  if (current.isNotEmpty) out.add('CAP REQ :${current.join(' ')}');
  return out;
}
