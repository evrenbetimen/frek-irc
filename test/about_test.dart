import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frek_irc/app_info.dart';
import 'package:frek_irc/platform/host_os.dart';
import 'package:frek_irc/ui/about_dialog.dart';
import 'package:frek_irc/ui/theme.dart';
import 'package:frek_irc/update/update_service.dart';

/// The About panel is the whole update path a user sees, so it is tested
/// against a real loopback feed rather than a mocked service interface.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HttpOverrides.global = null);

  late HttpServer server;
  late Directory tmp;
  late List<int> dmgBytes;
  late String dmgSha;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('frek-about-test');
    dmgBytes = List<int>.generate(4096, (index) => (index * 7) % 251);
    final file = File('${tmp.path}/source.bin')..writeAsBytesSync(dmgBytes);
    dmgSha = await UpdateService.sha256OfFile(file);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final response = request.response;
      if (request.uri.path == '/update.json') {
        response.write(jsonEncode({
          'version': '0.5.0',
          'build': 5,
          'url': 'http://127.0.0.1:${server.port}/Frek-IRC-0.5.0.dmg',
          'sha256': dmgSha,
          'size': dmgBytes.length,
        }));
        await response.close();
        return;
      }
      if (request.uri.path == '/Frek-IRC-0.5.0.dmg') {
        response.headers.contentLength = dmgBytes.length;
        response.add(dmgBytes);
        await response.close();
        return;
      }
      response.statusCode = HttpStatus.notFound;
      await response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    await tmp.delete(recursive: true);
  });

  Widget panel() => MaterialApp(
        theme: buildFrekTheme(),
        home: Scaffold(
          body: AboutPanel(
            service: UpdateService(
              manifestUrl: 'http://127.0.0.1:${server.port}/update.json',
              currentVersion: '0.4.0',
              currentBuild: 4,
              // Pinned so the feed below stays the macOS-shaped flat manifest
              // and this test asserts the same labels on every CI runner.
              os: HostOs.macos,
            ),
          ),
        ),
      );

  testWidgets('shows the version, the build sha and the unsigned notice', (tester) async {
    await tester.pumpWidget(panel());
    await tester.pumpAndSettle();

    expect(find.text(AppInfo.name), findsOneWidget);
    expect(find.text('${AppInfo.versionLabel} · ${AppInfo.buildLabel}'), findsOneWidget);
    expect(find.textContaining('This build is unsigned'), findsOneWidget);
  });

  /// Real socket work does not progress inside a pumped frame, so the tap and
  /// the wait both happen in the real async zone before the panel is pumped.
  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.runAsync(() async {
      await tester.tap(finder);
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pumpAndSettle();
  }

  testWidgets('an available update downloads and reports a verified checksum', (tester) async {
    await tester.pumpWidget(panel());
    await tester.pumpAndSettle();

    await tapAndSettle(tester, find.text('Check for updates'));
    expect(find.text('Frek IRC 0.5.0 (5) is available.'), findsOneWidget);

    await tapAndSettle(tester, find.text('Download'));

    expect(find.textContaining('sha256 verified'), findsOneWidget);
    expect(find.text('Open installer'), findsOneWidget);
  });

  testWidgets('a broken feed surfaces the error instead of a silent no-op', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildFrekTheme(),
        home: Scaffold(
          body: AboutPanel(
            service: UpdateService(
              manifestUrl: 'http://127.0.0.1:${server.port}/nope.json',
              currentVersion: '0.4.0',
              currentBuild: 4,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.text('Check for updates'));
    expect(find.textContaining('404'), findsOneWidget);
    expect(find.text('Check for updates'), findsOneWidget);
  });
}
