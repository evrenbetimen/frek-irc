/// Command interpreter for the supported mSL subset.
library;

import 'msl_context.dart';
import 'msl_gui_commands.dart';
import 'msl_host.dart';
import 'msl_identifiers.dart';

/// Thrown by `/goto` so the statement runner can jump to a label.
class MslJump implements Exception {
  const MslJump(this.label);

  final String label;
}

class MslCommands {
  const MslCommands._();

  static void execute(String rawLine, MslContext ctx) {
    final line = rawLine.trim();
    if (line.isEmpty) return;
    // Leading slash is optional in mSL bodies.
    final withoutSlash = line.startsWith('/') ? line.substring(1) : line;
    if (withoutSlash.isEmpty) return;
    final space = withoutSlash.indexOf(' ');
    final name = (space < 0 ? withoutSlash : withoutSlash.substring(0, space)).toLowerCase();
    final restRaw = space < 0 ? '' : withoutSlash.substring(space + 1);
    final rest = MslValues.substitute(restRaw, ctx);
    final host = ctx.runtime.host;

    ctx.tick();

    switch (name) {
      case 'say':
      case 'echomsg':
        host.sendMessage(ctx.chan ?? '', rest);
      case 'msg':
      case 'privmsg':
        ctx.output();
        _msg(host, rest);
      case 'notice':
        ctx.output();
        _msg(host, rest, notice: true);
      case 'me':
      case 'describe':
      case 'action':
        host.sendAction(ctx.chan ?? '', rest);
      case 'amsg':
        for (final channel in host.channels()) {
          ctx.output();
          host.sendMessage(channel, rest);
        }
      case 'ame':
        for (final channel in host.channels()) {
          ctx.output();
          host.sendAction(channel, rest);
        }
      case 'join':
        _join(host, rest);
      case 'part':
        _part(host, rest, ctx);
      case 'hop':
        host.hop(rest.isEmpty ? (ctx.chan ?? '') : rest.split(' ').first);
      case 'kick':
        _kick(host, rest);
      case 'mode':
        final segments = rest.split(' ');
        if (segments.length >= 2) {
          host.setMode(segments.first, segments.sublist(1).join(' '));
        }
      case 'topic':
        final space2 = rest.indexOf(' ');
        if (space2 < 0) {
          host.setTopic(ctx.chan ?? '', '');
        } else {
          host.setTopic(rest.substring(0, space2), rest.substring(space2 + 1));
        }
      case 'nick':
        if (rest.isNotEmpty) host.changeNick(rest.trim());
      case 'away':
        host.setAway(rest.isEmpty ? null : rest);
      case 'quit':
        host.quit(rest.isEmpty ? null : rest);
      case 'whois':
        if (rest.isNotEmpty) host.whois(rest.trim());
      case 'ctcp':
        _ctcp(host, rest);
      case 'invite':
        final parts = rest.split(' ');
        if (parts.length >= 2) {
          host.sendRaw('INVITE ${parts[0]} ${parts[1]}');
        }
      case 'echo':
        final body = _stripEchoFlags(rest);
        if (!MslGuiCommands.echoToWindow(host, body)) {
          host.echo(body, window: _echoWindow(rest, ctx));
        }
      case 'clear':
        final target = rest.isEmpty ? ctx.chan : rest;
        final window = target == null ? null : host.scriptWindow(target);
        if (window != null) {
          window.clear();
          host.scriptWindowChanged(window);
        } else {
          host.clearWindow(target);
        }
      case 'close':
        final target = rest.isEmpty ? ctx.chan : rest;
        final window = target == null ? null : host.scriptWindow(target);
        if (window != null) {
          host.closeScriptWindow(window.name);
        } else {
          host.closeWindow(target);
        }
      case 'window':
        MslGuiCommands.window(host, rest, ctx);
      case 'aline':
        MslGuiCommands.addLine(host, rest, ctx);
      case 'iline':
        MslGuiCommands.insertLine(host, rest, ctx);
      case 'rline':
        MslGuiCommands.replaceLine(host, rest, ctx);
      case 'dline':
        MslGuiCommands.deleteLine(host, rest, ctx);
      case 'sline':
        MslGuiCommands.selectLine(host, rest, ctx);
      case 'dialog':
        MslGuiCommands.dialog(host, rest, ctx);
      case 'did':
        MslGuiCommands.did(host, rest, ctx);
      case 'sockopen':
      case 'sockwrite':
      case 'sockclose':
      case 'socklisten':
      case 'sockaccept':
      case 'socklist':
        MslGuiCommands.sock(host, name, rest, ctx);
      case 'sockread':
        // The destination is a variable name, so it must not be expanded.
        MslGuiCommands.sock(host, name, restRaw, ctx);
      case 'tabcomplete':
        host.echo(
          MslGuiCommands.tabCandidates(host, ctx).join(' '),
          window: ctx.chan,
        );
      case 'set':
        _set(ctx, restRaw);
      case 'unset':
        _unset(ctx, restRaw);
      case 'var':
        _var(ctx, restRaw);
      case 'inc':
        _arith(ctx, restRaw, 1);
      case 'dec':
        _arith(ctx, restRaw, -1);
      case 'unsetall':
        if (rest.trim() == '*') {
          ctx.runtime.globals.clear();
        } else {
          final pattern = _globToRegExp(rest.trim());
          ctx.runtime.globals.removeWhere((key, _) => pattern.hasMatch('%$key'));
        }
      case 'halt':
        throw const MslHalt();
      case 'haltdef':
        ctx.haltDefault = true;
      case 'return':
        throw MslReturn(rest);
      case 'break':
        throw const MslBreak();
      case 'continue':
        throw const MslContinue();
      case 'goto':
        if (rest.trim().isEmpty) {
          throw const MslHalt();
        }
        throw MslJump(rest.trim());
      case 'timer':
        _timer(ctx, rest);
      case 'timers':
        ctx.runtime.listTimers();
      case 'dcc':
        final reply = host.dccCommand(
          rest.trim().split(RegExp(r'\s+')).first.toLowerCase(),
          rest.trim().split(RegExp(r'\s+')).skip(1).toList(),
        );
        if (reply.isNotEmpty) host.echo(reply);
      case 'write':
        _write(ctx, rest);
      case 'filter':
        _filter(ctx, rest);
      case 'raw':
      case 'quote':
        if (rest.isNotEmpty) {
          ctx.output();
          host.sendRaw(rest);
        }
      case 'help':
        host.echo(
          'Commands: /say /msg /notice /me /join /part /hop /kick /mode /topic /nick '
          '/away /quit /echo /amsg /ame /query /close /clear /invite /whois /ctcp '
          '/set /unset /inc /dec /var /unsetall /if /while /goto /halt /haltdef '
          '/return /timer /write /read /filter /window /aline /iline /rline /dline '
          '/sline /dialog /did /sockopen /sockwrite /sockread /sockclose /socklisten '
          '/sockaccept /socklist /tabcomplete',
          window: ctx.chan,
        );
      default:
        final alias = ctx.runtime.findAlias(name);
        if (alias != null) {
          ctx.runtime.runAlias(
            name,
            _splitParams(restRaw, ctx),
            ctx,
            channel: ctx.channel,
          );
          return;
        }
        ctx.runtime.log.add(
          MslLogLevel.warning,
          ctx.scriptName,
          'unknown command /$name',
        );
    }
  }

  static void _msg(MslHost host, String rest, {bool notice = false}) {
    final space = rest.indexOf(' ');
    if (space < 0) return;
    final target = rest.substring(0, space);
    final text = rest.substring(space + 1);
    if (notice) {
      host.sendNotice(target, text);
    } else {
      host.sendMessage(target, text);
    }
  }

  static void _join(MslHost host, String rest) {
    if (rest.trim().isEmpty) return;
    final parts = rest.split(' ');
    host.join(parts.first);
  }

  static void _part(MslHost host, String rest, MslContext ctx) {
    if (rest.trim().isEmpty) {
      host.part(ctx.chan ?? '');
      return;
    }
    final parts = rest.split(' ');
    host.part(parts.first, parts.length > 1 ? parts.sublist(1).join(' ') : null);
  }

  static void _kick(MslHost host, String rest) {
    final parts = rest.split(' ');
    if (parts.length < 2) return;
    host.kick(parts[0], parts[1], parts.length > 2 ? parts.sublist(2).join(' ') : null);
  }

  static void _ctcp(MslHost host, String rest) {
    final parts = rest.split(' ');
    if (parts.length < 2) return;
    host.sendCtcp(
      parts[0],
      parts[1].toUpperCase(),
      parts.length > 2 ? parts.sublist(2).join(' ') : null,
    );
  }

  static String _stripEchoFlags(String rest) {
    var text = rest;
    while (text.startsWith('-')) {
      final space = text.indexOf(' ');
      if (space < 0) return '';
      text = text.substring(space + 1);
    }
    return text;
  }

  static String? _echoWindow(String rest, MslContext ctx) {
    if (!rest.startsWith('-')) return ctx.chan;
    final match = RegExp(r'-[a-z]*\s+([^\s]+)\s').firstMatch(rest);
    return match?.group(1) ?? ctx.chan;
  }

  // The variable name is never expanded: only the value is substituted.

  static void _set(MslContext ctx, String raw) {
    final rest = raw.trim();
    final space = rest.indexOf(' ');
    if (space < 0) {
      if (rest.startsWith('%')) ctx.setGlobal(rest.substring(1), '');
      return;
    }
    final name = rest.substring(0, space).trim();
    if (!name.startsWith('%')) return;
    final value = MslValues.substitute(rest.substring(space + 1), ctx).trim();
    ctx.setGlobal(name.substring(1), value);
  }

  static void _unset(MslContext ctx, String raw) {
    final name = raw.trim();
    if (!name.startsWith('%')) return;
    final key = name.substring(1);
    ctx.unset(key);
    ctx.unset(key, global: true);
  }

  static void _var(MslContext ctx, String raw) {
    final text = raw.trim();
    final equals = text.indexOf('=');
    if (equals > 0 && !text.startsWith('=')) {
      final name = text.substring(0, equals).trim();
      final value = MslValues.substitute(text.substring(equals + 1), ctx).trim();
      if (name.startsWith('%')) ctx.setLocal(name.substring(1), value);
      return;
    }
    final space = text.indexOf(' ');
    if (space < 0) {
      if (text.startsWith('%')) ctx.setLocal(text.substring(1), '');
      return;
    }
    final name = text.substring(0, space).trim();
    final value = MslValues.substitute(text.substring(space + 1), ctx).trim();
    if (name.startsWith('%')) ctx.setLocal(name.substring(1), value);
  }

  static void _arith(MslContext ctx, String rest, int direction) {
    final parts = rest.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty) return;
    final name = parts.first;
    if (!name.startsWith('%')) return;
    final delta = parts.length > 1 ? (int.tryParse(parts[1]) ?? 1) : 1;
    final current = int.tryParse(ctx.variable(name.substring(1))) ?? 0;
    final next = current + direction * delta;
    if (ctx.locals.containsKey(name.substring(1).toLowerCase())) {
      ctx.setLocal(name.substring(1), '$next');
    } else {
      ctx.setGlobal(name.substring(1), '$next');
    }
  }

  static void _timer(MslContext ctx, String rest) {
    final parts = rest
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) {
      ctx.runtime.log.add(
        MslLogLevel.warning,
        ctx.scriptName,
        'timer needs a name, count and interval',
      );
      return;
    }
    var index = 0;
    var name = 'timer';
    if (int.tryParse(parts[0]) == null) {
      name = parts[0];
      index = 1;
    }
    // `/timer name off` stops a running timer.
    if (index < parts.length && parts[index].toLowerCase() == 'off') {
      ctx.runtime.cancelTimer(name);
      return;
    }
    if (parts.length < index + 3) {
      ctx.runtime.log.add(
        MslLogLevel.warning,
        ctx.scriptName,
        'timer needs a name, count and interval',
      );
      return;
    }
    final repetitions = int.tryParse(parts[index]) ?? 1;
    final interval = int.tryParse(parts[index + 1]) ?? 1;
    final command = parts.skip(index + 2).join(' ');
    if (command.isEmpty) {
      // `/timer name off` stops it.
      ctx.runtime.cancelTimer(name);
      return;
    }
    ctx.runtime.scheduleTimer(
      name: name,
      repetitions: repetitions,
      seconds: interval,
      command: command,
      ctx: ctx,
    );
  }

  static void _write(MslContext ctx, String rest) {
    var text = rest.trim();
    var append = false;
    var clear = false;
    while (text.startsWith('-')) {
      final space = text.indexOf(' ');
      if (space < 0) return;
      final flags = text.substring(0, space);
      if (flags.contains('a')) append = true;
      if (flags.contains('c')) clear = true;
      text = text.substring(space + 1).trim();
    }
    final space = text.indexOf(' ');
    if (space < 0) {
      ctx.runtime.host.writeScriptFile(text, '', clear: clear);
      return;
    }
    final file = text.substring(0, space);
    final body = text.substring(space + 1);
    final ok = ctx.runtime.host.writeScriptFile(file, body, append: append, clear: clear);
    if (!ok) {
      ctx.runtime.log.add(MslLogLevel.warning, ctx.scriptName, 'cannot write $file');
    }
  }

  static void _filter(MslContext ctx, String rest) {
    // `/filter -ff in.txt out.txt [wildcard]` and `/filter -x` are the shapes
    // real scripts use; only plain text files under the script directory work.
    final tokens = rest.trim().split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    final files = tokens.where((t) => !t.startsWith('-')).toList();
    if (files.length < 2) {
      ctx.runtime.log.add(MslLogLevel.warning, ctx.scriptName, 'filter needs an input and output file');
      return;
    }
    final input = ctx.runtime.host.readScriptFile(files[0]);
    if (input == null) return;
    final needle = files.length > 2 ? files[2] : '*';
    final pattern = _globToRegExp(needle);
    final kept = input
        .split('\n')
        .where((line) => line.trim().isNotEmpty && pattern.hasMatch(line))
        .join('\n');
    ctx.runtime.host.writeScriptFile(files[1], kept, clear: true);
  }

  static List<String> _splitParams(String raw, MslContext ctx) {
    final substituted = MslValues.substitute(raw, ctx);
    // A lone unquoted value stays one parameter so `/alias foo bar` sees "bar".
    return substituted.trim().isEmpty ? const <String>[] : substituted.trim().split(RegExp(r'\s+'));
  }

  static RegExp _globToRegExp(String pattern) {
    final buffer = StringBuffer('^');
    for (final char in pattern.split('')) {
      if (char == '*') {
        buffer.write('.*');
      } else if (char == '?') {
        buffer.write('.');
      } else {
        buffer.write(RegExp.escape(char));
      }
    }
    buffer.write(r'$');
    return RegExp(buffer.toString(), caseSensitive: false);
  }
}
