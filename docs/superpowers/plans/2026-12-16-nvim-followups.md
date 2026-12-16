# Neovim follow-ups Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Polish from first use of the start screen (restore entry, plain keys, always-on animation, compact which-key, no `~`), a tmux reload on rebuild, and Claude Code inside nvim.

**Architecture:** Small changes to the existing Lua modules (`home/nvim/lua/macs/session.lua`, `start.lua`, `highlights.lua`) and Nixvim modules (`ui.nix`, a new `ai.nix`), one Home Manager activation step in `home/tmux.nix`. Every change is tested headlessly in the existing suites.

**Tech Stack:** Nixvim, Lua (Neovim 0.12.7), snacks.nvim, mini.nvim 0.18.0 (sessions, base16), which-key v3, claudecode.nvim 0.4.0 (Nixvim `plugins.claudecode`), Home Manager activation, tmux 3.8.

**Spec:** `docs/superpowers/specs/2026-12-16-nvim-followups-design.md`

## Global Constraints

- Branch `nvim-polish`, one local commit per task, short lowercase imperative subjects, no attribution lines, stage files by name. Never push. Never run `just home` / `just switch`. Do not touch `flake.lock`.
- Nix formatted with `alejandra`; all three home configs must still evaluate.
- Colours only from `require("macs.palette")` (Lua) or Stylix (Nix); no hex literals.
- Single spec: `HMCFG=macs@workdesktop /tmp/claude-1000/s/843333402717/scratchpad/run-spec.sh <name>_spec.lua` (git-using specs need `GIT_CONFIG_*` env, see the start-screen context). Full suite: `nix build .#nvim-tests -L`. tmux: `nix build .#tmux-tests -L`. One nix build at a time; `XDG_CACHE_HOME=/tmp/claude-1000/s/843333402717/scratchpad/nixcache` if the cache is unwritable.
- Nothing new may run or download at nvim startup beyond what a plugin's `setup` does; plain `nvim file` must not get slower in a way the suite's startup test notices.

## Review Focus

1. A session whose directory was deleted or moved: the restore entry skips it (falls back to the next most recent), never offers a directory that fails to open. → Task 1 test.
2. tmux socket directory also holds non-socket files (`default-$0-vimbridge`, …) and stale sockets of dead servers: the reload skips them silently and never fails activation. → Task 4 test.
3. Leaving the Claude split by keyboard: `Ctrl-h` in the Claude terminal moves to the window on its left; other Ctrl keys (`Ctrl-j` is newline in Claude) stay with Claude. → Task 5 test.
4. A directory path long enough to overflow the Start card (stacked layout, 28 wide): the label is cut in the middle and the card's right border stays put. → Task 1 test.
5. Animation while unfocused must still stop when the screen is closed or in another tab (no timer left running after `:edit`). → Task 2 test.

---

### Task 1: Restore entry — this directory, else the last session

**Files:**

- Modify: `home/nvim/lua/macs/session.lua` (new `M.choice`)
- Modify: `home/nvim/lua/macs/start.lua:92-126` (`M.entries`)
- Test: `tests/nvim/session_spec.lua`, `tests/nvim/start_spec.lua`

**Interfaces:**

- Produces: `session.choice(cwd: string) -> { cwd: string, here: boolean } | nil` — this directory's session (`here = true`) if `session.exists(cwd)`; otherwise the most recently modified entry of `MiniSessions.detected` (by `modify_time`) whose directory still exists (`vim.fn.isdirectory`), `here = false`; nil when none. A session file name maps back to its directory by dropping `.vim` and turning every `%` into `/` (inverse of `M.name`).
- Consumes: `session.restore(cwd)` (unchanged; the session file's `curdir` changes directory on read).

- [ ] **Step 1: Write the failing tests**
  - `session_spec`: "choice prefers this directory": sessions for dirs A and B on disk (B newer, set with `vim.uv.fs_utime`) before the child starts; in A → `{ cwd = A, here = true }`.
  - "choice falls back to the newest other session": in C (no session) → `{ cwd = B, here = false }`.
  - "choice skips a session whose directory is gone": B's directory deleted → `{ cwd = A, here = false }`; no sessions at all → `nil`.
  - `start_spec`: in C, the Start card shows `s` with text `Restore ~/…/B` form (`fnamemodify(B, ":~")`), pressing `s` ends with `vim.uv.cwd() == B` and B's file open; in A the text is exactly `Restore session`; with no sessions there is no `s`.
  - `start_spec`: "a long restore label is cut in the middle": B nested deep enough to overflow, 60-column window (stacked cards): the entry text contains `…`, starts with `Restore ~/`, ends with B's last path component, and the card's closing `│` is at the same column as without a session.

- [ ] **Step 2: Run both specs, verify the new tests fail** (`choice` is nil / no `s` entry in C).

- [ ] **Step 3: Implement `M.choice` and use it in `M.entries`**
      `s` is inserted before `q` whenever `choice(cwd)` is non-nil; label `Restore session` when `here`, else `Restore ` .. the `:~` path, cut in the middle with `…` to the width the card gives entry text (display width, not bytes). The action is unchanged apart from restoring `choice.cwd`.

- [ ] **Step 4: Run session_spec and start_spec — all pass.**

- [ ] **Step 5: Commit** — `git commit -m "restore the last session from any directory"`

### Task 2: Plain keys and always-on animation

**Files:**

- Modify: `home/nvim/lua/macs/start.lua:49` (`MacsStartPillDim`), `:306` (`focused`), `:719-770` (`run`, `watch`)
- Test: `tests/nvim/start_spec.lua`

**Interfaces:** none new.

- [ ] **Step 1: Write the failing tests**
  - "unselected keys have no background": `nvim_get_hl(0, { name = "MacsStartPillDim" }).bg == nil`, `.fg` is base0D, bold; `MacsStartPill.bg` is base0D (selected stays filled). Holds for the Recent numbers too (they use the same group — assert the Recent card's number extmarks use `MacsStartPillDim` for unselected rows).
  - "keeps animating without focus": `doautocmd FocusLost`, then `start.current().timer:is_active() == true` and the breathing highlight still changes across reads (reuse the 3-read pattern).
  - "still stops when hidden or closed": after FocusLost, `:tabnew` → timer not active; back with `:tabprevious` → active; `:edit a.txt` → `start.current() == nil`.

- [ ] **Step 2: Run start_spec — the first two fail.**

- [ ] **Step 3: Implement**
      `MacsStartPillDim = { fg = base0D, bold = true }`. Remove `focused` and the FocusLost autocmd; `run` starts whenever `visible(s)`. FocusGained keeps its git refresh.

- [ ] **Step 4: Run start_spec and dashboard_spec — all pass.**

- [ ] **Step 5: Commit** — `git commit -m "keep the start screen animating and drop key backgrounds"`

### Task 3: Compact which-key and no end-of-buffer tildes

**Files:**

- Modify: `home/nvim/modules/ui.nix` (`which-key.settings.win`, `opts.fillchars`)
- Modify: `home/nvim/lua/macs/highlights.lua` (float section)
- Test: `tests/nvim/look_spec.lua`

**Interfaces:** none new.

- [ ] **Step 1: Write the failing tests** (`look_spec`, 120×40 UI)
  - "which-key opens as a small box bottom-left": `require("which-key").show({ keys = "<leader>", loop = false })`, then the which-key float (filetype `wk`): has a border; its outer frame (border included) starts at screen column 1; its bottom border is on the row just above the last editor row (one row of margin above the statusline / command line area); outer width < 120 and ≤ 62.
  - "which-key has no backgrounds on keys or arrows": `WhichKeySeparator` and `WhichKey` have no `bg`; `WhichKeyFloat` links to `NormalFloat`.
  - "no tildes past the end of a buffer": `vim.o.fillchars` contains `eob: `.

- [ ] **Step 2: Run look_spec — the three fail.**

- [ ] **Step 3: Implement**
      which-key v3 `settings.win`: `border = "rounded"`, `no_overlap = true`, `width = { min = 30, max = 60 }`, `height = { min = 4, max = 0.6 }`, `padding = [0 1]`, `title = false`, and `col`/`row` set so the frame lands as the test says — read how which-key 3 resolves `col`/`row` (negative = from the right/bottom) in the plugin source in the store before choosing values. Highlights: `WhichKeySeparator = { fg = base0B }`, `WhichKeyFloat = { link = "NormalFloat" }` (overriding mini.base16's `bg = base01`). `opts.fillchars = "eob: "`.

- [ ] **Step 4: Run look_spec — all pass; open which-key in a 60-column UI and check the box still fits (≤ 58 wide, starts at col 1).**

- [ ] **Step 5: Commit** — `git commit -m "move which-key to a small corner box and hide tildes"`

### Task 4: Reload running tmux servers on rebuild

**Files:**

- Modify: `home/tmux.nix` (`home.activation.reloadTmux`)
- Modify: `tests/tmux.nix` (new `reload` argument and checks), `flake.nix:108-111` (pass it)

**Interfaces:**

- Produces: `home.activation.reloadTmux = lib.hm.dag.entryAfter ["linkGeneration"] ''…''`; the flake passes its script text to the test as `reload = hm.home.activation.reloadTmux.data`.

- [ ] **Step 1: Write the failing checks in `tests/tmux.nix`**
  - With no server running, the script (run with `run() { "$@"; }` defined) exits 0 and prints nothing.
  - A server started with `-f /dev/null` on `$TMUX_TMPDIR/tmux-$(id -u)/default`, plus a plain file `default-$0-vimbridge` and a stale socket path with no server in the same directory: after the script, `show -gv status-left` on the live server contains `vimbridge`; exit 0, no output.

- [ ] **Step 2: Run `nix build .#tmux-tests -L` — fails (`reload` missing).**

- [ ] **Step 3: Implement the activation step**
      For each directory among `$TMUX_TMPDIR`, `$XDG_RUNTIME_DIR`, `/tmp` (set and existing), each socket (`[ -S ]`) in `<dir>/tmux-$(id -u)/`: if `tmux -S <sock> has-session` succeeds, `run tmux -S <sock> source-file <generated tmux.conf store path>` (`config.xdg.configFile."tmux/tmux.conf".source`); all errors ignored, no output. Use `${config.programs.tmux.package}/bin/tmux`. Match `home/secrets.nix`'s activation style.

- [ ] **Step 4: Run tmux-tests — passes; `nix eval` the three home configs' `activationPackage.drvPath` — evaluate.**

- [ ] **Step 5: Commit** — `git commit -m "reload running tmux servers on rebuild"`

### Task 5: Claude Code in nvim

**Files:**

- Create: `home/nvim/modules/ai.nix` (imported next to the other modules)
- Modify: `home/nvim/modules/ui.nix` (which-key spec: `<leader>a` group "AI")
- Test: `tests/nvim/ai_spec.lua` (new; add to the suite's spec list if it has one)

**Interfaces:** none new.

- [ ] **Step 1: Write the failing tests** (`ai_spec`)
  - "claudecode is set up": `pcall(require, "claudecode")` ok; commands `ClaudeCode`, `ClaudeCodeFocus`, `ClaudeCodeAdd`, `ClaudeCodeSend`, `ClaudeCodeTreeAdd`, `ClaudeCodeDiffAccept`, `ClaudeCodeDiffDeny` exist.
  - "keys": normal `<leader>ac`, `<leader>af`, `<leader>ar`, `<leader>ab`, `<leader>aa`, `<leader>ad` and visual `<leader>as` exist with non-empty `desc`; `<leader>as` exists in a `snacks_picker_list` buffer (tree add); which-key spec has group `AI` for `<leader>a`.
  - "no Claude at startup": no child process named `claude` of the nvim process after startup.
  - "the Claude split opens on the right": with `terminal_cmd` overridden to `cat` in the test, `:ClaudeCode` opens a terminal window whose column is greater than the editor window's; in it, terminal-mode `<C-h>` moves to the editor window; `<C-j>` is not mapped in that buffer.

- [ ] **Step 2: Run ai_spec — fails (module not found).**

- [ ] **Step 3: Implement `ai.nix`**
      `plugins.claudecode.enable = true` with settings (names checked against claudecode 0.4.0's `lua/claudecode/config.lua` in the store): terminal `provider = "snacks"`, `split_side = "right"`, `split_width_percentage = 0.4`; diffs open in a new tab, vertical. Keymaps per the spec's list (`ac` `:ClaudeCode`, `af` `:ClaudeCodeFocus`, `ar` `:ClaudeCode --resume`, `ab` `:ClaudeCodeAdd %`, visual `as` `:ClaudeCodeSend`, `as` `:ClaudeCodeTreeAdd` for `snacks_picker_list`, `aa` `:ClaudeCodeDiffAccept`, `ad` `:ClaudeCodeDiffDeny`). In the Claude terminal buffer only, terminal-mode `<C-h>` → `<C-\><C-n><C-w>h`. Uses `claude` from PATH (no `terminal_cmd`).

- [ ] **Step 4: Run ai_spec — passes; then the full suite `nix build .#nvim-tests -L` once — 0 failed; `alejandra -c` on changed files; the three home configs evaluate.**

- [ ] **Step 5: Commit** — `git commit -m "add claude code to nvim"`
