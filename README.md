# Frek IRC

A modern, IRCv3-native desktop IRC client — the 2027 successor to mIRC, built
with Flutter. Phase 1 is a complete vertical slice: it connects to a live
network over TLS, negotiates capabilities and SASL, archives every message in a
local SQLite/FTS5 store, and gives you a three-pane macOS workspace to read it
in.

## What is in Phase 1

**Engine (`lib/irc/`, pure Dart, no Flutter imports)**

- TCP + TLS transport on 6697 by default, with real certificate validation and
  an explicit per-network opt-out for self-signed certificates.
- IRCv3 message codec: full message-tag parsing and escaping, prefix and
  parameter handling, formatter for outbound lines.
- CAP 302 negotiation for `server-time`, `message-tags`, `echo-message`,
  `batch`, `labeled-response`, `away-notify`, `account-tag`, `extended-join`,
  `multi-prefix`, `sasl`, `cap-notify`, `chathistory`, `monitor`, `setname`,
  `draft/reply`, `draft/react`, `draft/read-marker` and `draft/typing`. Unknown
  capabilities degrade silently; NAKs and missing support never break the
  handshake.
- SASL PLAIN and EXTERNAL, with 400-byte `AUTHENTICATE` chunking.
- ISUPPORT parsing (PREFIX, CHANTYPES, CHANMODES, CASEMAPPING, NETWORK, …),
  NICK/USER/PING-PONG, JOIN/PART/QUIT/KICK/NICK/MODE/TOPIC/PRIVMSG/NOTICE,
  TAGMSG (typing, reactions, read markers), CTCP ACTION/VERSION/PING/TIME,
  batch-aware history detection, and away/account tracking.
- Automatic reconnect with exponential backoff and jitter, rejoin handled by the
  application layer.
- A typed event stream (`IrcEvent` subclasses) and a transport interface, so the
  whole protocol stack is testable against a fake transport — and a Rust core
  can be dropped in behind the same interface later.

**Archive (`lib/data/`)**

- drift + SQLite with an FTS5 index over `text`, `nick` and `target`, maintained
  by triggers.
- Every chat line and event line is persisted with server-time timestamps,
  batch/history flags, msgids and reply references.
- Unlimited scrollback with paged loading, per-target read markers, unread and
  mention counts that survive restarts.

**UI (`lib/ui/`)**

- Three panes: network/channel sidebar with unread and mention badges, chat view
  with day dividers, per-nick colours and dense event lines, and a member list
  with prefixes and away state.
- Topic bar, unread/typing indicators, and a composer with multi-line editing,
  arrow-up history, nick completion (Tab), IRC formatting toolbar and rendered
  bold/italic/underline/colour.
- ⌘K command palette over networks, channels and full-text archive search.
- Custom macOS window chrome: content runs under a transparent title bar, the
  traffic lights float over the sidebar, dark appearance is forced.
- Material 3 dark theme with SF Pro typography and a hand-tuned palette.

## Running

```sh
flutter pub get
flutter run -d macos
```

The first launch seeds a Libera.Chat network (TLS, port 6697) with `#frek-irc`
and `#flutter`, and auto-connects. Add or edit networks from the sidebar: host,
port, TLS, self-signed opt-out, nick/alt nick, SASL account + mechanism (the
password goes to the macOS keychain), auto-connect and auto-join channels.

## Commands in the composer

`/join /part /hop /msg /query /me /notice /nick /topic /away /quit /raw /whois
/kick /invite /clear /close /monitor /dcc /help`, plus any alias your mSL
scripts define.

## Testing

```sh
flutter test          # offline suite: parser, CAP, SASL, events, archive, FTS,
                      # mSL, DCC, media, notifications
flutter analyze
```

The live network test is tagged and skipped by default:

```sh
flutter test --tags live --run-skipped test/live/live_connect_test.dart
```

It registers on `irc.libera.chat:6697`, joins `#frek-irc` and `#flutter`, sends
a message and asserts on its own `echo-message` echo plus an inbound message
from `#flutter`, printing the full protocol log.

## Where things live

- Archive: `~/Library/Application Support/dev.frek.frekIrc/frek_irc/archive.sqlite`
- SASL passwords: macOS keychain (falls back to session memory if the keychain
  is unavailable, e.g. an unsigned debug build)

## Phase 2 — mSL scripting

`.mrc` scripts run in a sandboxed interpreter: `on` events, aliases, `/if`
`/while` `/goto`, `/timer`, `/write`, and the identifier set listed in
[docs/msl-compatibility.md](docs/msl-compatibility.md). Scripts are edited in the
Scripts page (`</>` in the sidebar or ⌘⇧S), stored in the archive, and every run
is capped at 200 000 steps, 500 ms, 20 000 loop iterations and 50 outbound
messages so a runaway script cannot hang the client or flood a channel.

## Phase 3 — transfers, media, notifications

- **DCC** (`lib/dcc/`): active and reverse `DCC SEND`, resume via
  `DCC RESUME`/`DCC ACCEPT`, progress/speed/ETA in the Transfers panel,
  sanitised filenames, size and rate guards, writes confined to the download
  folder. `/dcc send|get|list|close` works in the composer and in scripts.
- **Media** (`lib/media/`): inline image and video thumbnails from a size-capped
  disk cache, Open Graph link cards with a timeout and no private-address
  fetches, and uploads to a configurable https endpoint from the attach button,
  `⌘⇧V` or a dropped file.
- **Notifications** (`lib/notify/` + a small Swift bridge): native macOS banners
  for mentions and private messages, click-to-focus, per-network mute,
  do-not-disturb and a dock badge. Preferences live behind ⌘, .

See [docs/dcc-media-notifications.md](docs/dcc-media-notifications.md) for the
handshake details and what could only be verified by hand.

## Phase 4 — threads, compact layout, packaging

- **Threads**: a reply is a message with `reply_to` set, so thread structure
  lives in the archive itself — no second table, and `draft/reply` msgids are
  indexed (`messages_reply`) so a thread is a breadth-first walk over replies.
  Right-click a line for *Reply* / *Open thread* / *Copy text*; the composer
  shows a reply strip, the reply carries a quoted block that jumps to the
  original (and says "original unavailable" when the root is not archived), and
  the thread pane keeps the root plus every reply beside its own composer.
  Without `draft/reply` on the server the reply degrades to an inline quote.
  Esc cancels a draft, closes a thread, then the palette.
- **Compact layout** at ≤760 dp: the sidebar becomes a drawer behind the header
  hamburger, members move into a bottom sheet, timestamps shorten and the nick
  gutter drops, the composer pins itself to the safe area, and the palette goes
  full screen. Everything above 760 dp keeps the three-pane desktop layout.
- **Packaging** (`lib/app_info.dart`, `lib/update/update_service.dart`,
  `tool/generate_icon.swift`): the version, build number and git sha come in as
  `--dart-define`s and show in the About panel — the ⓘ button in the sidebar
  footer — alongside the unsigned-build note. The panel checks
  GitHub Releases, downloads the DMG, verifies its sha256 and only then offers
  to open it. A first run shows a welcome screen whose primary action joins
  Libera.Chat `#frek-irc` in one click.
- **Releases** (`.github/workflows/release.yml`): tag `v<version>` to build,
  test, package an unsigned DMG, write `update.json` and publish both to the
  GitHub Release. See [docs/releasing.md](docs/releasing.md).

## Phase 5 — the scriptable surface

- **Custom windows** (`/window`, `/aline` `/iline` `/rline` `/dline` `/sline`,
  `/echo @win`): `-l` listboxes and `-e` editboxes rendered as panels in the
  workspace, listed under *Script windows* in the sidebar. An editbox submission
  fires `on INPUT:@win`, and `$window()` exposes title, geometry, line count,
  selection and edit contents.
- **Dialogs**: `dialog name { … }` blocks parse into real controls (text, edit,
  multiline edit, button, check, radio, list, combo, box, tab, icon, link,
  progress), `/dialog -l|-m|-d|-t|-c` loads and shows them, `did` drives them, and
  `$dialog`/`$did`/`$didname` read them back. `on *:DIALOG:name:sclick|edit|init|close`
  fires with the control id in `$1`. A modal dialog cannot be dismissed by
  clicking outside it and is force-closed after two minutes, so a script can
  never pin the app.
- **Sockets**: `/sockopen -e`, `/sockwrite [-n]`, `/sockread`, `/sockclose`,
  `/socklisten`, `/sockaccept` with `on SOCKOPEN|SOCKREAD|SOCKWRITE|SOCKCLOSE|SOCKLISTEN`.
  **Off by default**: the first socket a script opens stops on a prompt naming
  the script, and Preferences › Scripts has the master switch, the live list of
  open sockets, a kill switch per socket, and *Ask every script again*. Answers
  last for the session only, and nothing opens until you allow that script. TCP
  only, and listeners bind loopback.
- **ONTAB**: `on TABCOMPLETE` can replace the composer's completion list; the
  built-in list is channel members plus the channels you are on.

`docs/msl-compatibility.md` carries the per-command, per-identifier status.

## CI

`.github/workflows/ci.yml` runs on every pull request and on `main`:
`flutter analyze` and `flutter test` (live suites excluded) on `macos-latest`
with Flutter 3.38.5, then a debug macOS build that uploads the `.app` as an
artifact on `main`.

## Out of scope

DCC CHAT, scripted dialogs, ONTAB and socket scripting, bouncer work, app-store
distribution, and Windows/Linux release packaging (both still compile).
