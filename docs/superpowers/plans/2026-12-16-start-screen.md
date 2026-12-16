# Start Screen Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the plain snacks start screen with the approved card screen: shimmering logo, Start/Recent/Git cards, breathing selection, typed tips, clock, session restore, and flowing "busy" borders that are also used on pickers.

**Architecture:** The snacks dashboard stays as the host (it decides when the screen opens, hides the status line, re-renders on resize, closes when a file opens). The whole screen is one snacks section that reserves blank rows and draws everything with overlay extmarks in namespace `macs.start`; one 20 fps timer animates it while visible. Small Lua modules: `macs.flow` (flow colours and busy borders), `macs.tips` (typed line), `macs.session` (per-directory sessions), `macs.start` (the screen).

**Tech Stack:** Nixvim, snacks.nvim 2.31.0-unstable-2026-05-25, mini.nvim (mini.sessions), nvim-web-devicons, Lua (LuaJIT), the repo's own spec harness (`tests/nvim/helpers.lua`).

**Spec:** `docs/superpowers/specs/2026-12-16-start-screen-design.md`

## Global Constraints

- Work on branch `nvim-polish`, one commit per task, short lowercase imperative subject, no attribution lines. Never push. Never run `just home`/`just switch`. No `flake.lock` change.
- Stage specific files, never `git add -A`. Format Nix with alejandra.
- Lua modules live in `home/nvim/lua/macs/` and are shipped with `extraFiles."lua/macs/<name>.lua".source = ../lua/macs/<name>.lua;` in the module that owns them.
- All colours from `require("macs.palette")` (keys `base00`…`base0F`, `#rrggbb` strings); groups are redefined on `ColorScheme`.
- Nothing animates before the first draw. One timer, 50 ms, only while the start screen is visible; paused on `FocusLost`, resumed on `FocusGained`, stopped for good on the dashboard's `Closed`.
- Card widths: Start 28, Recent 32, gap 3 (side by side needs 63 + 2 = 65 columns). Git card spans both.
- Flow: 48 steps base0D → base0E → base0C → base0D, one lap every 2 s, clockwise; shown only after something has been busy for 150 ms.
- Selection: breathing on a 2.4 s sine between base01 and base01 faded 55% into base00, 32 steps; glide `shown += (target - shown) * min(1, dt*14)`, snap under 0.02.
- Shimmer: every 6 s a white highlight sweeps the logo in 0.9 s, slanted 1.5 columns per row; base colour blue→purple across 16 bands.
- Tips: type 35–90 ms per character, hold 3.2 s, erase 12 ms per character, 0.6 s gap, `▏` cursor blinking at 1 Hz while held; ~60% keymap tips; the same line never twice in a row.
- Full suite: `nix build .#nvim-tests -L` (each spec has a 120 s timeout). Single spec: `HMCFG=macs@workdesktop /tmp/claude-1000/s/843333402717/scratchpad/run-spec.sh tests/nvim/<name>_spec.lua`. If `~/.cache/nix` is locked by another nix process, prefix with `XDG_CACHE_HOME=/tmp/claude-1000/s/843333402717/scratchpad/nixcache`. Only one nix build at a time.

## Review Focus

1. Opening a file, `:e`, a picker result or a restored session over the start screen must leave no overlay, timer, keymap or float of ours behind (the old logo had exactly this bug).
2. Resizing while the screen is open (narrow ↔ wide, short ↔ tall) must re-layout without duplicates or errors.
3. Git in a repo with no commits, a detached HEAD, or a path with spaces must not error; git missing or failing hides the card.
4. A session file from a deleted directory, or a stale one for a file that no longer exists, must not error on `s`.
5. A picker closed while the flow overlay is up must close the overlay floats with it.

Each has a test in the owning task (Tasks 3, 3, 5, 6, 7).

---

### Task 1: Flow colours and busy borders (`macs.flow`)

**Files:**

- Create: `home/nvim/lua/macs/flow.lua`
- Modify: `home/nvim/modules/ui.nix` (ship the file, call `require("macs.flow").setup()` in `extraConfigLua`)
- Test: `tests/nvim/flow_spec.lua`

**Interfaces:**

- Produces:
  - `flow.STEPS = 48`
  - `flow.setup()` defines `MacsFlow0`…`MacsFlow47` (fg, bold) and re-defines them on `ColorScheme`.
  - `flow.group(i: integer, perim: integer, t: number) -> string`: group for border cell `i` (0-based, clockwise from top-left) of a frame of `perim` cells at time `t` seconds: `"MacsFlow" .. floor(((i/perim - t/2) % 1) * 48)`.
  - `flow.overlay(win: integer) -> fun()`: opens four 1-cell-thick, non-focusable floats (zindex above `win`'s) over `win`'s outer border, marked `vim.w[f].macs_flow = true`, animated by one 50 ms timer; returns `stop()` that closes them and the timer. Closes itself if `win` closes (`WinClosed`).

- [ ] **Step 1: Write the failing tests** in `tests/nvim/flow_spec.lua`:
  - `"flow colours run blue, purple, cyan"`: after startup, `nvim_get_hl(0,{name="MacsFlow0"}).fg` equals base0D as a number, `MacsFlow16` equals base0E, `MacsFlow32` equals base0C.
  - `"flow moves clockwise over time"`: `T.eq(flow.group(0, 48, 0), "MacsFlow0")`, `T.eq(flow.group(12, 48, 0), "MacsFlow12")`, `T.eq(flow.group(12, 48, 0.5), "MacsFlow0")`.
  - `"the busy overlay covers the border and goes away"`: open a 20x5 float with `border = "rounded"`; `local stop = flow.overlay(win)`; four windows with `vim.w.macs_flow` exist and their union covers exactly the border cells (top row and bottom row width 22, sides height 5); `stop()` → zero such windows.
  - `"closing the window closes the overlay"`: as above, then `nvim_win_close(win, true)`; after `settle`, zero `macs_flow` windows.
- [ ] **Step 2: Run** `run-spec.sh tests/nvim/flow_spec.lua`. Expected: FAIL, `module 'macs.flow' not found`.
- [ ] **Step 3: Implement `macs.flow`** as specified. Border cells are drawn as one buffer per float, one highlight extmark per cell, rewritten each tick.
- [ ] **Step 4: Run** the spec. Expected: all ok, `0 failed`.
- [ ] **Step 5: Commit** `git add home/nvim/lua/macs/flow.lua home/nvim/modules/ui.nix tests/nvim/flow_spec.lua && git commit -m "add flowing busy borders"`

### Task 2: The typed line (`macs.tips`)

**Files:**

- Create: `home/nvim/lua/macs/tips.lua`
- Test: `tests/nvim/tips_spec.lua`

**Interfaces:**

- Produces:
  - `tips.JOKES`: list of scripts; a script is a list of steps `{type=string, hl?=string}`, `{pause=seconds}`, `{back=n}`. Exactly these five, in this order:
    1. `{type="Nah, I'd win"}, {pause=0.9}, {back=3}, {type="vim"}`
    2. `{type="I use NixOS, btw"}`
    3. `{type="All your base are belong to vim"}, {pause=0.7}, {back=18}, {type="d are belong to vim"}`
    4. `{type="Now playing: Darude – Sandstorm"}`
    5. `{type="Works on my machine. Reproducibly."}`
  - `tips.from_keymaps() -> {{lhs=string, desc=string}}`: normal-mode maps whose lhs starts with the leader key, with a non-empty `desc` under 40 characters; lhs shown as `<leader>…`.
  - `tips.new(opts?) -> player`, opts `{tips?=list from from_keymaps, random?=fun(m,n):integer}` (default `math.random`).
  - `player:tick(dt: number)`: advances the state machine (idle → typing → hold → erasing → idle) with the timings in Global Constraints.
  - `player:chunks() -> {{text, hl}}`: what is typed now. Plain text uses `MacsTip`, keys use `MacsTipKey`; `tips.setup()` defines both (base0D italic; base0E bold).
  - `player:holding() -> boolean`: true while held (the caller blinks the cursor then, and shows it steadily while typing).
- A tip script is `{type="Tip: "}, {type=lhs, hl="MacsTipKey"}, {type="  " .. desc:lower()}`. With an empty tips list only jokes play. Choice: tip with probability 0.6 (`random(1,10) <= 6`), then a uniform pick; re-pick if it equals the previous line.

- [ ] **Step 1: Write the failing tests** in `tests/nvim/tips_spec.lua`, driving a player with `tick(0.05)` until it reaches hold:
  - `"the jokes come out right"`: for jokes 1 and 3, a player whose `random` forces that joke ends its typing with chunk text `"Nah, I'd vim"` and `"All your based are belong to vim"`.
  - `"tips come from the keymaps"`: with `tips = {{lhs="<leader>lf", desc="Format file"}}` and `random` forcing a tip, the held text is `"Tip: <leader>lf  format file"` and the `<leader>lf` chunk has `MacsTipKey`.
  - `"no keymap tips means jokes only"`: `tips = {}`, 50 lines played: every held text is one of the five jokes' finished texts.
  - `"never the same line twice in a row"`: `tips = {}`, `random = function(m, n) return m end` (always first): consecutive held texts differ.
  - `"it erases back to nothing"`: after hold + 3.2 s + erase time, `chunks()` is empty.
- [ ] **Step 2: Run** `run-spec.sh tests/nvim/tips_spec.lua`. Expected: FAIL, `module 'macs.tips' not found`.
- [ ] **Step 3: Implement `macs.tips`.** It is shipped by Task 3's `dashboard.nix` change; for this task add `extraFiles."lua/macs/tips.lua".source = ../lua/macs/tips.lua;` to `home/nvim/modules/dashboard.nix` now.
- [ ] **Step 4: Run** the spec. Expected: `0 failed`.
- [ ] **Step 5: Commit** `git add home/nvim/lua/macs/tips.lua home/nvim/modules/dashboard.nix tests/nvim/tips_spec.lua && git commit -m "add the typed tip line"`

### Task 3: The card screen, static (`macs.start`)

Draws the screen once (no timer yet) and replaces the logo float, the picture logo, and snacks' `keys`/`recent_files`/footer sections.

**Files:**

- Create: `home/nvim/lua/macs/start.lua`
- Delete: `home/nvim/lua/macs/logo.lua`
- Modify: `home/nvim/modules/dashboard.nix` (drop the ImageMagick `logo` derivation, `globals.macs_logo_*`, `formats.file`, `preset.keys`, all `sections`; keep `enabled`, `extraConfigLuaPre`; `sections = [ { __unkeyed-1.__raw = ''require("macs.start").section()''; } ]`; ship `start.lua`; keep the `banner` list and pass it as `globals.macs_banner`)
- Modify: `tests/nvim/helpers.lua`, `tests/nvim/dashboard_spec.lua`
- Test: `tests/nvim/start_spec.lua`

**Interfaces:**

- Consumes: `flow` (border chunks are plain `MacsStartBorder` here; flow comes in Task 5), `tips` (nothing yet).
- Produces:
  - `start.NS`: namespace `"macs.start"`.
  - `start.section() -> fun(dash): snacks item` reserving `layout.height` rows (`text = ("\n"):rep(h-1)`) with a `render(dash, pos)` that draws and registers cleanup on `UpdatePre` and `Closed` (clear `NS` synchronously, unmap our keys).
  - `start.layout(cols, lines, opts) -> {logo, stacked, recent, git, height, rows = {logo=, cards=, git=, tip=, footer=}, left, width}` — pure. `opts = {git=boolean, recent=integer}`. Rules: stacked when `cols < 65`; logo needs `lines >= 28`; then drop Git, then Recent, until `height <= lines - 2`.
  - `start.entries() -> {{key, icon, text, action}}`: f Find file, w Find text, p Projects, c NixOS config, q Quit with today's icons and actions (copy them from the current `preset.keys`). Task 6 inserts `s`.
  - `start.recent(cwd, limit) -> {string}`: from `vim.v.oldfiles`, readable files under `cwd`, at most `limit` (6).
  - `start.format_file(path, width) -> {{text, hl}}`: today's `formats.file` logic moved here (relative to cwd, middle cut, `MacsStartDir` + `MacsStartText`).
  - `start.current() -> state|nil`: the live screen's state table (`{buf, win, layout, sel, ...}`), nil when closed.
  - Highlight groups `MacsStartBorder`, `MacsStartTitle`, `MacsStartText`, `MacsStartDir`, `MacsStartIcon`, `MacsStartPill`, `MacsStartPillDim`, `MacsStartFooter`, `MacsLogo` shimmer groups `MacsShine<band>_<0..7>`, colours per spec "Colours".
  - Footer: `host · started in N ms · HH:MM`, centred, measured once as today.
  - Keys mapped buffer-locally on the dashboard buffer: each entry key, `1`–`6` for recent files.
  - `T.dashboard_text(chan) -> string` in `helpers.lua`: the child's current buffer lines with every `macs.start` overlay mark's chunk text written in at its `virt_text_win_col` (by display cell), rows joined by `"\n"`.

- [ ] **Step 1: Write the failing tests** in `tests/nvim/start_spec.lua` (copy `child`/`exec`/`stop`/`settle` from `dashboard_spec.lua`; `child` gains an optional `cwd`):
  - `"the cards show every entry in frames"`: at 120x50, `dashboard_text` contains `╭─ Start`, `╭─ Recent`, each of Find file / Find text / Projects / NixOS config / Quit, and a line that contains both `│  f ` and `Find file` with the closing `│` at column `left + 27`.
  - `"recent files are listed relative, newest first"`: child in a temp dir with `vim.v.oldfiles` pre-set via `--cmd "let v:oldfiles = [...]"`, two files under it and one outside: the card shows `src/main.rs` then `a.txt`, not the outside file; pressing `1` edits `src/main.rs`.
  - `"no recent files says so"`: empty oldfiles → `Nothing here yet`.
  - `"a narrow window stacks the cards"`: 60 columns → `╭─ Recent` is on a later row than `╰` of Start.
  - `"short windows drop logo, git, then recent"`: unit tests of `start.layout`: `(120,50,{git=true,recent=6})` all true; `(120,27,…)` logo false; `(120,22,…)` logo and git false, recent true; `(120,16,…)` recent false too; `(60,30,…)` stacked.
  - `"resizing redraws without leftovers"` (Review Focus 2): `nvim_ui_try_resize(60, 30)` then `(120, 50)`; `Start` appears exactly once and there are no errors.
  - `"opening a file leaves nothing of ours"` (Review Focus 1): `:edit` a temp file → zero marks in `start.NS` on any buffer, `start.current()` is nil, `maparg("f","n")` on the new buffer is empty.
- [ ] **Step 2: Update `dashboard_spec.lua`:** `text(chan)` becomes `T.dashboard_text(chan)`; `wait_footer` uses it; the logo test checks `██████╗` in the text at 50 rows and its absence at 24; delete the three picture tests ("the logo is a picture of the banner", "without picture support…", "with picture support…"); the recent-files test calls `require("macs.start").format_file(file, 30)`; "opening a file … removes the logo at once" becomes a check of zero `start.NS` marks after `:edit`.
- [ ] **Step 3: Run** both specs. Expected: start_spec FAIL (`module 'macs.start' not found`); dashboard_spec fails on the changed tests only.
- [ ] **Step 4: Implement `macs.start`** and the `dashboard.nix` change. Draw everything with `nvim_buf_set_extmark(buf, NS, row, 0, {virt_text=…, virt_text_win_col=col, virt_text_pos="overlay"})`; every border character and field at its own fixed column (wide icons must not shift borders); card interiors filled with spaces at priority 90, content at 120. Logo drawn at shimmer time 0.
- [ ] **Step 5: Run** both specs, then `nix build .#nvim-tests -L`. Expected: all specs `0 failed`.
- [ ] **Step 6: Commit** `git add` the files above (including the deletion via `git rm home/nvim/lua/macs/logo.lua`) `&& git commit -m "draw the start screen as cards"`

### Task 4: Alive: timer, shimmer, selection, tips

**Files:**

- Modify: `home/nvim/lua/macs/start.lua`
- Test: `tests/nvim/start_spec.lua`

**Interfaces:**

- Consumes: `tips.new`, `tips.from_keymaps`, `player:tick/chunks/holding`.
- Produces on `start.current()`: `sel` (integer, 1-based over Start entries then Recent files), `shown` (number, drawn bar position), `timer` (uv timer or nil), `frame_ms` (average cost of the last 20 frames).
  - Keys: `j`/`<Down>`, `k`/`<Up>` move `sel` (clamped), `<CR>` runs the selected entry or opens the selected file.
  - Selected row: bar groups `MacsStartSel0..31`, text `MacsStartSelText0..31` (bold base05), icon `MacsStartSelIcon0..31` (base0E), pill `MacsStartPill`; others `MacsStartPillDim`.
  - Tip line centred on `layout.rows.tip`, cursor `▏` in `MacsTipCursor` (base0E).
  - `guicursor` hidden while the start screen is focused and restored on leave.

- [ ] **Step 1: Write the failing tests:**
  - `"j and k move the selection across both cards"`: with 2 recent files, `j` ×5 → `sel == 6` (first recent); `j` ×10 → `sel == 7`; `k` → 6; `<CR>` edits that file.
  - `"the selection breathes"`: two `dashboard_text`-independent reads of the selected row's bar mark `hl_group` 1.2 s apart differ.
  - `"the logo shimmers"`: within 7 s, some logo mark uses a `MacsShine*_7` group.
  - `"the tip line types"`: within 3 s the tip row's text grows from length L to > L, and is centred (left gap and right gap differ by at most 1).
  - `"the timer stops when the screen closes"` (Review Focus 1): keep a reference to `start.current().timer`, `:edit` a file, after `settle` `timer:is_active()` is false.
  - `"the timer pauses without focus"`: `nvim_exec_autocmds("FocusLost",{})` → timer inactive; `FocusGained` → active.
  - `"a frame is cheap"`: after 3 s, `start.current().frame_ms < 5`.
- [ ] **Step 2: Run** start_spec. Expected: the new tests FAIL (`sel` nil, no timer).
- [ ] **Step 3: Implement.** The timer starts with `vim.schedule` after the first `render`. Each tick: advance `shown`, `player:tick(dt)`, clear and redraw only the logo, selection, and tip rows' marks (not the whole screen).
- [ ] **Step 4: Run** start_spec and dashboard_spec. Expected: `0 failed`.
- [ ] **Step 5: Commit** `git commit -m "bring the start screen to life"` (stage `start.lua`, `start_spec.lua`).

### Task 5: Live git card

**Files:**

- Modify: `home/nvim/lua/macs/start.lua`
- Test: `tests/nvim/start_spec.lua`

**Interfaces:**

- Consumes: `flow.group`, `flow.STEPS`.
- Produces: `start.git_status(cwd, cb)` running `git status --porcelain=v1 --branch` with `vim.system` (cwd as an argument, never through a shell) and calling `cb({branch=, ahead=, behind=, files={{status=, path=}}} | nil)` on the main loop; nil when not a repo or git fails. Status letter groups `MacsGitM` (base0A), `MacsGitA` (base0B), `MacsGitU` (base08 for `?` and `D`).
  - Card title `Git · <branch>` plus ` ↑n`/` ↓n`; files fill one row, then `+n more`; clean shows `clean` in base0B.
  - Refresh on open, on `FocusGained`, every 10 s; redraw only on change; border flows (`flow.group` per cell) while a refresh has run longer than 150 ms.

- [ ] **Step 1: Write the failing tests:**
  - `"outside a repo there is no git card"`: child in a plain temp dir → no `Git ·` in the text; layout `git == false`.
  - `"a repo shows its branch and changes"`: `T.project({["a.txt"]="a"})`, commit it, modify `a.txt`, add untracked `b.txt` → text has `Git · main`, `M a.txt`, `? b.txt`.
  - `"a fresh repo and a path with spaces are fine"` (Review Focus 3): `T.project` in a dir named `with space`, no commits → `Git · main` and no errors.
  - `"the card catches up on focus"`: create `c.txt` after the screen opened, `FocusGained` → `? c.txt` appears within 2 s.
  - `"a slow refresh flows the border"`: stub `start.git_status` to call back after 400 ms; trigger refresh; within 300 ms a Git border mark uses a `MacsFlow*` group; after the callback, none do.
- [ ] **Step 2: Run** start_spec. Expected: new tests FAIL.
- [ ] **Step 3: Implement.** The layout is recomputed when the repo state appears/disappears (git card present or not).
- [ ] **Step 4: Run** start_spec and dashboard_spec. Expected: `0 failed`.
- [ ] **Step 5: Commit** `git commit -m "add a live git card to the start screen"`

### Task 6: Per-directory sessions

**Files:**

- Create: `home/nvim/lua/macs/session.lua`
- Modify: `home/nvim/modules/ui.nix` (`mini.modules.sessions = { autoread = false; autowrite = false; file = ""; };` ship `session.lua`, call `require("macs.session").setup()`), `home/nvim/lua/macs/start.lua` (`s` entry)
- Test: `tests/nvim/session_spec.lua`

**Interfaces:**

- Produces:
  - `session.name(cwd) -> string`: `cwd` with every `/` replaced by `%`, plus `.vim`.
  - `session.exists(cwd) -> boolean`: that name is in `MiniSessions.detected`.
  - `session.save()`: the `VimLeavePre` handler. Writes `MiniSessions.write(session.name(cwd), {force=true, verbose=false})` only when cwd is not under `/tmp` (after `fs_realpath`) and at least one buffer is listed, named, `buftype == ""` and `filereadable`.
  - `session.restore(cwd)`: `MiniSessions.read(name, {force=true, verbose=false})` inside `pcall`; on error, `vim.notify` it at WARN and stay on the start screen.
  - `start.entries()` inserts `{key="s", icon="󰦛", text="Restore session"}` between `c` and `q` when `session.exists(cwd)`; its action stops the start timer and clears `NS` first.
- Tests set `XDG_DATA_HOME`-relative session dir; the test sandbox's `$TMPDIR` is under `/tmp`, so the `/tmp` rule is injectable: `session.setup({ skip = {"/tmp"} })` with the default `{"/tmp"}` and tests passing `skip = {}` via `vim.g.macs_session_skip`.

- [ ] **Step 1: Write the failing tests:**
  - `"quitting with a file writes a session"`: child with `vim.g.macs_session_skip = {}` in a temp dir edits `a.txt`, runs `doautocmd VimLeavePre` → `session.exists(cwd)`.
  - `"no file, no session"`: only the start screen → `exists` false; only a help buffer → false.
  - `"under /tmp nothing is written"`: default skip list → false.
  - `"s restores it"`: after the first test, a new child in the same dir lists `Restore session`; feeding `s` makes the current buffer `a.txt`; no `macs.start` marks remain.
  - `"no session, no s"`: fresh dir → no `Restore session`, `maparg("s")` empty on the dashboard buffer.
  - `"a broken session does not throw"` (Review Focus 4): delete `a.txt`, then `s` → no Lua error; a warning or the empty buffer, either way `v:errmsg` has no `E5108`.
- [ ] **Step 2: Run** `run-spec.sh tests/nvim/session_spec.lua`. Expected: FAIL, `module 'macs.session' not found`.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** session_spec, start_spec, dashboard_spec. Expected: `0 failed`.
- [ ] **Step 5: Commit** `git commit -m "save and restore sessions per directory"`

### Task 7: Flowing border on busy pickers

**Files:**

- Modify: `home/nvim/modules/finder.nix` (`plugins.snacks.settings.picker.on_show` / `on_close` raw Lua)
- Test: `tests/nvim/flow_spec.lua`

**Interfaces:**

- Consumes: `flow.overlay(win) -> stop`.
- Behaviour: `on_show(picker)` starts a 50 ms check; once `picker:is_active()` has been true for 150 ms, `flow.overlay(picker.layout.root.win)`; when it turns false, `stop()`; `on_close` stops the check and the overlay. No snacks source is patched.

- [ ] **Step 1: Write the failing tests:**
  - `"a busy picker flows its border"`: open `Snacks.picker.files()`, then set `picker.is_active = function() return true end`; within 400 ms a `macs_flow` window exists; set it to return false → gone within 200 ms.
  - `"a quick picker never flows"`: `is_active` true for 100 ms only → no `macs_flow` window ever seen (poll every 20 ms for 400 ms).
  - `"closing a busy picker closes the overlay"` (Review Focus 5): busy as above, `picker:close()` → zero `macs_flow` windows after `settle`.
- [ ] **Step 2: Run** flow_spec. Expected: the new tests FAIL.
- [ ] **Step 3: Implement** in `finder.nix`.
- [ ] **Step 4: Run** flow_spec, then `nix build .#nvim-tests -L`. Expected: every spec `0 failed`.
- [ ] **Step 5: Commit** `git add home/nvim/modules/finder.nix tests/nvim/flow_spec.lua && git commit -m "flow picker borders while busy"`

After Task 7: check the three home configurations still evaluate (`nix eval .#homeConfigurations."macs@<host>".activationPackage.drvPath` for workdesktop, worklaptop, homedesktop) and run `alejandra -c` on every changed `.nix` file.
