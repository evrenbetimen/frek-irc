import 'package:flutter_test/flutter_test.dart';
import 'package:frek_irc/irc/irc_message.dart';

void main() {
  group('IrcMessage.tryParse', () {
    test('parses prefix, command and trailing parameter', () {
      final message = IrcMessage.tryParse(':nick!user@host.example PRIVMSG #frek :hello world');
      expect(message, isNotNull);
      expect(message!.prefixNick, 'nick');
      expect(message.prefixUser, 'user');
      expect(message.prefixHost, 'host.example');
      expect(message.fullAddress, 'nick!user@host.example');
      expect(message.command, 'PRIVMSG');
      expect(message.params, ['#frek', 'hello world']);
      expect(message.trailing, 'hello world');
    });

    test('parses every tag including escaped values', () {
      final message = IrcMessage.tryParse(
        r'@time=2026-12-13T09:15:00.000Z;msgid=8f3a;+draft/reply=77;'
        r'label=a\sb\:c\\d;account=;+typing=active '
        r':nick!user@host PRIVMSG #frek :tagged',
      );
      expect(message, isNotNull);
      expect(message!.tags['msgid'], '8f3a');
      expect(message.tags['+draft/reply'], '77');
      expect(message.tags['label'], r'a b;c\d');
      expect(message.tags['account'], '');
      expect(message.tags['+typing'], 'active');
      expect(message.tag('missing'), isNull);
      expect(message.serverTime, DateTime.utc(2026, 12, 13, 9, 15));
    });

    test('handles empty trailing parameter and extra spaces', () {
      final message = IrcMessage.tryParse('PRIVMSG  #frek  :');
      expect(message, isNotNull);
      expect(message!.params, ['#frek', '']);
      expect(message.trailing, '');
    });

    test('parses numerics and messages without a prefix', () {
      final message = IrcMessage.tryParse(':irc.libera.chat 001 frek :Welcome');
      expect(message!.numeric, 1);
      expect(message.isNumeric, isTrue);
      expect(message.command, '001');
      expect(message.params[0], 'frek');
    });

    test('upper-cases command verbs but keeps parameter case', () {
      final message = IrcMessage.tryParse('privmsg #Frek :Hello');
      expect(message!.command, 'PRIVMSG');
      expect(message.params[0], '#Frek');
      expect(message.params[1], 'Hello');
    });

    test('rejects malformed lines', () {
      expect(IrcMessage.tryParse(''), isNull);
      expect(IrcMessage.tryParse('   '), isNull);
      expect(IrcMessage.tryParse('@meta=1'), isNull);
      expect(IrcMessage.tryParse(':prefixonly'), isNull);
    });

    test('keeps unicode and emoji intact', () {
      final message = IrcMessage.tryParse(':bob!b@h PRIVMSG #türkçe :merhaba 🌍 dünya');
      expect(message!.params[0], '#türkçe');
      expect(message.trailing, 'merhaba 🌍 dünya');
    });
  });

  group('IrcMessage.toLine', () {
    test('round-trips a tagged message', () {
      const line = r'@msgid=abc;+draft/reply=1 :n!u@h PRIVMSG #chan :hi there';
      final parsed = IrcMessage.tryParse(line);
      expect(parsed!.toLine(), line);
    });

    test('adds the leading colon when the last parameter needs it', () {
      final message = IrcMessage(
        command: 'PRIVMSG',
        params: const ['#chan', 'hello world'],
      );
      expect(message.toLine(), 'PRIVMSG #chan :hello world');

      final empty = IrcMessage(command: 'PRIVMSG', params: const ['#chan', '']);
      expect(empty.toLine(), 'PRIVMSG #chan :');
    });

    test('escapes tag values', () {
      final message = IrcMessage(
        tags: const {'label': 'a b;c\\d'},
        command: 'PING',
        params: const ['x'],
      );
      expect(message.toLine(), r'@label=a\sb\:c\\d PING x');
    });

    test('formats outgoing channel messages the way servers expect', () {
      final message = IrcMessage(command: 'JOIN', params: const ['#frek-irc']);
      expect(message.toLine(), 'JOIN #frek-irc');
    });
  });

  group('IrcTagCodec', () {
    test('escapes and unescapes every special sequence', () {
      const source = 'semi; space \\ back\r\nslash:';
      final encoded = IrcTagCodec.escapeValue(source);
      expect(encoded, r'semi\:\sspace\s\\\sback\r\nslash:');
      expect(IrcTagCodec.unescapeValue(encoded), source);
    });

    test('drops unknown escapes and empty keys', () {
      expect(IrcTagCodec.parse('=bad;good=1;flag'), {'good': '1', 'flag': null});
    });
  });
}
