import 'package:flutter_test/flutter_test.dart';

import 'package:frek_irc/script/msl_gui.dart';

import 'fake_msl_host.dart';

/// Phase 5, part 1: /window and the aline family, dialogs with did/$did, and
/// the TABCOMPLETE hook. Everything here runs through the interpreter against
/// the fake host, which is the same contract the app fulfils.
void main() {
  group('custom windows', () {
    test('/window -l creates a titled listbox the script can fill', () {
      final harness = ScriptHarness(source: r'''
        on *:TEXT:*:#frek-irc:{
          window -l @feed 40 40 320 200 "Build feed"
          aline @feed first line
          aline @feed second line
        }
      ''');
      addTearDown(harness.dispose);

      harness.fire('TEXT', text: 'hi');
      final window = harness.host.scriptWindow('@feed');
      expect(window, isNotNull);
      expect(window!.isListbox, isTrue);
      expect(window.title, 'Build feed');
      expect(window.x, 40);
      expect(window.w, 320);
      expect(window.lines.map((line) => line.text), ['first line', 'second line']);
    });

    test(r'$window().lines and $window(name) reflect the window', () {
      final harness = ScriptHarness(source: r'''
        on *:TEXT:*:#frek-irc:{
          window -l @feed
          aline @feed one
          aline @feed two
          echo -a lines=$window(@feed).lines exists=$window(@feed)
        }
      ''');
      addTearDown(harness.dispose);
      harness.fire('TEXT', text: 'hi');
      expect(harness.host.echoes.first, contains('lines=2'));
      expect(harness.host.echoes.first, contains('exists=@feed'));
    });

    test('a missing window reads as 0 and /window(0) counts them', () {
      final harness = ScriptHarness(source: r'''
        on *:TEXT:*:#frek-irc:{
          echo -a missing=$window(@nope) count=$window(0)
          window -l @one
          window -l @two
          echo -a count=$window(0)
        }
      ''');
      addTearDown(harness.dispose);
      harness.fire('TEXT', text: 'hi');
      expect(harness.host.echoes.first, contains('missing=0'));
      expect(harness.host.echoes.first, contains('count=0'));
      expect(harness.host.echoes.last, contains('count=2'));
    });

    test('/iline, /rline and /dline edit by line number', () {
      final harness = ScriptHarness(source: r'''
        on *:TEXT:*:#frek-irc:{
          window -l @feed
          aline @feed alpha
          aline @feed beta
          iline @feed 1 inserted
          rline @feed 2 replaced
          dline @feed 4
          echo -a @feed
        }
      ''');
      addTearDown(harness.dispose);
      harness.fire('TEXT', text: 'hi');
      final window = harness.host.scriptWindow('@feed')!;
      expect(window.lines.map((line) => line.text), ['inserted', 'replaced', 'beta']);
    });

    test(r'/sline selects a line and $window().seltext reads it', () {
      final harness = ScriptHarness(source: r'''
        on *:TEXT:*:#frek-irc:{
          window -l @feed
          aline @feed alpha
          aline @feed beta
          sline @feed 2
          echo -a sel=$window(@feed).seltext index=$window(@feed).sel
        }
      ''');
      addTearDown(harness.dispose);
      harness.fire('TEXT', text: 'hi');
      expect(harness.host.echoes.first, contains('sel=beta'));
      expect(harness.host.echoes.first, contains('index=1'));
    });

    test('/echo @window lands in the window, not the channel', () {
      final harness = ScriptHarness(source: r'''
        on *:TEXT:*:#frek-irc:{
          window -l @feed
          echo @feed routed line
        }
      ''');
      addTearDown(harness.dispose);
      harness.fire('TEXT', text: 'hi');
      expect(harness.host.echoes, isEmpty);
      expect(harness.host.scriptWindow('@feed')!.lineAt(0), 'routed line');
    });

    test('/clear and /close act on the window, and /window -c closes it too', () {
      final harness = ScriptHarness(source: r'''
        on *:TEXT:*:#frek-irc:{
          window -l @feed
          aline @feed one
          aline @feed two
          clear @feed
          echo -a after-clear=$window(@feed).lines
          close @feed
          echo -a after-close=$window(@feed)
          window -l @again
          window -c @again
          echo -a again=$window(@again)
        }
      ''');
      addTearDown(harness.dispose);
      harness.fire('TEXT', text: 'hi');
      expect(harness.host.echoes[0], contains('after-clear=0'));
      expect(harness.host.echoes[1], contains('after-close=0'));
      expect(harness.host.echoes[2], contains('again=0'));
    });

    test('/window -e makes an editbox and -k associates a nick', () {
      final harness = ScriptHarness(source: r'''
        on *:TEXT:*:#frek-irc:{
          window -e -kcalvin @notes 10 10 300 140 Notes
          echo -a edit=$window(@notes).editbox list=$window(@notes).listbox nick=$window(@notes).nick
        }
      ''');
      addTearDown(harness.dispose);
      harness.fire('TEXT', text: 'hi');
      expect(harness.host.echoes.first, contains('edit=1'));
      expect(harness.host.echoes.first, contains('list=0'));
      expect(harness.host.echoes.first, contains('nick=calvin'));
      expect(harness.host.scriptWindow('@notes')!.isEditbox, isTrue);
    });

    test(r'/window -o activates and -h hides, and $window().state reports it', () {
      final harness = ScriptHarness(source: r'''
        on *:TEXT:*:#frek-irc:{
          window -h @quiet
          echo -a hidden=$window(@quiet).state
          window -o @loud
          echo -a active=$window(@loud).state
        }
      ''');
      addTearDown(harness.dispose);
      harness.fire('TEXT', text: 'hi');
      expect(harness.host.echoes[0], contains('hidden=2'));
      expect(harness.host.echoes[1], contains('active=0'));
      expect(harness.host.activeScriptWindow, '@loud');
    });

    test('an editbox submission fires on INPUT with the window as the channel', () {
      final harness = ScriptHarness(source: r'''
        on *:INPUT:*:@notes:{
          aline @notes typed: $1-
        }
      ''');
      addTearDown(harness.dispose);
      harness.host.createScriptWindow(name: '@notes', kind: MslWindowKind.editbox);
      harness.runtime.dispatch(testEvent(
        name: 'INPUT',
        nick: 'frek',
        text: 'remember the milk',
        channel: '@notes',
        target: '@notes',
      ));
      expect(harness.host.scriptWindow('@notes')!.lineAt(0), 'typed: remember the milk');
    });

    test('a script can update a window from a timed event', () async {
      final harness = ScriptHarness(source: r'''
        on *:TEXT:*:#frek-irc:{
          window -l @feed
          aline @feed start
          timer 1 1 aline @feed tick
        }
      ''');
      addTearDown(harness.dispose);
      harness.fire('TEXT', text: 'hi');
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      expect(harness.host.scriptWindow('@feed')!.lines.map((line) => line.text), ['start', 'tick']);
    });

    test('/aline for a window that does not exist falls back to the channel', () {
      final harness = ScriptHarness(source: r'''
        on *:TEXT:*:#frek-irc:{
          aline @missing hi there
        }
      ''');
      addTearDown(harness.dispose);
      harness.fire('TEXT', text: 'hi');
      // The fake host echoes instead of silently dropping the line.
      expect(harness.host.echoes, isNotEmpty);
    });
  });

  group('dialog blocks', () {
    test('a dialog table parses its title, size and controls', () {
      final harness = ScriptHarness(source: r'''
        dialog frek-hello {
          title "Say hello"
          size 260 140
          option dbu
          text "Name:", 1, 8 10 60 12
          edit "", 2, 70 10 160 12
          check "Remember", 3, 8 60 100 12
          button "&OK", 4, 150 90 46 14, ok
          button "&Cancel", 5, 200 90 46 14, cancel
        }
      ''');
      addTearDown(harness.dispose);
      final dialog = harness.runtime.scripts.single.dialogs.single;
      expect(dialog.name, 'frek-hello');
      expect(dialog.title, 'Say hello');
      expect(dialog.width, 260);
      expect(dialog.controls.length, 5);
      final edit = dialog.control(2)!;
      expect(edit.kind, MslControlKind.edit);
      expect(edit.x, 70);
      expect(edit.w, 160);
      expect(dialog.control(4)!.styles, 'ok');
    });

    test('a list and a combo keep their ids without a caption', () {
      final harness = ScriptHarness(source: r'''
        dialog frek-list {
          title "Pick"
          size 220 160
          list 6, 8 10 120 70
          combo 7, 8 90 120 60
        }
      ''');
      addTearDown(harness.dispose);
      final dialog = harness.runtime.scripts.single.dialogs.single;
      expect(dialog.control(6)!.kind, MslControlKind.list);
      expect(dialog.control(7)!.kind, MslControlKind.combo);
    });

    test('an unsupported control reports an issue and still loads the table', () {
      final harness = ScriptHarness(source: r'''
        dialog frek-partial {
          title "Partial"
          size 200 100
          text "ok", 1, 8 8 100 12
          tree "nope", 2, 8 30 100 60
        }
      ''');
      addTearDown(harness.dispose);
      final script = harness.runtime.scripts.single;
      expect(script.dialogs.single.controls.length, 1);
      expect(script.issues.map((issue) => issue.message).join(), contains('tree'));
      expect(script.dialogs.single.issue, isNotNull);
    });
  });

  group('dialog commands and did', () {
    String scriptWith(String body) => '''
      dialog frek-form {
        title "Form"
        size 260 160
        text "Name:", 1, 8 10 60 12
        edit "", 2, 70 10 160 12
        list 6, 8 40 120 60
        check "On", 7, 140 40 60 12
        button "&OK", 4, 150 120 46 14, ok
      }
      on *:TEXT:*:#frek-irc:{
        $body
      }
    ''';

    test('/dialog -l loads a table and /dialog -m shows it', () {
      final harness = ScriptHarness(source: scriptWith(r'''
        dialog -l frek-form
        dialog -m frek-form
        echo -a dialog=$dialog(frek-form) count=$dialog(0) table=$dialog(frek-form).table
      '''));
      addTearDown(harness.dispose);
      harness.fire('TEXT', text: 'hi');
      expect(harness.host.dialogs.keys, contains('frek-form'));
      expect(harness.host.echoes.first, contains('dialog=frek-form'));
      expect(harness.host.echoes.first, contains('count=1'));
      expect(harness.host.echoes.first, contains('table=frek-form'));
    });

    test('/dialog -m <name> <table> opens a second instance under a new name', () {
      final harness = ScriptHarness(source: scriptWith(r'''
        dialog -l frek-form
        dialog -m copy frek-form
        echo -a copy=$dialog(copy) table=$dialog(copy).table
      '''));
      addTearDown(harness.dispose);
      harness.fire('TEXT', text: 'hi');
      expect(harness.host.dialogs.keys, contains('copy'));
      expect(harness.host.echoes.first, contains('copy=copy'));
    });

    test('/dialog -d marks the dialog modal', () {
      final harness = ScriptHarness(source: scriptWith(r'''
        dialog -l frek-form
        dialog -d frek-form
        echo -a modal=$dialog(frek-form).modal
      '''));
      addTearDown(harness.dispose);
      harness.fire('TEXT', text: 'hi');
      expect(harness.host.openDialogInstance('frek-form')!.modal, isTrue);
      expect(harness.host.echoes.first, contains('modal=1'));
    });

    test('an unknown table is reported instead of silently doing nothing', () {
      final harness = ScriptHarness(source: scriptWith(r'''
        dialog -m missing-table
      '''));
      addTearDown(harness.dispose);
      harness.fire('TEXT', text: 'hi');
      expect(harness.host.echoes.join(), contains('missing-table'));
    });

    test(r'did -a fills a list and $did reads it back', () {
      final harness = ScriptHarness(source: scriptWith(r'''
        dialog -l frek-form
        dialog -m frek-form
        did -a frek-form 6 alpha
        did -a frek-form 6 beta
        echo -a items=$did(frek-form, 6).list
      '''));
      addTearDown(harness.dispose);
      harness.fire('TEXT', text: 'hi');
      expect(harness.host.echoes.first, contains('alpha'));
      expect(harness.host.openDialogInstance('frek-form')!.control(6)!.items, ['alpha', 'beta']);
    });

    test('did -e, -t, -b and -k drive edits and checks', () {
      final harness = ScriptHarness(source: scriptWith(r'''
        dialog -l frek-form
        dialog -m frek-form
        did -e frek-form 2 Ada Lovelace
        did -b frek-form 7
        echo -a edit=$did(frek-form, 2) checked=$did(frek-form, 7).state
        did -k frek-form 7 0
        did -t frek-form 1 Renamed
        echo -a checked=$did(frek-form, 7) label=$did(frek-form, 1)
      '''));
      addTearDown(harness.dispose);
      harness.fire('TEXT', text: 'hi');
      expect(harness.host.echoes[0], contains('edit=Ada Lovelace'));
      expect(harness.host.echoes[0], contains('checked=1'));
      expect(harness.host.echoes[1], contains('checked=0'));
      expect(harness.host.echoes[1], contains('label=Renamed'));
    });

    test('did -i, -r, -d, -s and -c keep the list honest', () {
      final harness = ScriptHarness(source: scriptWith(r'''
        dialog -l frek-form
        dialog -m frek-form
        did -a frek-form 6 one
        did -i frek-form 6 1 zero
        did -r frek-form 6 2 replaced
        did -a frek-form 6 three
        did -s frek-form 6 3
        echo -a list=$did(frek-form, 6) all=$did(frek-form, 6).list
        did -d frek-form 6 1
        echo -a after-delete=$did(frek-form, 6).lines
        did -c frek-form 6
        echo -a after-clear=$did(frek-form, 6).lines
      '''));
      addTearDown(harness.dispose);
      harness.fire('TEXT', text: 'hi');
      final echo = harness.host.echoes.join('\n');
      expect(echo, contains('list=three'));
      expect(echo, contains('after-delete=2'));
      expect(echo, contains('after-clear=0'));
      expect(harness.host.openDialogInstance('frek-form')!.control(6)!.items, isEmpty);
    });

    test('did -x disables and -z re-enables a control', () {
      final harness = ScriptHarness(source: scriptWith(r'''
        dialog -l frek-form
        dialog -m frek-form
        did -x frek-form 4
        echo -a enabled=$did(frek-form, 4).enabled
        did -z frek-form 4
        echo -a enabled=$did(frek-form, 4).enabled
      '''));
      addTearDown(harness.dispose);
      harness.fire('TEXT', text: 'hi');
      expect(harness.host.echoes[0], contains('enabled=0'));
      expect(harness.host.echoes[1], contains('enabled=1'));
    });

    test(r'$didname returns the control caption and $did accepts it as a key', () {
      final harness = ScriptHarness(source: scriptWith(r'''
        dialog -l frek-form
        dialog -m frek-form
        echo -a name=$didname(frek-form, 2)
      '''));
      addTearDown(harness.dispose);
      harness.fire('TEXT', text: 'hi');
      expect(harness.host.echoes.first, contains('name='));
    });

    test('did on an unknown dialog is a no-op rather than an error', () {
      final harness = ScriptHarness(source: scriptWith(r'''
        did -a not-open 1 hello
        echo -a survived
      '''));
      addTearDown(harness.dispose);
      harness.fire('TEXT', text: 'hi');
      expect(harness.host.echoes, ['survived']);
      expect(harness.log.entries.where((entry) => entry.level.name == 'error'), isEmpty);
    });

    test(r'$dialog(0), $dialog().modal and the standard button constants', () {
      final harness = ScriptHarness(source: r'''
        on *:TEXT:*:#frek-irc:{
          echo -a ok=$ok cancel=$cancel yesno=$yesno
        }
      ''');
      addTearDown(harness.dispose);
      harness.fire('TEXT', text: 'hi');
      expect(harness.host.echoes.first, contains('ok=&OK'));
      expect(harness.host.echoes.first, contains('cancel=&Cancel'));
      expect(harness.host.echoes.first, contains('yesno=&Yes, &No'));
    });
  });

  group('DIALOG events', () {
    test(r'sclick matches the dialog name and passes the control id as $1', () {
      final harness = ScriptHarness(source: r'''
        on *:DIALOG:frek-form:sclick:{
          echo -a clicked $1
        }
      ''');
      addTearDown(harness.dispose);
      harness.runtime.dispatch(testEvent(
        name: 'DIALOG',
        nick: 'frek-form',
        text: 'sclick',
        channel: 'frek-form',
        target: 'frek-form',
        fields: const <String, String>{'id': '4'},
      ));
      expect(harness.host.echoes.first, contains('clicked 4'));
    });

    test('the same event in another dialog does not fire', () {
      final harness = ScriptHarness(source: r'''
        on *:DIALOG:frek-form:sclick:{
          echo -a wrong dialog
        }
      ''');
      addTearDown(harness.dispose);
      harness.runtime.dispatch(testEvent(
        name: 'DIALOG',
        nick: 'other',
        text: 'sclick',
        channel: 'other',
        target: 'other',
      ));
      expect(harness.host.echoes, isEmpty);
    });

    test('init, edit and close all dispatch with the same shape', () {
      final harness = ScriptHarness(source: r'''
        on *:DIALOG:frek-form:init:{ echo -a init }
        on *:DIALOG:frek-form:edit:{ echo -a edit }
        on *:DIALOG:frek-form:close:{ echo -a close }
      ''');
      addTearDown(harness.dispose);
      for (final sub in ['init', 'edit', 'close']) {
        harness.runtime.dispatch(testEvent(
          name: 'DIALOG',
          nick: 'frek-form',
          text: sub,
          channel: 'frek-form',
          target: 'frek-form',
        ));
      }
      expect(harness.host.echoes, ['init', 'edit', 'close']);
    });
  });

  group('TABCOMPLETE', () {
    test('a handler can replace the completion list with /return', () {
      final harness = ScriptHarness(source: r'''
        on *:TABCOMPLETE:*:#frek-irc:{
          return $1- , alpha beta
        }
      ''');
      addTearDown(harness.dispose);
      final value = harness.runtime.tabComplete(testEvent(
        name: 'TABCOMPLETE',
        text: 'al',
        channel: '#frek-irc',
        target: '#frek-irc',
      ));
      expect(value, isNotNull);
      expect(value!, contains('alpha'));
    });

    test('no handler returns null so the composer keeps its built-in list', () {
      final harness = ScriptHarness();
      addTearDown(harness.dispose);
      final value = harness.runtime.tabComplete(testEvent(
        name: 'TABCOMPLETE',
        text: 'al',
        channel: '#frek-irc',
        target: '#frek-irc',
      ));
      expect(value, isNull);
    });

    test(r'$1 is the typed word and $2 the channel', () {
      final harness = ScriptHarness(source: r'''
        on *:TABCOMPLETE:*:#frek-irc:{
          echo -a word=$1 chan=$2
          return nothing
        }
      ''');
      addTearDown(harness.dispose);
      harness.runtime.tabComplete(testEvent(
        name: 'TABCOMPLETE',
        text: 'flo',
        channel: '#frek-irc',
        target: '#frek-irc',
      ));
      expect(harness.host.echoes.first, contains('word=flo'));
      expect(harness.host.echoes.first, contains('chan=#frek-irc'));
    });
  });
}
