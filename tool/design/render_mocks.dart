import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frek_irc/ui/design/tokens.dart';

import 'mocks.dart';

/// Renders the Phase 7 mocks to PNG.
///
///     flutter test tool/design/render_mocks.dart --update-goldens
///
/// The images land in `tool/design/goldens/`. They are screenshots of the real
/// widget tree with the system UI font loaded, not drawings, so what is approved
/// here is what the implementer has to hit. Nothing in CI compares them: they
/// are design artefacts, not regression tests.
void main() {
  const scale = 2.0;

  setUpAll(() async {
    await _loadSystemFonts();
  });

  final screens = <String, ({Widget scene, Size size})>{
    '17-cold-start': (scene: const ColdStartScreen(), size: const Size(1180, 760)),
    '18-busy-channel': (scene: const BusyChannelScreen(), size: const Size(1180, 760)),
    '19-thread-and-members': (scene: const ThreadAndMembersScreen(), size: const Size(1320, 820)),
    '20-palette': (scene: const PaletteScreen(), size: const Size(1180, 760)),
    '21-compact-390': (scene: const CompactScreen(), size: const Size(390, 844)),
  };

  for (final entry in screens.entries) {
    testWidgets('renders ${entry.key}', (tester) async {
      final size = entry.value.size;
      tester.view.devicePixelRatio = scale;
      tester.view.physicalSize = size * scale;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildFrekDesignTheme(),
          home: Center(
            child: RepaintBoundary(
              key: const ValueKey('shot'),
              child: SizedBox.fromSize(size: size, child: entry.value.scene),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      await expectLater(
        find.byKey(const ValueKey('shot')),
        matchesGoldenFile('goldens/${entry.key}.png'),
      );
    });
  }
}

/// The widget test binding ships only Ahem; the mocks are judged on type, so the
/// real SF faces have to be on the engine before anything renders.
Future<void> _loadSystemFonts() async {
  const faces = <String, String>{
    '/System/Library/Fonts/SFNS.ttf': '.AppleSystemUIFont',
    '/System/Library/Fonts/SFNSMono.ttf': 'SF Mono',
    // The test bundle carries no icon font, so every Icon would paint as tofu.
    '{FLUTTER}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf': 'MaterialIcons',
  };
  for (final face in faces.entries) {
    final path = face.key.replaceFirst('{FLUTTER}', _flutterRoot());
    final file = File(path);
    if (!file.existsSync()) {
      throw StateError('missing font $path — the mocks cannot be judged without it');
    }
    final loader = FontLoader(face.value)
      ..addFont(Future<ByteData>.value(ByteData.sublistView(file.readAsBytesSync())));
    await loader.load();
  }
}

String _flutterRoot() {
  final fromEnv = Platform.environment['FLUTTER_ROOT'];
  if (fromEnv != null && fromEnv.isNotEmpty) return fromEnv;
  final fromSdk = Platform.resolvedExecutable.split('/bin/cache/').first;
  return fromSdk;
}
