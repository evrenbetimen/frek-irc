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

## CI

`.github/workflows/ci.yml` runs on every pull request and on `main`:
`flutter analyze` and `flutter test` (live suites excluded) on `macos-latest`
with Flutter 3.38.5, then a debug macOS build that uploads the `.app` as an
artifact on `main`.

## Out of scope

Message threads, DCC CHAT, scripted dialogs, mobile polish, app-store packaging
and auto-update.
