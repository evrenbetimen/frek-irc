# Frek IRC

A desktop IRC client for people who still think IRC is the best place on the
internet, built on IRCv3 and mSL rather than on nostalgia. macOS is the reference
platform; Windows and Linux build from the same tree.

![The Frek IRC workspace](docs/images/workspace.png)

## What it is

Frek IRC connects to networks over TLS, negotiates the IRCv3 the server supports,
and keeps everything it sees in a local SQLite archive with full-text search. It
speaks mIRC scripting well enough to run the aliases, events and dialogs people
have been copying between clients for twenty years, and it draws the whole thing
in a dark, dense workspace made of hairlines rather than cards.

It is deliberately small: no Electron, no account, no telemetry, no cloud. The
archive is a file on your disk and the app works with the network it is talking
to.

## Features

**IRCv3, properly.** `server-time`, `message-tags`, `echo-message`, `batch`,
`labeled-response`, `away-notify`, `account-tag`, `extended-join`,
`multi-prefix`, `sasl`, `cap-notify`, `chathistory`, `monitor`, `setname`,
`draft/reply`, `draft/react`, `draft/read-marker` and `draft/typing`. SASL PLAIN
and EXTERNAL with 400-byte chunking. Unknown capabilities degrade silently.

**An archive, not a scrollback.** Every line and every event is persisted with
its server timestamp, msgid and reply reference, indexed with FTS5, and paged
back in. Unread and mention counts survive restarts.

**Threads from the protocol.** A thread is a message with `reply_to`, so the
structure lives in the archive itself — `draft/reply` msgids are indexed, and a
thread is a breadth-first walk over replies. Without server support a reply
degrades to an inline quote.

**mSL scripting.** `on` events, aliases, `/if` `/while` `/goto`, `/timer`,
`/write`, custom windows (`/window`, `/aline`, `/iline`, editboxes), dialogs with
real controls, sockets and `on TABCOMPLETE`. Scripts run in a sandbox capped at
200 000 steps, 500 ms and 50 outbound messages per run, sockets are off by
default behind a per-script prompt, and the per-command status lives in
[docs/msl-compatibility.md](docs/msl-compatibility.md).

**Transfers and media.** `DCC SEND` both ways with resume, progress and sane
limits; inline image and video previews from a size-capped cache; Open Graph link
cards that refuse private addresses; uploads to an endpoint you configure.

**Notifications that do not get lost.** Native banners on macOS through a small
Swift bridge, `notify-send` on Linux, a WinRT toast on Windows — and when the
system will not deliver one, the app shows it inside the window instead.

**Updates.** The About panel checks the GitHub release feed, downloads the
artefact for your platform, verifies its sha256 and only then offers to open it.

## The workspace

![A channel with a thread open and the member list](docs/images/thread.png)

The design is documented in [docs/design-2027.md](docs/design-2027.md): a rail of
network tiles, a channel column, a dense log, a member list grouped by prefix and
a thread pane that never covers the channel. Four near-black surface steps, 1px
hairlines, 6/8 px radii, one accent, tabular timestamps, and motion only where it
explains a spatial change.

At 760 dp and below the rail and channel column become a drawer, the member list
becomes a sheet, and the composer keeps the reply strip:

<p align="center">
  <img src="docs/images/compact.png" width="320" alt="The compact layout at 390 dp">
</p>

## Build and run

Flutter 3.38.5 (stable) is what CI uses.

```sh
flutter pub get
flutter run -d macos      # or: -d windows, -d linux
```

macOS needs Xcode; Windows needs Visual Studio with the C++ desktop workload;
Linux needs the usual desktop toolchain:

```sh
sudo apt-get install -y clang cmake ninja-build pkg-config libgtk-3-dev \
  liblzma-dev libstdc++-12-dev libsecret-1-dev libjsoncpp-dev
```

Release builds take the version and sha as defines, exactly as the workflow
passes them:

```sh
flutter build macos --release \
  --dart-define=FREK_VERSION=0.6.0 \
  --dart-define=FREK_BUILD=6 \
  --dart-define=FREK_GIT_SHA=$(git rev-parse HEAD)
```

Tests and analysis:

```sh
flutter analyze
flutter test --exclude-tags live   # the live suites need real networks
```

## Downloads and the unsigned-build caveat

Every release attaches an unsigned macOS `.dmg`, a Windows `.zip`, a Linux
`.tar.gz` and a `.deb`, plus an `update.json` naming each artefact's sha256.
Nothing is signed on any platform and no credentials live in this repository, so:

- **macOS** refuses the first launch: System Settings › Privacy & Security ›
  *Open Anyway*, or `xattr -dr com.apple.quarantine "/Applications/Frek IRC.app"`.
- **Windows** shows a SmartScreen warning once: *More info* › *Run anyway*.
- **Linux** needs a GTK 3 stack (the `.deb` declares its dependencies) and will
  warn about an untrusted package if you install it outside a configured repo.

[docs/releasing.md](docs/releasing.md) has the artefact names, the manifest
shape, the tag rules and how a release is cut — including how to finish one by
hand when Actions cannot run.

## Where things live

| Platform | Archive |
| --- | --- |
| macOS | `~/Library/Application Support/dev.frek.frekIrc/frek_irc/archive.sqlite` |
| Windows | `%APPDATA%\dev.frek.frekIrc\frek_irc\archive.sqlite` |
| Linux | `~/.local/share/dev.frek.frekIrc/frek_irc/archive.sqlite` |

SASL passwords go to the OS secret store (`flutter_secure_storage`: the macOS
keychain, DPAPI, or libsecret), falling back to session memory when the store is
unavailable.

## Documentation

- [docs/design-2027.md](docs/design-2027.md) — the design system and what it rejects.
- [docs/msl-compatibility.md](docs/msl-compatibility.md) — per-command mSL status.
- [docs/dcc-media-notifications.md](docs/dcc-media-notifications.md) — DCC, media and notifications.
- [docs/releasing.md](docs/releasing.md) — releases, artefacts and the update feed.

## Status

Everything above works and is exercised by the test suite (268 tests) and by CI
on all three platforms. Known gaps, stated rather than implied: the macOS window
chrome is macOS-only, the Windows toast goes through PowerShell rather than a
native plugin, in-place self-update is not implemented (the app verifies the
download and hands it to your platform), and the scriptable surface has the
limits listed in `docs/msl-compatibility.md`.

## License

MIT — see [LICENSE](LICENSE).
