# DCC transfers, media and notifications

Phase 3 adds file transfer, inline media and native notifications. Everything
here is off-network-testable except real NAT traversal, which is called out at
the end.

## DCC

`lib/dcc/` implements the SEND/RESUME handshake with injectable channels:

| Path | Handshake |
| --- | --- |
| Active send | You listen on an ephemeral port and offer `DCC SEND <file> <ip> <port> <size>`; the peer connects and you stream. |
| Active receive | You connect to the offered address and write to the download folder, acknowledging every 16 KB with a 4-byte big-endian cumulative count. |
| Reverse send (`/dcc send -r`) | You offer port `0` with a token; the receiver listens and answers with its own `DCC SEND`; you dial back and stream. This is the path that works behind NAT. |
| Reverse receive | An offer with port `0` makes Frek listen, answer with its own port and the offer's token, then receive. |
| Resume | The receiver compares the partial file with the offered size and sends `DCC RESUME <file> <port> <position>`; the sender answers `DCC ACCEPT` and both sides continue from that offset. |

Guards:

- File names are sanitised: directories stripped, control characters replaced,
  leading dots removed, length capped, and collisions get a `-1` suffix.
- Writes only ever go to the configured download folder.
- Offers larger than the size limit (default 512 MB) are refused before a socket
  opens, and the receiver refuses to write past the offered size.
- An optional bytes-per-second cap throttles both directions.

Commands in scripts and the composer: `/dcc send [-r] <nick> <file>`,
`/dcc get <nick> <file>`, `/dcc list`, `/dcc close [id|all]`.

## Media

- `lib/media/link_preview.dart` classifies URLs, refuses private, loopback and
  `.local` hosts, and reads Open Graph tags with a timeout and a 256 KB cap.
- `lib/media/media_cache.dart` downloads thumbnails once into
  `Application Support/frek/media-cache`, evicting oldest files past the budget
  and refusing single files larger than 12 MB.
- `lib/media/uploader.dart` POSTs multipart form data to an https endpoint
  (0x0.st compatible), validates the returned URL, and is disabled until an
  endpoint is configured in Preferences.
- The composer uploads from the attach button, `⌘⇧V` (clipboard image) or a
  file dropped on the window, and inserts the returned URL at the caret.

## Notifications

- `lib/notify/notification_service.dart` talks to the Swift bridge in
  `macos/Runner/AppDelegate.swift`.
- Mentions and private messages notify; the click payload (`networkId|target`)
  selects the right channel. Per-network mute, do-not-disturb and the dock badge
  live in Preferences.
- Nothing is requested for the currently selected window.

## What was verified by hand

Automated coverage: the handshake, resume, reverse and cancel paths run against
in-memory channels that behave like sockets (`test/dcc/`); Open Graph parsing,
private-address refusal, cache caps and eviction, upload endpoint validation and
multipart bodies run against a local HTTP server (`test/media/`); notification
payloads, click routing and dock badges run against a mocked method channel
(`test/notify/`).

Not covered automatically, because they need two real hosts:

- A live transfer between two machines behind different NATs using reverse DCC.
- A real upload to a public 0x0.st instance (the tests use a local server).
- A delivered macOS notification banner (the bridge compiles and the channel is
  exercised with mocks; the banner itself needs a user-granted permission).

The app was built and launched after these landed; the surfaces are rendered in
`renders/HOME-24/05-transfers.png`, `06-preferences.png` and `07-preview.png`,
rendered from the real widget tree because this machine refuses pointer and
keyboard input to a frontmost Frek IRC.
