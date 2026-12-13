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
- [x] `menu` and `dialog` sections are parsed and ignored
- [ ] Popups, dialogs, custom windows (`/window`), `ON TAB`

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

- [x] All of the above
- [x] `*`, `?` wildcards in matchtext and channel, comma lists (`#a,#b`)
- [x] `?` as the channel field for private conversations
- [x] Several matching blocks run in file order
- [x] `/halt` stops later blocks for the same event, `/haltdef` stops Frek's own
      default (for `INPUT`, the message is not sent)
- [x] `^`-prefixed events parse and run in the same order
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
- [ ] `/dcc`, `/sock*`, `/dll`, `/run`, `/play`, `/load`, `/dialog`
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
- [ ] `$input`, `$dialog`, `$window`, `$sock`, `$dll`, `$md5`/`$sha1`,
      `$mp3`, `$insong`, `$findfile`, `$mircdir`, `$scriptline`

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
