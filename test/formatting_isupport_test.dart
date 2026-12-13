import 'package:flutter_test/flutter_test.dart';
import 'package:frek_irc/irc/formatting.dart';
import 'package:frek_irc/irc/isupport.dart';

void main() {
  group('IRC formatting', () {
    test('resolves bold, italic and underline spans', () {
      final spans = IrcFormatting.parse('plain \x02bold\x02 \x1Ditalic\x1D \x1Funder\x1F');
      expect(spans.map((s) => s.text).toList(), ['plain ', 'bold', ' ', 'italic', ' ', 'under']);
      expect(spans[1].style.bold, isTrue);
      expect(spans[3].style.italic, isTrue);
      expect(spans[5].style.underline, isTrue);
      expect(spans[0].style.isPlain, isTrue);
    });

    test('parses colour codes with an optional background', () {
      final spans = IrcFormatting.parse('\x034,2red on navy\x03');
      expect(spans.single.text, 'red on navy');
      expect(spans.single.style.foreground, 4);
      expect(spans.single.style.background, 2);

      final reset = IrcFormatting.parse('\x0301,02a\x03b');
      expect(reset[0].style.foreground, 1);
      expect(reset[1].style.isPlain, isTrue);
    });

    test('a bare colour code resets colour', () {
      final spans = IrcFormatting.parse('\x0304red\x03 plain');
      expect(spans[0].style.foreground, 4);
      expect(spans[1].style.foreground, isNull);
    });

    test('reset clears every attribute', () {
      final spans = IrcFormatting.parse('\x02\x1D\x0349both\x0Fnone');
      expect(spans[0].style.bold, isTrue);
      expect(spans[0].style.italic, isTrue);
      expect(spans[0].style.foreground, 49);
      expect(spans[1].text, 'none');
      expect(spans[1].style.isPlain, isTrue);
    });

    test('strip removes control codes for search and notifications', () {
      expect(IrcFormatting.strip('\x02hi\x02 \x034there\x03!\x0F'), 'hi there!');
      expect(IrcFormatting.strip('no codes'), 'no codes');
    });

    test('recognises formatted text', () {
      expect(IrcFormatting.hasFormatting('plain'), isFalse);
      expect(IrcFormatting.hasFormatting('\x02bold'), isTrue);
      expect(IrcFormatting.hasFormatting('\x034red'), isTrue);
    });

    test('resolves palette entries and extended colours', () {
      expect(IrcFormatting.resolveColor(4), 0xFFFF0000);
      final extended = IrcFormatting.resolveColor(42);
      expect((extended >> 24) & 0xFF, 0xFF);
      expect(extended, isNot(IrcFormatting.resolveColor(43)));
    });
  });

  group('ISUPPORT', () {
    test('absorbs tokens with and without values', () {
      final isupport = Isupport()
        ..absorb(['NETWORK=Libera.Chat', 'PREFIX=(qaohv)~&@%+', 'are', 'supported', 'by']);
      expect(isupport.network, 'Libera.Chat');
      expect(isupport['network'], 'Libera.Chat');
      expect(isupport.channelTypes, ['#', '&']);
      expect(isupport.prefixes.modes, ['q', 'a', 'o', 'h', 'v']);
      expect(isupport.prefixes.symbols, ['~', '&', '@', '%', '+']);
      expect(isupport.has('PREFIX'), isTrue);
    });

    test('strips stacked multi-prefix symbols', () {
      final prefixes = Isupport().prefixes;
      expect(prefixes.stripPrefixes('@+alice'), 'alice');
      expect(prefixes.modesOf('@+alice'), {'o', 'v'});
      expect(prefixes.stripPrefixes('alice'), 'alice');
      expect(prefixes.symbolForModes({'v', 'o'}), '@');
    });

    test('folds case per CASEMAPPING', () {
      final isupport = Isupport()..absorb(['CASEMAPPING=rfc1459']);
      expect(isupport.fold('Alice[]'), 'alice{}');
      expect(isupport.fold('NICK'), 'nick');

      final ascii = Isupport()..absorb(['CASEMAPPING=ascii']);
      expect(ascii.fold('A[B]'), 'a[b]');
    });

    test('channel detection follows CHANTYPES', () {
      final isupport = Isupport()..absorb(['CHANTYPES=#&']);
      expect(isupport.isChannel('#frek'), isTrue);
      expect(isupport.isChannel('&local'), isTrue);
      expect(isupport.isChannel('alice'), isFalse);
    });

    test('reads CHANMODES groups', () {
      final isupport = Isupport()..absorb(['CHANMODES=beI,k,l,imnpst']);
      expect(isupport['CHANMODES'], 'beI,k,l,imnpst');
      expect(isupport.typeBModes, {'k'});
    });
  });
}
