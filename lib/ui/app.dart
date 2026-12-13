import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frek_irc/ui/shell.dart';
import 'package:frek_irc/ui/theme.dart';

class FrekApp extends ConsumerWidget {
  const FrekApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      title: 'Frek IRC',
      debugShowCheckedModeBanner: false,
      theme: buildFrekTheme(),
      scrollBehavior: const _DesktopScrollBehavior(),
      home: const Shell(),
    );
  }
}

class _DesktopScrollBehavior extends MaterialScrollBehavior {
  const _DesktopScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.touch,
        PointerDeviceKind.stylus,
      };
}
