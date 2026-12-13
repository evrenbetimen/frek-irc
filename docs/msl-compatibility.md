# mSL compatibility

Frek runs mIRC-style `.mrc` scripts through a sandboxed interpreter: a script can
send the same messages you could type, but it cannot touch the network, the
filesystem outside its own script folder, or the UI thread. Everything below
runs today; anything unchecked is either unsupported or intentionally ignored.

Scripts live in the app, not on disk: **Scripts** (the `</>` button in the sidebar)
lists them, edits them in a monospace pane, and saves them into the archive
database. `/write` and `$read` keep plain-text files under the app support
directory in `script-files/`.

## Structure

- [x] `on <level>:<event>:<matchtext>:<matchchan>:<body>` event blocks, with
      `{ ... }` blocks or a one-line body
- [x] `alias name { ... }` and `alias -l name body`
- [x] `;` comment lines and `,` line continuation
- [x] `{ }` nesting, `|` command separator (pipes inside parentheses are safe)
- [x] Bare lines outside any section run once as an `on START` block
- [x] `dialog name { … }` tables are parsed into controls (see Dialogs)
- [x] Custom windows (`/window`, `/aline` …) and `on TABCOMPLETE`
- [ ] Popup `menu` sections (parsed and ignored), `$style`-driven menus
- [ ] Picture windows, MDI children, DLLs — never, by design

## Events

| Event | Fields |
| --- | --- |
| `TEXT` | matchtext and channel; `$1-` is the message |
| `ACTION` | matchtext and channel |
| `NOTICE` | matchtext and channel |
| `INPUT` | typed composer text, before it is sent |
| `JOIN` | channel |
| `PART` | channel |
| `QUIT` | no fields |
| `NICK` | no fields; the new nick is `$1` |
| `KICK` | channel; `$2` is the victim |
| `MODE` | channel |
| `TOPIC` | channel |
| `CONNECT` | no fields; `$1` is the server, `$2` the port |
| `DISCONNECT` | no fields |
| `START` | runs when scripts are loaded |
| `OPEN` | a channel you joined |
| `TABCOMPLETE` | `$1` is the word being completed, `$2` the window |
| `DIALOG` | `$1` is the control id, `$2` the dialog name; the header is `on *:DIALOG:<name>:<sclick\|edit\|init\|close>` |
| `SOCKOPEN` | `$1` is the remote, `$2` the socket name (from the header) |
| `SOCKREAD` | `$1` is the line that arrived; read it with `/sockread %var` |
| `SOCKWRITE` | `$1` is what the script just wrote |
| `SOCKCLOSE` | `$1` is why the socket closed |
| `SOCKLISTEN` | `$1` is the peer address, `$2` the listening port |

- [x] All of the above
- [x] `*`, `?` wildcards in matchtext and channel, comma lists (`#a,#b`)
- [x] `?` as the channel field for private conversations
- [x] Several matching blocks run in file order
- [x] `/halt` stops later blocks for the same event, `/haltdef` stops Frek's own
      default (for `INPUT`, the message is not sent)
- [x] `^`-prefixed events parse and run in the same order
- [x] `SOCKOPEN`, `SOCKREAD`, `SOCKWRITE`, `SOCKCLOSE`, `SOCKLISTEN`
- [x] `DIALOG` with the four sub-events above
- [ ] `ON SNOTICE`, `ON WALLOPS`, `ON CTCP`, `ON *` catch-all levels beyond
      level 1 (levels other than `1` and `*` never fire)
- [ ] Numeric events (`ON 001`) and raw `RAW` events

## Control flow

- [x] `/if` / `/elseif` / `/else`, including one-line `{ ... }` bodies
- [x] `==`, `!=`, `<`, `>`, `<=`, `>=`, `&&`, `||`, `!`, parentheses
- [x] `isnum`, `isalpha`, `isletter`, `isin`, `iswm`, `ison`, `isop`,
      `ischannel`, `istopic` and their `!` negations
- [x] `/while`, `/goto` labels, `/break`, `/continue`, `/return`
- [x] `/halt`, `/haltdef`
- [x] Alias recursion is capped at 32 levels

## Commands

- [x] `/say`, `/msg`, `/notice`, `/me`, `/describe`, `/action`, `/amsg`, `/ame`
- [x] `/join`, `/part`, `/hop`, `/kick`, `/mode`, `/topic`, `/nick`, `/away`, `/invite`
- [x] `/whois`, `/ctcp`, `/quit`, `/raw`, `/quote`
- [x] `/echo` (with `-a`/window flags), `/clear`, `/close`
- [x] `/set`, `/unset`, `/var`, `/inc`, `/dec`, `/unsetall`
- [x] `/timer name count seconds command`, `/timer name off`, `/timers`
- [x] `/write [-a|-c] file text`, `/filter` (plain text files in the script folder)
- [x] Calling your own aliases as commands, with `$1-` parameters
- [x] `/window`, `/aline`, `/iline`, `/rline`, `/dline`, `/sline`
- [x] `/dialog -l|-m|-d|-t|-c`, `did -a|-b|-c|-d|-e|-i|-k|-n|-r|-s|-t|-x|-z`
- [x] `/sockopen`, `/sockwrite`, `/sockread`, `/sockclose`, `/socklisten`,
      `/sockaccept`, `/socklist`, `/tabcomplete`
- [ ] `/dll`, `/run`, `/play`, `/load`, `/./` dot commands
- [ ] `/dialog -o|-w|-s|-f|-age` and `did -g|-h|-j|-l|-m|-o|-u|-v|-y` switches
- [ ] `/timer` with `-o`/`-r` flags and fractional intervals of sub-second size
- [ ] `$nick()`-style address book, `/ignore`, `/auto-join` groups

## Variables

- [x] `%name` globals via `/set`, `%name` in text, `$null` for unset ones
- [x] `&name` locals set by `$regsub` and `/var` within one run
- [x] `/unset %name` and `/unsetall`
- [ ] Variables stored in `mirc.ini` equivalents — Frek keeps them in memory for
      the session

## Identifiers

- [x] Parameters: `$0`, `$1` … `$N`, `$1-`
- [x] Context: `$me`, `$nick`, `$chan`, `$target`, `$network`, `$server`,
      `$port`, `$address`, `$site`, `$host`, `$active`, `$comchan`
- [x] Strings: `$len`, `$left`, `$right`, `$mid`, `$pos`, `$remove`, `$replace`,
      `$replaceex`, `$strip`, `$count`, `$upper`, `$lower`
- [x] Tokens: `$gettok`, `$addtok`, `$remtok`, `$reptok`, `$sorttok`, `$istok`
      (delimiters may be given as a character or its code)
- [x] Channels and users: `$chan(n).topic`, `$chan(#chan).topic`,
      `$nick().account`, `$mode(#chan)`, `$ial`, `$ialchan`
- [x] Time: `$time`, `$date`, `$ctime`, `$duration`
- [x] Numbers: `$rand`, `$r`, `$abs`, `$calc` (`+ - * / %`, parentheses)
- [x] Logic: `$iif(condition,a,b)`, `$true`, `$false`, `$null`
- [x] Text: `$eval`, `$+(...)`, `$chr`, `$asc`
- [x] Regex: `$regex`, `$regsub(text,pattern,replacement,&var)`
- [x] Files: `$read(file[,N])` inside the script folder
- [x] Formatting: `$color(n)`, `$style(n)`
- [x] Unknown identifiers expand to `$null` and log one warning per name
- [x] Windows: `$window()`, `$window(name)` and `.title .type .lines .x .y .w .h
      .lb .listbox .editbox .hidden .minimized .state .sel .seltext .edit .nick
      .lbtext .wid .cid`
- [x] Dialogs: `$dialog()`, `$dialog(name)` and `.title .table .x .y .w .h .modal
      .active .focus`; `$did(dialog,id)` and `.text .lines .state .checked .sel
      .selstart .selend .seltext .list .enabled`; `$didname(dialog,id)`
- [x] Standard buttons: `$ok`, `$cancel`, `$close`, `$okcancel`, `$yesno`,
      `$yesnocancel`, `$retrycancel`, `$abortretryignore`
- [x] Sockets: `$sock(name)` and `.sent .rcvd .status .port .ip .binary .listen`,
      `$sock(0)`, `$sockname`, `$sockbr`
- [ ] `$input`, `$dll`, `$md5`/`$sha1`, `$mp3`, `$insong`, `$findfile`,
      `$mircdir`, `$scriptline`, `$dialog().ok`/`.cancel` result values

## Custom windows

`/window` opens a panel inside the workspace, listed under **Script windows** in
the sidebar and rendered in the main pane when selected.

- [x] `-l` listbox (default) and `-e` editbox, `-h` hidden, `-z` minimized,
      `-o` open and focus, `-c` close, `-t` (accepted, no title-bar analogue)
- [x] `-k<nick>` association, `[x y w h]` geometry and a title string
- [x] `/aline`, `/iline`, `/rline`, `/dline`, `/sline`, `/echo @win text`,
      `/clear @win`, `/close @win`
- [x] `on *:INPUT:@win:` fires when the person presses Enter in an editbox
- [ ] Toolbars, switchbars, listbox icons and per-line colours are dropped: the
      line text is kept as-is

## Dialogs

A `dialog` block becomes a real panel: the layout is read from the block's own
geometry, with one dialog base unit drawn as 0.75 logical pixels
(`kMslDialogUnit`) so a table tuned on mIRC keeps mIRC-like proportions. Geometry
and the in-dialog type scale together, and a panel grows when a label needs more
room than the block declared, so text is never clipped to an initialism.

- [x] Parsed controls: `text`, `edit`, `editbox`/`multiedit`, `button`, `check`,
      `radio`, `list`, `combo`, `box`, `tab`, `icon`, `link`, `progress`,
      `scroll` (rendered empty)
- [x] `title`, `size`, `option dbu|pixels` (both accepted; coordinates are dbu)
- [x] `/dialog -l` loads a table from the loaded scripts, `-m` shows it,
      `-d` marks it modal, `-t` retitles, `-c` closes
- [x] `did` switches `-a -b -c -d -e -i -k -n -r -s -t -x -z`
- [x] `on *:DIALOG:<name>:<sclick|edit|init|close>` with `$1` = control id
- [x] The common button constants expand as labels
- [ ] Tab-page switching, `menu` sections, drag/drop on lists, `$dialog().ok`
- Modal dialogs never block the interpreter: the script keeps running, the
  dialog cannot be dismissed by clicking outside it, and after two minutes it is
  closed for you and the reason is logged.

## Sockets

Network access is gated twice: **Preferences › Scripts › Allow scripts to open
network connections** is off by default, and each script asks once per session
before its first socket. Both answers are visible in Preferences, which also
lists every open socket with a kill button.

- [x] `/sockopen [-e] <name> <host> <port>` — TCP only, with a 15 s connect timeout
- [x] `/sockwrite [-n] <name> <text>`, `/sockread [<name>] %var` (and `&bin` for
      binary sockets), `/sockclose <name>`, `/socklist`
- [x] `/socklisten <name> <port>` binds `127.0.0.1`, `/sockaccept <name>` serves
      the next queued connection
- [x] A handler that does not call `/sockread` stops the event pump instead of
      spinning
- [ ] UDP (`/sockudp`), the `file://` protocol, TLS on script sockets, proxies

## Sandbox

Every event and alias call runs against a budget so a bad script cannot hang
the client or flood a channel:

| Limit | Value |
| --- | --- |
| Interpreter steps | 200 000 |
| Wall-clock time | 500 ms |
| Loop iterations | 20 000 |
| Outbound messages | 50 |
| Alias call depth | 32 |
| Live timers | 32 |

When a budget runs out the run stops, the event is abandoned and the reason
appears in the Scripts debug log. Scripts never block the UI thread beyond that
budget, and a crash inside a script is caught and logged instead of propagating.

## Deliberate differences from mIRC

- Levels are cosmetic: Frek has no user levels, so only `1` and `*` fire.
- `$nick` is whoever triggered the event; there is no `$nick(#chan,N)` address
  book form.
- Variables and aliases are per-run/per-network rather than stored in `mirc.ini`.
- Timers stop when the app quits or scripts reload.
- `$read` and `/write` only see `script-files/` next to the archive database.
- Modal dialogs do not suspend the script: there is no blocking `$dialog()` wait,
  and a modal left open for two minutes is closed with a logged warning.
- Script sockets are TCP only, bound to loopback when listening, and every
  permission answer is per session — restarting the app asks again.
