# Start screen: design

Status: demo approved 2026-12-16; design awaiting approval.

Items marked **(call)** were chosen by Claude, not requested. Everything else
comes from the conversation and the approved demo at
`/tmp/claude-1000/s/843333402717/scratchpad/demo/demo.lua` (scratch, may be
gone; the values it settled are copied below).

## Intent

The start screen (plain `nvim`, no arguments) looks dead: the menu entries
"barely even look like entries, just a bunch of aligned spaced out text and
icons". It should look like proper UI, have character, and be "alive the whole
time it's on screen", while staying useful. A throwaway demo settled the look;
this design moves it into the config.

## Goals

- Entries look like entries: framed cards with titles, key pills, a highlight
  bar on the selected entry.
- Alive while visible: shimmering logo, breathing selection, typed tips, a git
  card and clock that update.
- Useful: open files, grep, projects, the NixOS config, recent files in this
  directory, restore the last session here, see the repo state at a glance.
- The flowing border becomes a general "this is busy" signal, reused outside
  the start screen.

## Non-goals

- No particles (the sand was tried and dropped as overkill).
- No picture logo (flickered and rendered broken in tmux; dropped).
- No new dashboard plugin (nui and dashboard-nvim were considered and rejected
  earlier).

## Anti-goals

- Any startup cost: nothing animates before the first draw.
- Burning CPU while idle: the whole screen must stay around 1-2% of one core,
  and nothing runs once it is gone.
- Feeling like an IDE dashboard (no stats, no news, no plugin counts).

## Approaches

1. **Snacks as host (chosen, (call)).** The snacks dashboard stays: it already
   decides when the screen opens (plain `nvim` only, not for a directory), hides
   the status line, re-renders on resize, and closes when a file opens, and
   `tests/nvim/dashboard_spec.lua` covers those. Our screen is one snacks
   section that reserves the rows and draws itself with overlay extmarks, the
   way the demo does. Keys are mapped by our module on the dashboard buffer.
   Overlay marks are placed at window columns, which snacks' `width` does not
   clip, so that setting can stay. The logo is drawn the same way (overlay
   extmarks, no float), so there is one cleanup path: clear our namespace **(call)**. Cost: we depend on snacks calling a section's `render`
   with its position and on its `UpdatePre`/`Closed` events, which the current
   logo section already relies on and tests.
2. **Own buffer, no snacks dashboard.** The demo as a module. Full control, but
   the open/close/resize/status-line lifecycle and its tests would be rewritten.
3. **Snacks items plus overlays.** Keep snacks' keys and recent-files sections
   and decorate them. Needs snacks' internal line positions per item, which
   change between versions; the cards could not be drawn as a whole.

## The screen

```
              ██████╗  █████╗ ███████╗ …  (6 rows, shimmer)

              ╭─ Start ──────────────────╮   ╭─ Recent ─────────────────────╮
              │  f  󰈞  Find file         │   │  1     src/main.rs           │
              │  w  󰊄  Find text         │   │  2     Cargo.toml            │
              │  p    Projects           │   │  3     docs/LAWS.md          │
              │  c    NixOS config       │   │  4     web/index.ts          │
              │  s  󰦛  Restore session   │   │  5     flake.nix             │
              │  q    Quit               │   │  6     README.md             │
              ╰──────────────────────────╯   ╰──────────────────────────────╯
              ╭─ Git · main ↑2 ─────────────────────────────────────────────╮
              │ M src/lib.rs   A docs/plan.md   ? notes.txt                 │
              ╰─────────────────────────────────────────────────────────────╯

                          Tip: <leader>tc  toggle completion▏

                       workdesktop · started in 41 ms · 14:32
```

- **Logo:** the existing six-row banner, coloured blue→purple across, with the
  demo's shimmer: every 6 s a white highlight sweeps across in 0.9 s, slanted
  1.5 columns per row.
- **Start card** (width 28): the five existing keys plus `s Restore session`
  between `c` and `q`. `s` is listed only when a session exists for this
  directory.
- **Recent card** (width 32, 3 columns from Start): up to 6 recent files under
  the working directory, relative paths as today (directory dimmed, long names
  cut in the middle by the existing formatter), keys `1`-`6`, file-type icons
  from web-devicons **(call: 6 so both cards are the same height;
  rows are padded when there are fewer)**. The list comes from
  `vim.v.oldfiles`, keeping readable files under the working directory, and
  is shown with the existing formatter **(call: no reliance on snacks'
  section internals)**. With no recent files the card says
  "Nothing here yet" in the dim colour.
- **Git card** (full width under both): title `Git · <branch>` plus `↑n`/`↓n`
  when ahead/behind; one row of up to as many changed files as fit, each with
  its status letter coloured (M yellow, A green, ? and D red), then `+n more`
  if cut. A clean tree shows "clean" in green. Outside a git repo the card is
  not drawn and the rows below move up.
- **Tip line:** centred, typed one character at a time (35-90 ms each), held
  3.2 s, erased at 12 ms a character, 0.6 s gap, blinking `▏` cursor while held.
  About 60% of lines are real tips built from the descriptions of normal-mode
  `<leader>` keymaps (`Tip: <leader>xx  desc`, key in purple); the rest are the
  five jokes the user kept, played exactly like this:
  - "Nah, I'd win", pause 0.9 s, erase 3, type "vim"
  - "I use NixOS, btw"
  - "All your base are belong to vim", pause 0.7 s, erase 18, type
    "d are belong to vim"
  - "Now playing: Darude – Sandstorm"
  - "Works on my machine. Reproducibly."
    The same line never plays twice in a row **(call)**. With no described
  `<leader>` keymaps only the jokes play.
- **Footer:** today's `host · started in N ms`, plus the clock `HH:MM`
  (updates on the minute).

### Selection

- `j`/`k` and the arrow keys move between Start entries, then on into Recent;
  `<CR>` runs the selected one; every entry's own key runs it directly.
  **(call: one list across both cards, so `j` past Quit reaches the first
  recent file.)**
- The selected row gets a bar across the card's inner width that breathes on a
  2.4 s sine between the bar colour (base01) and that colour 55% faded into the
  background, through 32 steps. Its text turns bold base05, its icon base0E, and
  its key pill fills (base0D background, base00 text). Other pills are base0D
  on base01 faded 40% into the background.
- Moving glides the bar: drawn position moves `(target - shown) * min(1, dt*14)`
  per frame and snaps under 0.02.
- The cursor is hidden on the start screen **(call)**.

### Sizes

- Wide enough for both cards (63 columns + 2): side by side, centred.
- Narrower: Start above Recent, Git below, all the narrower card width.
- Short terminals drop sections in this order: logo (under 28 rows, as today),
  then Git, then Recent; Start and the tip line always show.

### Colours

All from the Stylix palette (`macs.palette`), so a new wallpaper restyles it:
borders base03 faded 25% to the background, card titles base0E bold, text
base05 faded 15%, directories base05 faded 50%, icons base0D, tips base0D
italic. Groups are redefined on `ColorScheme`.

## Flowing borders

A small shared module draws a border whose colour runs round it: each border
cell gets a colour from its distance along the frame, cycling
base0D → base0E → base0C over 48 steps, one lap every 2 s, clockwise.

It shows only while something is actually busy, and stops the moment it is not:

- **Git card** while `git status` is running for a refresh, if that takes over
  150 ms (a fast refresh does not flash) **(call)**.
- **Snacks picker** (files, grep, everything else) while the picker is still
  finding or matching (`picker:is_active()`), on the picker's outer border.
  Again only after 150 ms. A window border can only colour its 8 parts, not
  each cell, so the flow is drawn by four one-cell-thick floats laid exactly
  over the outer border's top, bottom, left and right while busy, and closed
  when not **(call)**. Snacks itself is not patched; this hooks in through
  picker config (`on_show`/`on_close`) only.

LSP start-up was floated in the conversation, but nothing is on screen while a
server starts except noice's progress text, which already animates. It is left
out **(call)**.

## Live updates

- One timer at 20 frames a second drives the logo, selection, tip and flowing
  borders while the start screen is visible. It starts after the first draw,
  pauses on `FocusLost`, resumes on `FocusGained`, and stops for good on the
  dashboard's `Closed`.
- The git card refreshes on open, on `FocusGained`, and every 10 s while
  visible, with `vim.system` (async), and only redraws when the result changes.
- The clock redraws when the minute changes.

## Sessions

New: mini.sessions is enabled in the existing `mini` block **(call)**. When
nvim quits (`VimLeavePre`) and at least one listed, named, normal buffer is a
file that exists on disk, the session is written under a name derived from
the working directory. Explorer, picker, help, terminal and unnamed buffers do
not count. Nothing is written when the working directory is under `/tmp`
**(call)**. `s` stops the start screen's timer and clears it before reading the
session, so the session's own windows replace it cleanly. `s Restore session` reads it. Nothing is written for the
start screen alone, for `nvim file` from elsewhere, or inside `/tmp`. Sessions
live in mini.sessions' default global directory, never in the project.

## Removed

- The picture logo: the ImageMagick derivation, `vim.g.macs_logo_file`,
  `macs.logo.picture()`, the image placement path and their tests.
- The old snacks `keys` and `recent_files` sections (the card section replaces
  them; the recent-files formatter moves with it).

## Tests (what must be checked)

- Plain `nvim` shows the cards with every key; each key and `<CR>` on a
  selection runs its action; `j`/`k` move the selection across both cards.
- Recent files are relative and limited to the directory (existing test kept).
- Narrow (60 columns) stacks the cards; short (20 rows) drops logo, Git,
  Recent in order.
- Outside a git repo no Git card; inside one the branch and a changed file show.
- The timer stops when the screen closes, and no extmark or window of ours is
  left over a file opened from it (existing regression test kept).
- Opening a file leaves no start-screen keymaps or autocmds behind.
- Session: quitting with a file open writes one session for the directory; the
  next start lists `s`, and `s` restores the file; no session, no `s`.
- Flowing border: a picker whose finder is held busy gets a changing border
  after 150 ms and its plain border back when done.
- Tips: the joke script produces exactly "Nah, I'd vim" and
  "All your based are belong to vim".
- CPU: the average frame cost over 40 frames in a headless child is under
  5 ms (the target is 2 ms; the test allows for a loaded build machine)
  **(call)**.

All tests run through the existing `nix build .#nvim-tests`.

## Left to the builder

File layout and module names, the exact way keymap tips are filtered beyond
"has a description, under 40 characters", and the session name format.
