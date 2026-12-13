# Frek IRC — the 2027 workspace

Phase 7 asks for a Discord-shaped workspace that reads as *2027* rather than as a
dark Material app with rounded cards. The rule that shaped every decision here:
**Discord's bones, none of its skin.** The structure is familiar on purpose —
rail, channel column, log, member list, composer — because that structure is
what makes a chat client fast to use. Everything above it (colour, depth, type,
motion) had to earn its place.

This document is the brief for the implementation in step 2, and the record of
what was considered and thrown away.

## Tokens

`lib/ui/design/tokens.dart` is the single source. No screen may write a hex
value, a radius or a duration.

| Layer | Token | Value | Used for |
| --- | --- | --- | --- |
| Surface 1 | `canvas` | `#0B0D10` | message log, window background |
| Surface 0 | `rail` | `#08090B` | the far-left rail, one step *below* canvas |
| Surface 2 | `panel` | `#0E1116` | channel column, member list, thread pane |
| Surface 3 | `raised` | `#11151A` | headers, composer, hovered rows |
| Surface 4 | `overlay` | `#161B21` | palette, menus, tooltips |
| Line | `hairline` | `#FFFFFF14` | 1px borders, dividers |
| Line | `hairlineStrong` | `#FFFFFF24` | hover/pressed borders, chips |
| Text | `text` | `#ECEEF2` | 16.8:1 on canvas |
| Text | `textSecondary` | `#A0A8B4` | 8.1:1 on canvas, 7.2:1 on overlay |
| Text | `textTertiary` | `#7C8592` | 5.2 / 4.9 / 4.6 on canvas / raised / overlay — AA everywhere |
| Accent | `accent` | `#5EEAD4` | mint, kept from Phases 1–6; self-nick, focus, primary action |
| State | `mention` `#F6B85C`, `danger` `#F87C7C`, `online` `#57D98C` | | meaning only |

Depth comes from those surface steps and 1px lines, not from shadows: nothing in
the design has a drop shadow, and there is exactly one gradient in the whole
system — a 24px fade at the top of a scrolled log that says "this scrolls" and
disappears at the top of the history.

**Geometry.** 6px radius on controls, 8px on panels and popovers, 4px on badges,
fully rounded on counts. Spacing is an 8pt grid (`2/4/6/8/12/16/24/32`) with a
26px channel row and a 30px message minimum height. Rail 64, channel column 232,
member list 224, thread pane 340 — the same proportions the app already has, so
the compact breakpoint at 760 dp still holds.

**Type.** One family (SF Pro / Inter fallback) at 11.5 / 13 / 13.5 / 15 / 17 / 22
/ 28. The log body is 13.5 at 1.5 line height: dense enough that a thousand-line
channel still reads as a conversation, loose enough that two-line messages do not
merge. Timestamps, member counts and unread badges use tabular figures, so a
column of numbers does not shimmer as it updates.

**Motion.** 120 ms for hover and focus, 160 ms for a panel or popover, 180 ms for
a deliberate move (rail selection, an unread pill settling), always
`easeOutCubic`. The log never animates, and every duration collapses to zero
under Reduce Motion.

## The five surfaces

**Rail.** One tile per network in its own muted hue from a fixed set of twelve
(the same twelve as the nick palette, so a colour means one thing in the whole
app). The selected tile carries a 3px light bar on the window edge, not a badge;
unread is a 6px white dot, mentions a count pill in amber, a dropped connection a
red dot. Direct messages and the add-network and preferences affordances sit at
the bottom, away from the networks.

**Channel column.** Workspace header with a live connection dot, a filter field
that doubles as "jump to" (⌘K), then collapsible `CHANNELS`, `THREADS` and
`SCRIPT WINDOWS` sections with counts. Rows are 26px, full-bleed inside a 6px
radius, and hover replaces the unread dot with a "more" affordance in the same
place so nothing shifts. Empty sections say what will appear there rather than
rendering as a blank gap. The footer is you: nick, presence, and the audio
toggles that mean the same thing in every chat client people already know.

**Message view.** A 48px header with `# channel`, the topic inline behind a
hairline, member count, search, pins and overflow. The log keeps the classic IRC
rhythm: avatar gutter on the left, nick in its own hue, tabular timestamp, then
the text — grouped messages drop the avatar and nick line so a conversation reads
as paragraphs. Day dividers are subtitles with a hairline running off to the
right; the unread boundary is a 1px amber rule with a `NEW` label. Hovering a
message floats reply / thread / react / more in a small overlay chip in the top
right *of that row*, so the log is clean until you point at it.

**Member list.** Grouped by prefix (`OPS`, `VOICE`, `MEMBERS`) with counts. Away
members drop to tertiary grey rather than getting an icon, accounts carry one
small verified mark, ops a thin `op` outline. 24px avatar, 32px row — calmer than
the log, because it is a reference, not a feed.

**Thread pane.** 340px, hairline left edge, the root message pinned above a
`3 REPLIES` rule so the context never scrolls away, replies at 12.5px, and a
composer that says "Reply in thread". It never covers the channel: the log stays
visible and keeps its width minus the pane.

**Palette (⌘K).** 620px overlay, one search field with a visible caret, results
grouped by kind (channels, messages, commands) with the selected row carrying a
hairline and a mint icon, and a footer of key hints. The scrim dims the
workspace rather than hiding it.

**Compact (≤760 dp).** The rail and channel column become a drawer behind the
header hamburger, the member list becomes a sheet, the day divider and unread
boundary stay, and the reply strip docks above a composer that grows to four
lines then scrolls. Same tokens, fewer columns — not a different app.

## What was rejected, and why

- **Purple-blue gradients, glassmorphism, glow.** Every one of them is a
  signature of generated UI. They also cost contrast exactly where text has to be
  readable at 11px.
- **Drop shadows on every surface.** Depth is a *step*, not a blur: four surface
  values and a hairline read as a carved window on any display; shadows read as a
  stack of cards and fall apart on external monitors.
- **Rounded-16 everywhere.** 6/8px is what makes controls look engineered; large
  radii make a desktop app look like a tablet prototype.
- **Emoji as iconography.** Seven different visual languages in one sidebar. The
  icons are one set, 15–18px, at two weights of grey.
- **A centred "hero" header with a big title.** It steals 80px of vertical space
  from the one thing the app exists to show: messages.
- **Permanent per-message toolbars.** Reaction bars on every row turn a
  conversation into a form. They appear on hover, in the row they belong to.
- **Animating the message log** (fades, slides on arrival). It makes reading
  impossible; the log is the one surface that must never move on its own.
- **Colour-coded everything** — tinted panels, coloured channel names, coloured
  borders. Colour here means exactly four things: your nick, a mention, an error,
  and online.
- **Chat bubbles.** Discord's full-width rows beat bubbles for a dense IRC log:
  bubbles truncate long text, waste the left margin and break alignment of
  multiline messages.
- **A separate "unread divider" panel or jump button.** One rule and one label do
  the job without a second control competing with the composer.
- **Material defaults** (raised buttons, ripples, 16px dialogs). The theme file
  covers them so nothing stock can leak in; the app's own controls are custom.
- **Keeping the old graphite palette as-is.** #0A0B0E / #0F1217 were close, but
  four steps with hairline borders give the panes an edge without borders
  competing; the mint accent and amber mention survived unchanged.

## Accessibility and input

- Contrast is AA everywhere in the log and the chrome, measured rather than
  eyeballed: the tertiary grey moved from #6E7783 (4.3:1) to #7C8592 (4.6:1 on
  the darkest overlay) because timestamps are small text.
- Every interactive element has a visible focus ring (1px mint) and a hit target
  of at least 26px.
- Keyboard: ⌘K palette, ⌥⇧↓ next unread, r reply, Esc closes draft → thread →
  palette, ⌘⇧S scripts, ⌘, preferences. Focus order follows the panes.
- Reduce Motion removes every transition, including the rail indicator.
