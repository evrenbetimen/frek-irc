import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frek_irc/ui/design/tokens.dart';

import 'mocks.dart';

/// Renders the Phase 7 mocks to PNG.
///
///     flutter test tool/design/render_mocks.dart
///
/// Output goes to `build/design/`. These are screenshots of the real widget
/// tree with the system UI font loaded, not drawings, so what is approved here
/// is what the implementer has to hit.
void main() {
  const outDir = 'build/design';
  const scale = 2.0;

  setUpAll(() async {
    Directory(outDir).createSync(recursive: true);
    await _loadSystemFonts();
  });

  final screens = <String, Widget Function()>{
    '17-cold-start': () => const ColdStartScreen(),
    '18-busy-channel': () => const BusyChannelScreen(),
    '19-thread-and-members': () => const ThreadAndMembersScreen(),
    '20-palette': () => const PaletteScreen(),
    '21-compact-390': () => const CompactScreen(),
  };

  for (final entry in screens.entries) {
    testWidgets('renders ${entry.key}', (tester) async {
      tester.view.devicePixelRatio = scale;
      tester.view.physicalSize = const Size(1180, 760) * scale;
      addTearDown(tester.view.reset);

      final widget = entry.value();
      final size = widget is MockScene ? Size(widget.width, widget.height) : const Size(1180, 760);
      tester.view.physicalSize = size * scale;

      // MaterialApp, not a bare Theme: tooltips need an Overlay and text needs a
      // Directionality, and a mock that cannot show its own affordances is not
      // a mock of the shipped screen.
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildFrekDesignTheme(),
          home: Center(
            child: RepaintBoundary(
              key: const ValueKey('shot'),
              child: SizedBox.fromSize(size: size, child: widget),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      await _writePng(tester, '${entry.key}.png', outDir, scale);
    });
  }
}

Future<void> _writePng(WidgetTester tester, String name, String dir, double scale) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('shot')),
  );
  final image = await boundary.toImage(pixelRatio: scale);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File('$dir/$name').writeAsBytesSync(bytes!.buffer.asUint8List());
  // ignore: avoid_print
  print('wrote $dir/$name (${image.width}x${image.height})');
}

/// The widget test binding ships only Ahem; the mocks are judged on type, so the
/// real SF faces have to be on the engine before anything renders.
Future<void> _loadSystemFonts() async {
  const paths = <String>[
    '/System/Library/Fonts/SFNS.ttf',
    '/System/Library/Fonts/SFNSMono.ttf',
  ];
  for (final path in paths) {
    final file = File(path);
    if (!file.existsSync()) continue;
    final bytes = file.readAsBytesSync();
    final loader = FontLoader(path.contains('Mono') ? 'SF Mono' : '.AppleSystemUIFont')
      ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    await loader.load();
  }
}
