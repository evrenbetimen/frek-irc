import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:frek_irc/media/link_preview.dart';
import 'package:frek_irc/media/media_cache.dart';
import 'package:frek_irc/media/uploader.dart';

void main() {
  group('url detection', () {
    test('finds the first url and trims trailing punctuation', () {
      expect(firstUrl('look at https://example.com/a.png, nice!'),
          'https://example.com/a.png');
      expect(firstUrl('(see https://example.com/x)'), 'https://example.com/x');
      expect(firstUrl('no links here'), isNull);
    });

    test('classifies image and video extensions', () {
      expect(mediaKindOf('https://x.test/pic.PNG'), MediaKind.image);
      expect(mediaKindOf('https://x.test/clip.webm?token=1'), MediaKind.video);
      expect(mediaKindOf('https://x.test/page.html'), isNull);
      final link = firstMediaLink('https://x.test/a.txt and https://x.test/b.jpg');
      expect(link?.url, 'https://x.test/b.jpg');
    });

    test('refuses private, loopback and non-http hosts', () {
      expect(isFetchableUrl('https://example.com/a.png'), isTrue);
      expect(isFetchableUrl('http://localhost:8080/x'), isFalse);
      expect(isFetchableUrl('http://127.0.0.1/x'), isFalse);
      expect(isFetchableUrl('http://10.1.2.3/x'), isFalse);
      expect(isFetchableUrl('http://192.168.0.1/x'), isFalse);
      expect(isFetchableUrl('http://172.20.0.1/x'), isFalse);
      expect(isFetchableUrl('http://169.254.1.1/x'), isFalse);
      expect(isFetchableUrl('http://printer.local/x'), isFalse);
      expect(isFetchableUrl('ftp://example.com/x'), isFalse);
      expect(isFetchableUrl('file:///etc/passwd'), isFalse);
    });
  });

  group('open graph', () {
    test('reads og tags and falls back to the title', () {
      const html = '''
<html><head>
<title>Fallback title</title>
<meta property="og:title" content="Real &amp; title">
<meta property="og:description" content="A description">
<meta property="og:site_name" content="Example">
<meta property="og:image" content="https://example.com/i.png">
</head></html>''';
      final preview = parseOpenGraph('https://example.com', html)!;
      expect(preview.title, 'Real & title');
      expect(preview.description, 'A description');
      expect(preview.siteName, 'Example');
      expect(preview.imageUrl, 'https://example.com/i.png');
    });

    test('returns null when a page has nothing to preview', () {
      expect(parseOpenGraph('https://example.com', '<html><body>hi</body></html>'), isNull);
    });

    test('never fetches a private address', () async {
      expect(await fetchLinkPreview('http://127.0.0.1:1/x'), isNull);
      expect(await fetchLinkPreview('file:///etc/passwd'), isNull);
    });
  });

  group('media cache', () {
    late HttpServer server;
    late Directory dir;

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('frek-media-');
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        if (request.uri.path == '/small.png') {
          request.response
            ..headers.contentType = ContentType('image', 'png')
            ..add(List<int>.filled(2048, 7));
        } else if (request.uri.path == '/huge.png') {
          request.response.add(List<int>.filled(64 * 1024, 1));
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });
    });

    tearDown(() async {
      await server.close(force: true);
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    MediaCache cache({int maxFileBytes = 32 * 1024}) => MediaCache(
          directory: dir,
          maxFileBytes: maxFileBytes,
          allowUrl: (_) => true,
        );

    test('downloads once and reuses the cached file', () async {
      final media = cache();
      final url = 'http://127.0.0.1:${server.port}/small.png';
      final first = await media.fetch(url);
      expect(first, isNotNull);
      expect(first!.lengthSync(), 2048);
      expect(media.isCached(url), isTrue);

      final second = await media.fetch(url);
      expect(second!.path, first.path);
      expect(media.cachedBytes, 2048);
      media.dispose();
    });

    test('enforces the per-file size cap', () async {
      final media = cache(maxFileBytes: 4096);
      final file = await media.fetch('http://127.0.0.1:${server.port}/huge.png');
      expect(file, isNull);
      expect(media.cachedBytes, 0);
      media.dispose();
    });

    test('reports misses without throwing', () async {
      final media = cache();
      expect(await media.fetch('http://127.0.0.1:${server.port}/missing.png'), isNull);
      expect(await media.fetch('not a url'), isNull);
      media.dispose();
    });

    test('clear removes cached files', () async {
      final media = cache();
      await media.fetch('http://127.0.0.1:${server.port}/small.png');
      media.clear();
      expect(media.cachedBytes, 0);
      media.dispose();
    });
  });

  group('uploader', () {
    test('accepts https endpoints only', () {
      expect(isUsableUploadEndpoint('https://0x0.st'), isTrue);
      expect(isUsableUploadEndpoint('http://0x0.st'), isFalse);
      expect(isUsableUploadEndpoint('https://'), isFalse);
      expect(isUsableUploadEndpoint(''), isFalse);
    });

    test('rejects uploads when no endpoint is configured', () async {
      final uploader = Uploader();
      await expectLater(
        uploader.upload(endpoint: '', filePath: '/tmp/x'),
        throwsA(isA<UploadException>()),
      );
      uploader.dispose();
    });

    test('posts multipart data and returns the URL', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      String? seenBody;
      server.listen((request) async {
        seenBody = await utf8.decodeStream(request);
        request.response
          ..headers.contentType = ContentType.text
          ..write('https://files.example/abc.png\n');
        await request.response.close();
      });
      final directory = Directory.systemTemp.createTempSync('frek-upload-');
      final file = File('${directory.path}/shot.png')..writeAsBytesSync(List<int>.filled(512, 3));

      final uploader = Uploader(validateEndpoint: (_) => true);
      final result = await uploader.upload(
        endpoint: 'http://127.0.0.1:${server.port}/upload',
        filePath: file.path,
      );
      expect(result.url, 'https://files.example/abc.png');
      expect(seenBody, contains('name="file"; filename="shot.png"'));

      uploader.dispose();
      await server.close(force: true);
      directory.deleteSync(recursive: true);
    });

    test('surfaces a non-2xx response', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        request.response.statusCode = HttpStatus.forbidden;
        await request.response.close();
      });
      final directory = Directory.systemTemp.createTempSync('frek-upload-fail-');
      final file = File('${directory.path}/x.png')..writeAsBytesSync(<int>[1, 2, 3]);
      final uploader = Uploader(validateEndpoint: (_) => true);
      await expectLater(
        uploader.upload(
          endpoint: 'http://127.0.0.1:${server.port}/upload',
          filePath: file.path,
        ),
        throwsA(isA<UploadException>()),
      );
      uploader.dispose();
      await server.close(force: true);
      directory.deleteSync(recursive: true);
    });
  });
}
