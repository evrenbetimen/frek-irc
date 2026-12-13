import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frek_irc/data/models.dart';
import 'package:frek_irc/script/msl_gui.dart';
import 'package:frek_irc/state/app_controller.dart';
import 'package:frek_irc/ui/script_dialog_host.dart';
import 'package:frek_irc/ui/script_window_view.dart';
import 'package:frek_irc/ui/theme.dart';

/// Records what the widgets ask the controller to do.
class SurfaceStubController extends AppController {
  SurfaceStubController(this.fixture);

  final AppSnapshot fixture;
  final List<String> dialogEvents = <String>[];
  final List<String> windowSubmits = <String>[];
  final List<bool> promptAnswers = <bool>[];

  @override
  AppSnapshot build() => fixture;

  @override
  void scriptDialogEvent(String name, String subEvent, {int? id, String? text}) {
    dialogEvents.add('$name:$subEvent:${id ?? ''}:${text ?? ''}');
  }

  @override
  void scriptDialogClose(String name) => dialogEvents.add('$name:closed');

  @override
  void scriptWindowSubmit(String name, String text) => windowSubmits.add('$name|$text');

  @override
  void scriptWindowEditText(String name, String text) {}

  @override
  void scriptWindowSelect(String name, int index) {}

  @override
  void scriptWindowClose(String name) {}

  @override
  void answerScriptSocketPrompt(bool allowed) => promptAnswers.add(allowed);
}

MslDialogLayout _form() {
  final layout = MslDialogLayout(name: 'frek-form', title: 'Say hello', width: 260, height: 150);
  layout.controls.addAll([
    MslDialogControl(id: 1, kind: MslControlKind.text, text: 'Name:', x: 8, y: 10, w: 60, h: 12),
    MslDialogControl(id: 2, kind: MslControlKind.edit, x: 70, y: 10, w: 160, h: 20),
    MslDialogControl(id: 3, kind: MslControlKind.check, text: 'Remember', x: 8, y: 60, w: 120, h: 16),
    MslDialogControl(id: 6, kind: MslControlKind.list, x: 8, y: 80, w: 140, h: 50),
    MslDialogControl(id: 4, kind: MslControlKind.button, text: '&OK', x: 150, y: 130, w: 46, h: 14, styles: 'ok'),
    MslDialogControl(id: 5, kind: MslControlKind.button, text: '&Cancel', x: 200, y: 130, w: 46, h: 14, styles: 'cancel'),
  ]);
  layout.control(6)!.items = ['alpha', 'beta'];
  return layout;
}

Widget _host(MslDialogInstance? dialog, {ScriptSocketPrompt? prompt}) {
  final stub = SurfaceStubController(AppSnapshot(
    ready: true,
    scriptDialogs: dialog == null ? const [] : [dialog],
    socketPrompt: prompt,
  ));
  return ProviderScope(
    overrides: [appControllerProvider.overrideWith(() => stub)],
    child: MaterialApp(
      theme: buildFrekTheme(),
      home: const Scaffold(body: ScriptSurfaceLayer()),
    ),
  );
}

void main() {
  group('script dialog widget', () {
    testWidgets('renders the block layout and fires sclick with the control id', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final instance = MslDialogInstance(layout: _form(), modal: false);
      await tester.pumpWidget(_host(instance));
      await tester.pumpAndSettle();

      expect(find.text('Say hello'), findsOneWidget);
      expect(find.text('Name:'), findsOneWidget);
      expect(find.text('Remember'), findsOneWidget);
      expect(find.text('alpha'), findsOneWidget);

      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      final stub = tester
          .widget<ProviderScope>(find.byType(ProviderScope))
          .overrides;
      expect(stub, isNotNull);
      // The controller recorded the click; the id is the one the block declared.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ScriptSurfaceLayer)),
      );
      final controller = container.read(appControllerProvider.notifier) as SurfaceStubController;
      expect(controller.dialogEvents, contains('frek-form:sclick:4:&OK'));
    });

    testWidgets('a list item click reports the item text', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final instance = MslDialogInstance(layout: _form(), modal: false);
      await tester.pumpWidget(_host(instance));
      await tester.pumpAndSettle();

      await tester.tap(find.text('alpha'));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ScriptSurfaceLayer)),
      );
      final controller = container.read(appControllerProvider.notifier) as SurfaceStubController;
      expect(controller.dialogEvents.any((event) => event.contains('sclick:6:alpha')), isTrue);
    });

    testWidgets('typing into an edit control reports an edit event', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final instance = MslDialogInstance(layout: _form(), modal: false);
      await tester.pumpWidget(_host(instance));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Ada');
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ScriptSurfaceLayer)),
      );
      final controller = container.read(appControllerProvider.notifier) as SurfaceStubController;
      expect(controller.dialogEvents.any((event) => event.startsWith('frek-form:edit:2:')), isTrue);
    });

    testWidgets('the cancel button closes the dialog', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final instance = MslDialogInstance(layout: _form(), modal: false);
      await tester.pumpWidget(_host(instance));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ScriptSurfaceLayer)),
      );
      final controller = container.read(appControllerProvider.notifier) as SurfaceStubController;
      expect(controller.dialogEvents, contains('frek-form:closed'));
    });

    testWidgets('no control label is clipped, even when the table is mIRC-sized', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // dbu geometry: a 300x160 table whose Cancel button is declared 50 wide,
      // which is narrower than the label needs once scaled by kMslDialogUnit.
      final layout = MslDialogLayout(name: 'tight', title: 'Tight', width: 300, height: 160);
      layout.controls.addAll([
        MslDialogControl(id: 1, kind: MslControlKind.text, text: 'A long label that needs room:', x: 8, y: 8, w: 40, h: 12),
        MslDialogControl(id: 2, kind: MslControlKind.button, text: '&Cancel', x: 240, y: 130, w: 50, h: 18, styles: 'cancel'),
        MslDialogControl(id: 3, kind: MslControlKind.check, text: 'Remember this choice', x: 8, y: 40, w: 40, h: 12),
      ]);
      await tester.pumpWidget(_host(MslDialogInstance(layout: layout, modal: false)));
      await tester.pumpAndSettle();

      for (final label in ['A long label that needs room:', 'Cancel', 'Remember this choice']) {
        final paragraph = tester.renderObject<RenderParagraph>(find.text(label));
        expect(paragraph.didExceedMaxLines, isFalse, reason: '"$label" is clipped');
      }
    });

    testWidgets('a narrow window still lays the dialog out without overflow', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final instance = MslDialogInstance(layout: _form(), modal: true);
      await tester.pumpWidget(_host(instance));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Say hello'), findsOneWidget);
    });
  });

  group('socket permission prompt', () {
    testWidgets('names the script and answers allow or deny', (tester) async {
      const prompt = ScriptSocketPrompt(
        scriptName: 'weather.mrc',
        networkId: 'net1',
        purpose: 'open network connections',
      );
      await tester.pumpWidget(_host(null, prompt: prompt));
      await tester.pumpAndSettle();

      expect(find.text('Allow network access?'), findsOneWidget);
      expect(find.textContaining('weather.mrc'), findsOneWidget);

      await tester.tap(find.text('Allow for this session'));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ScriptSurfaceLayer)),
      );
      final controller = container.read(appControllerProvider.notifier) as SurfaceStubController;
      expect(controller.promptAnswers, [true]);
    });
  });

  group('custom window panel', () {
    testWidgets('renders script lines and sends editbox input', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final window = MslScriptWindow(
        name: '@feed',
        kind: MslWindowKind.editbox,
        title: 'Build feed',
      )..add('main is green');

      final stub = SurfaceStubController(const AppSnapshot(ready: true));
      await tester.pumpWidget(ProviderScope(
        overrides: [appControllerProvider.overrideWith(() => stub)],
        child: MaterialApp(
          theme: buildFrekTheme(),
          home: Scaffold(body: ScriptWindowView(window: window)),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('@feed'), findsOneWidget);
      expect(find.text('Build feed'), findsOneWidget);
      expect(find.text('main is green'), findsOneWidget);
      expect(find.text('editbox'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'ship it');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(stub.windowSubmits, ['@feed|ship it']);
    });

    testWidgets('a listbox window has no composer', (tester) async {
      final window = MslScriptWindow(name: '@log')..add('line one');
      final stub = SurfaceStubController(const AppSnapshot(ready: true));
      await tester.pumpWidget(ProviderScope(
        overrides: [appControllerProvider.overrideWith(() => stub)],
        child: MaterialApp(
          theme: buildFrekTheme(),
          home: Scaffold(body: ScriptWindowView(window: window)),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.text('listbox'), findsOneWidget);
    });
  });
}
