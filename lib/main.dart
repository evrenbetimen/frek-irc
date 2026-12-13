import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:frek_irc/data/database.dart';
import 'package:frek_irc/state/app_controller.dart';
import 'package:frek_irc/ui/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final support = await getApplicationSupportDirectory();
  final directory = Directory(p.join(support.path, 'frek_irc'));
  await directory.create(recursive: true);
  final archive = openArchiveDatabase(file: File(p.join(directory.path, 'archive.sqlite')));

  runApp(
    ProviderScope(
      overrides: [
        archiveProvider.overrideWithValue(archive),
      ],
      child: const FrekApp(),
    ),
  );
}
