# Neovim follow-ups after the start screen: design

Status: agreed in conversation 2026-12-16; awaiting approval of this write-up.

Items marked **(call)** were chosen by Claude. Everything else was asked for
by the user after trying the new start screen.

## Intent

Polish from first use of the start screen, plus Claude Code inside nvim.

## Changes

1. **Restore entry.** The Start card's restore entry shows once any session
   exists. It restores this directory's session if there is one, otherwise the
   most recent session anywhere, changing to that session's directory. The
   label names what it opens: `s  Restore session` here, or
   `s  Restore ~/Code/foo` for another directory (shortened with `~`, cut in the
   middle to fit the card) **(call: label format)**.
2. **Plain keys.** Key pills and Recent numbers lose their background: plain
   base0D bold text. Only the selected row's key stays a filled pill.
3. **which-key.** Clear the backgrounds mini.base16 gives which-key's keys and
   separators. The popup becomes a small rounded box in the bottom-left corner,
   one cell from the left edge and the bottom, sized to its contents, keeping
   which-key's no-overlap so it never covers the cursor line. The bottom-left is
   free: notifications and LSP progress sit bottom-right, the command palette
   top centre.
4. **Always-on animation.** The start screen keeps animating when nvim loses
   focus. It still stops when the screen is not visible at all (another tab) and
   when it closes.
5. **No `~` past the end of buffers,** everywhere: `fillchars` `eob: `.
6. **tmux reload on rebuild.** Home Manager activation reloads every running
   tmux server's config (`tmux source-file`), so a rebuild takes effect without
   restarting tmux. The running server missed the merged status bar for exactly
   this reason. Silent when no server runs **(call)**.
7. **Claude Code: claudecode.nvim** (nixpkgs `vimPlugins.claudecode-nvim`
   0.4.0, the same IDE protocol as the VS Code and JetBrains extensions).
   - Claude runs in a snacks terminal split on the right; a Claude started in a
     tmux pane connects with `/ide`.
   - Keys in a new which-key group `<leader>a` "AI": `ac` toggle, `af` focus,
     `ar` resume, `ab` add current file, `as` send selection (visual) or add the
     file under the cursor in the file tree, `aa` accept diff, `ad` deny diff.
   - Proposed edits open as a side-by-side diff in a new tab.
   - Uses the `claude` on PATH (Home Manager's), so the user's settings, agents
     and permissions apply. Nothing downloaded at runtime.
   - This replaces the earlier polish design's "no AI plugin" non-goal, at the
     user's request.

## Approaches

Claude Code: claudecode.nvim (chosen, the user pointed at it) over
greggh/claude-code.nvim (Nixvim `plugins.claude-code`), which only toggles a
terminal with no diff or selection integration.

## Tests

- Restore: this-dir session wins; with none here, the most recent other session
  is listed with its directory and `s` restores it and changes directory; no
  sessions → no entry.
- Pills: unselected key groups have no `bg`; the selected one does.
- which-key: its window opens at the bottom-left with a border and width below
  the editor width; key/separator groups have no `bg`.
- Animation: `FocusLost` leaves the timer running; `:tabnew` still pauses it.
- `fillchars` contains `eob: `.
- tmux: the activation script is present and reloads a private test server
  (tests/tmux.nix).
- Claude: the plugin loads, `<leader>ac` etc. exist with descriptions, the
  `<leader>a` group is named, and no Claude process starts on launch.
