/// `/window`, `/aline` … `/sline`, `/dialog`, `did` and the `/sock*` commands.
///
/// Split out of `msl_commands.dart` so the main switch stays readable; every
/// function here goes through [MslHost], which is what keeps the interpreter
/// free of widgets and sockets.
library;

import 'msl_context.dart';
import 'msl_gui.dart';
import 'msl_host.dart';
import 'msl_identifiers.dart';

class MslGuiCommands {
  const MslGuiCommands._();

  // ---------------------------------------------------------------------------
  // Custom windows
  // ---------------------------------------------------------------------------

  /// `/window [-l|-e|-o|-k|-t|-h|-z|-c] [+name] [x y w h] [title]`
  static void window(MslHost host, String rest, MslContext ctx) {
    var flags = '';
    String? associated;
    var text = rest.trim();
    while (text.startsWith('-')) {
      final space = text.indexOf(' ');
      if (space < 0) return;
      var cluster = text.substring(1, space);
      text = text.substring(space + 1).trim();
      // `-k<nick>` carries its argument inside the cluster, so it comes out
      // before the letters are read: a nick with a "c" in it is not a close.
      final at = cluster.indexOf('k');
      if (at >= 0) {
        associated = cluster.substring(at + 1);
        cluster = cluster.substring(0, at);
      }
      flags += cluster;
    }

    if (text.isEmpty) {
      // `/window` with no name lists the open windows, as mIRC's window list.
      final windows = host.scriptWindows();
      if (windows.isEmpty) {
        host.echo('no custom windows open', window: ctx.chan);
        return;
      }
      host.echo(
        windows.map((entry) => '${entry.name} (${entry.isEditbox ? 'editbox' : 'listbox'}, '
            '${entry.lineCount} lines)').join('\n'),
        window: ctx.chan,
      );
      return;
    }

    final tokens = text.split(RegExp(r'\s+'));
    var name = tokens.first;
    if (!name.startsWith('@')) name = '@$name';
    final geometry = <int>[];
    var cursor = 1;
    while (cursor < tokens.length && geometry.length < 4) {
      final value = int.tryParse(tokens[cursor]);
      if (value == null) break;
      geometry.add(value);
      cursor++;
    }
    final title = tokens.skip(cursor).join(' ').replaceAll('"', '');

    if (flags.contains('c')) {
      host.closeScriptWindow(name);
      return;
    }

    final kind = flags.contains('e') ? MslWindowKind.editbox : MslWindowKind.listbox;
    final window = host.createScriptWindow(
      name: name,
      kind: kind,
      title: title.isEmpty ? null : title,
      hidden: flags.contains('h'),
      minimized: flags.contains('z'),
      associated: associated,
      x: geometry.isNotEmpty ? geometry[0] : null,
      y: geometry.length > 1 ? geometry[1] : null,
      w: geometry.length > 2 ? geometry[2] : null,
      h: geometry.length > 3 ? geometry[3] : null,
      scriptId: ctx.scriptId,
      scriptName: ctx.scriptName,
    );
    if (window == null) {
      host.echo('custom windows are unavailable for ${ctx.chan ?? 'this window'}', window: ctx.chan);
      return;
    }
    if (flags.contains('o')) {
      window.hidden = false;
      window.minimized = false;
      host.scriptWindowChanged(window);
      host.activateScriptWindow(name);
    }
  }

  /// `/aline [-h] <window> <text>`
  static void addLine(MslHost host, String rest, MslContext ctx) =>
      _line(host, rest, ctx, _LineOp.add);

  /// `/iline <window> <line> <text>`
  static void insertLine(MslHost host, String rest, MslContext ctx) =>
      _line(host, rest, ctx, _LineOp.insert);

  /// `/rline <window> <line> <text>`
  static void replaceLine(MslHost host, String rest, MslContext ctx) =>
      _line(host, rest, ctx, _LineOp.replace);

  /// `/dline <window> <line>`
  static void deleteLine(MslHost host, String rest, MslContext ctx) =>
      _line(host, rest, ctx, _LineOp.delete);

  /// `/sline <window> [-l] <line>`
  static void selectLine(MslHost host, String rest, MslContext ctx) =>
      _line(host, rest, ctx, _LineOp.select);

  static void _line(MslHost host, String rest, MslContext ctx, _LineOp op) {
    var text = rest.trim();
    while (text.startsWith('-')) {
      final space = text.indexOf(' ');
      if (space < 0) return;
      text = text.substring(space + 1).trim();
    }
    final space = text.indexOf(' ');
    if (space < 0) return;
    var name = text.substring(0, space);
    if (!name.startsWith('@')) name = '@$name';
    final remainder = text.substring(space + 1).trim();
    final window = host.scriptWindow(name);
    if (window == null) {
      if (op == _LineOp.add) {
        host.echo(remainder, window: ctx.chan);
      }
      return;
    }
    switch (op) {
      case _LineOp.add:
        window.add(remainder);
      case _LineOp.insert:
        final parts = _splitLeadingNumber(remainder);
        if (parts == null) return;
        window.add(parts.text, at: parts.line - 1);
      case _LineOp.replace:
        final parts = _splitLeadingNumber(remainder);
        if (parts == null) return;
        window.replace(parts.line - 1, parts.text);
      case _LineOp.delete:
        final line = int.tryParse(remainder.split(RegExp(r'\s+')).first);
        if (line == null) return;
        window.delete(line - 1);
      case _LineOp.select:
        final line = int.tryParse(remainder.split(RegExp(r'\s+')).first);
        if (line == null) return;
        window.selected = line - 1;
    }
    host.scriptWindowChanged(window);
  }

  static ({int line, String text})? _splitLeadingNumber(String value) {
    final match = RegExp(r'^(-?\d+)\s+(.*)$', dotAll: true).firstMatch(value);
    if (match == null) return null;
    final line = int.tryParse(match.group(1)!);
    if (line == null) return null;
    return (line: line, text: match.group(2)!);
  }

  // ---------------------------------------------------------------------------
  // Dialogs
  // ---------------------------------------------------------------------------

  /// `/dialog [-l|-m|-d|-t|-c] <name> [<table>] [title]`
  static void dialog(MslHost host, String rest, MslContext ctx) {
    var flags = '';
    var text = rest.trim();
    while (text.startsWith('-')) {
      final space = text.indexOf(' ');
      if (space < 0) {
        flags += text.substring(1);
        text = '';
        break;
      }
      flags += text.substring(1, space);
      text = text.substring(space + 1).trim();
    }

    if (flags.contains('l')) {
      final table = text.split(RegExp(r'\s+')).firstOrNull ?? '';
      if (table.isEmpty) return;
      if (!host.loadDialogTable(table)) {
        host.echo('dialog: no table "$table" in any loaded script', window: ctx.chan);
      }
      return;
    }

    final tokens = text.split(RegExp(r'\s+')).where((part) => part.isNotEmpty).toList();
    if (tokens.isEmpty) return;
    final first = tokens.first;

    if (flags.contains('c')) {
      host.closeDialogInstance(first);
      return;
    }

    if (flags.contains('t')) {
      final instance = host.openDialogInstance(first) ??
          host.showDialogInstance(table: first, scriptId: ctx.scriptId, scriptName: ctx.scriptName);
      if (instance == null) {
        host.echo('dialog: "$first" is not loaded', window: ctx.chan);
        return;
      }
      instance.layout.title = tokens.skip(1).join(' ');
      host.dialogChanged(instance);
      return;
    }

    // `/dialog -m <name> <table>` (mIRC order) or `/dialog -m <table>`.
    // mIRC spells the two-argument form `/dialog -m <name> <table>`; a lone
    // argument is the table and the dialog keeps its block name.
    var table = first;
    String? asName;
    if (tokens.length > 1) {
      final second = tokens[1];
      if (host.loadDialogTable(second) || host.dialogTables().contains(second)) {
        asName = first;
        table = second;
      } else {
        asName = second;
      }
    }
    final instance = host.showDialogInstance(
      table: table,
      asName: asName,
      modal: flags.contains('d'),
      scriptId: ctx.scriptId,
      scriptName: ctx.scriptName,
    );
    if (instance == null) {
      host.echo('dialog: no table "$table" — run /dialog -l $table first', window: ctx.chan);
    }
  }

  /// `did -<switch> <dialog> <id> [value]`
  static void did(MslHost host, String rest, MslContext ctx) {
    var text = rest.trim();
    if (!text.startsWith('-')) return;
    final space = text.indexOf(' ');
    if (space < 0) return;
    final flags = text.substring(1, space).toLowerCase();
    text = text.substring(space + 1).trim();
    final args = text.split(RegExp(r'\s+')).where((part) => part.isNotEmpty).toList();
    if (args.length < 2) return;
    final name = args[0];
    final instance = host.openDialogInstance(name);
    if (instance == null) return;
    final control = instance.control(int.tryParse(args[1]) ?? -1);
    if (control == null) return;
    final value = args.length > 2 ? text.substring(text.indexOf(args[1]) + args[1].length).trim() : '';

    for (final flag in flags.split('')) {
      switch (flag) {
        case 'a':
          // Add: a list gains an item, an edit gains appended text.
          if (control.isList) {
            control.items = List<String>.of(control.items)..add(value);
          } else {
            control.value = control.value.isEmpty ? value : '${control.value}\n$value';
            control.text = control.value;
          }
        case 'b':
          // Check the control (radio groups clear their siblings).
          _setChecked(instance, control, true);
        case 'c':
          // Clear the list.
          control.items = <String>[];
          control.selected = -1;
        case 'd':
          // Delete the item at the given index.
          final index = (int.tryParse(value) ?? 0) - 1;
          if (index >= 0 && index < control.items.length) {
            control.items = List<String>.of(control.items)..removeAt(index);
            if (control.selected >= control.items.length) control.selected = control.items.length - 1;
          }
        case 'e':
          control.value = value;
          if (control.kind == MslControlKind.edit ||
              control.kind == MslControlKind.editMultiline ||
              control.kind == MslControlKind.combo) {
            control.text = value;
          }
        case 'i':
          // Insert at the given index: `did -i dlg id N text`.
          final parts = _splitLeadingNumber(value);
          if (parts != null) {
            final index = (parts.line - 1).clamp(0, control.items.length);
            control.items = List<String>.of(control.items)..insert(index, parts.text);
          }
        case 'k':
          _setChecked(instance, control, value != '0' && value.toLowerCase() != 'false');
        case 'r':
          // Replace the item at index N.
          final parts = _splitLeadingNumber(value);
          if (parts != null) {
            final index = parts.line - 1;
            if (index >= 0 && index < control.items.length) {
              control.items = List<String>.of(control.items)..[index] = parts.text;
            }
          }
        case 's':
          control.selected = (int.tryParse(value) ?? 1) - 1;
          if (control.selected >= 0 && control.selected < control.items.length) {
            control.value = control.items[control.selected];
          }
        case 't':
          control.text = value;
          control.value = value;
        case 'x':
          control.disabled = true;
        case 'z':
          control.disabled = false;
        case 'n':
          instance.layout.title = value;
        default:
          break;
      }
    }
    host.dialogChanged(instance);
  }

  static void _setChecked(MslDialogInstance instance, MslDialogControl control, bool checked) {
    if (control.kind == MslControlKind.radio && checked) {
      for (final other in instance.controls) {
        if (other.kind == MslControlKind.radio) other.checked = false;
      }
    }
    control.checked = checked;
  }

  // ---------------------------------------------------------------------------
  // Sockets
  // ---------------------------------------------------------------------------

  static void sock(MslHost host, String command, String rest, MslContext ctx) {
    final manager = host.scriptSockets;
    if (manager == null) {
      host.echo('script sockets are unavailable here', window: ctx.chan);
      return;
    }
    var text = rest.trim();
    var binary = false;
    var newline = false;
    while (text.startsWith('-')) {
      final space = text.indexOf(' ');
      if (space < 0) {
        text = '';
        break;
      }
      final flags = text.substring(1, space).toLowerCase();
      binary = binary || flags.contains('e') || flags.contains('b');
      newline = newline || flags.contains('n');
      text = text.substring(space + 1).trim();
    }
    final parts = text.split(RegExp(r'\s+')).where((part) => part.isNotEmpty).toList();

    switch (command) {
      case 'sockopen':
        if (parts.length < 3) {
          host.echo('usage: /sockopen [-e] <name> <host> <port>', window: ctx.chan);
          return;
        }
        final port = int.tryParse(parts[2]);
        if (port == null) return;
        manager.open(
          name: parts[0],
          host: parts[1],
          port: port,
          scriptName: ctx.scriptName,
          binary: binary,
        );
      case 'sockwrite':
        if (parts.length < 2) return;
        manager.write(parts[0], text.substring(text.indexOf(parts[0]) + parts[0].length).trim(),
            newline: newline, scriptName: ctx.scriptName);
      case 'sockread':
        // `/sockread %var` reads from the socket whose event is running;
        // `/sockread <name> %var` names it explicitly.
        final current = ctx.event?.channel ?? ctx.variable('sockname');
        var socketName = current;
        String target = '';
        if (parts.length >= 2 && manager.info(parts.first) != null) {
          socketName = parts.first;
          target = parts[1];
        } else if (parts.isNotEmpty) {
          target = parts.first;
        }
        if (socketName.isEmpty || target.isEmpty) return;
        if (target.startsWith('&')) {
          final amount = int.tryParse(parts.length > 2 ? parts[2] : '') ?? 0;
          final bytes = manager.readBytes(socketName, amount);
          if (bytes != null) ctx.setGlobal('bvar:${target.substring(1)}', '${bytes.length}');
          return;
        }
        ctx.setGlobal(target.startsWith('%') ? target.substring(1) : target,
            manager.readLine(socketName) ?? '');
      case 'sockclose':
        if (parts.isEmpty) return;
        manager.close(parts[0], scriptName: ctx.scriptName);
      case 'socklisten':
        if (parts.length < 2) {
          host.echo('usage: /socklisten <name> <port>', window: ctx.chan);
          return;
        }
        final port = int.tryParse(parts[1]) ?? 0;
        manager.listen(name: parts[0], port: port, scriptName: ctx.scriptName);
      case 'sockaccept':
        if (parts.isEmpty) return;
        manager.accept(parts[0], scriptName: ctx.scriptName);
      case 'socklist':
        host.echo(manager.describe(), window: ctx.chan);
      default:
        break;
    }
  }

  /// `/echo <window> <text>` where the window is a custom window.
  static bool echoToWindow(MslHost host, String rest) {
    final space = rest.indexOf(' ');
    if (space < 0) return false;
    final name = rest.substring(0, space);
    if (!name.startsWith('@')) return false;
    final window = host.scriptWindow(name);
    if (window == null) return false;
    window.add(rest.substring(space + 1));
    host.scriptWindowChanged(window);
    return true;
  }

  /// `/tabcomplete` — scripts can ask for the completion the composer would use.
  static List<String> tabCandidates(MslHost host, MslContext ctx) {
    final word = ctx.param(1).toLowerCase();
    final channel = ctx.param(2).isEmpty ? (ctx.chan ?? '') : ctx.param(2);
    final candidates = <String>[];
    for (final nick in host.members(channel)) {
      final bare = nick.replaceFirst(RegExp(r'^[~&@%+]+'), '');
      if (word.isEmpty || bare.toLowerCase().startsWith(word)) candidates.add(bare);
    }
    for (final channel in host.channels()) {
      if (word.isEmpty || channel.toLowerCase().startsWith(word)) candidates.add(channel);
    }
    return candidates..sort();
  }

  /// Expands the completion list a script returned from an ONTABCOMPLETE event.
  static List<String> parseCompletionList(String value) {
    if (value.trim().isEmpty) return const <String>[];
    return MslValues.splitArgs(value)
        .expand((part) => part.split(RegExp(r'\s+')))
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList(growable: false);
  }
}

enum _LineOp { add, insert, replace, delete, select }
