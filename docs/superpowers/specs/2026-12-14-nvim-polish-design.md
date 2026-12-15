# Neovim polish: design

Status: formatting decision made 2026-12-14; implementation plan next.

Items marked **(call)** were chosen by Claude, not requested. Anything else
under Intent and Approaches comes from the conversation.

## Intent

The current setup works for daily use but feels half-baked. The aim is a more
polished editor with nicer UI and more character, better integrated with the
rest of the system, taking full advantage of Nixvim and NixOS. The original
request also asked for it to be faster, cleaner in code, and more complete.

Language tooling is a main focus: today it is inconsistent across toolkits,
often missing, and formatting is uneven. It must work with the languages
installed on the system.

## Goals

- One visual language across floats, picker, file tree, statusline, start
  screen, notifications and the tmux bar.
- Everything coloured from the Stylix palette, so a new wallpaper restyles it.
- Faster startup, measured before and after.
- Each job done by one plugin, and less configuration code overall.
- Broken or half-wired features fixed.
- Every installed language gets the same treatment, with tools from Nix.

## Non-goals

- No debugger, test runner or AI plugin.
- No GUI beyond Neovide.
- No `flake.lock` update. Pinned versions already contain everything needed.

## Anti-goals

- Feeling like a full IDE: no permanent panels, no toolbars, and nothing opens
  by itself except the start screen.
- Animation that delays typing or movement.
- Breaking muscle memory: existing keys keep their meaning unless listed under
  "Key changes".

## Approaches

- **A. Refine the current plugins.** Least to relearn, but many plugins remain
  to be styled one by one.
- **B. Consolidate on `snacks.nvim`, with `blink.cmp`.** Most cohesive and
  least code. Picker and tree feel different; relies on one large plugin.
- **C. All `mini.nvim`.** Light and consistent, but plainer, with a more basic
  picker and file browser.

**Picked: B.**

## Plugins

| Job            | Today                              | After                                              |
| -------------- | ---------------------------------- | -------------------------------------------------- |
| Picker         | telescope, fzf-native, undo        | snacks picker                                      |
| File tree      | nvim-tree                          | snacks explorer                                    |
| Notifications  | nvim-notify                        | snacks notifier                                    |
| Start screen   | mini.starter                       | snacks dashboard                                   |
| Indent guides  | indent-blankline, mini.indentscope | snacks indent                                      |
| Smooth scroll  | neoscroll                          | snacks scroll (terminal only; Neovide has its own) |
| Lazygit        | lazygit.nvim                       | snacks lazygit                                     |
| Buffer close   | `:bdelete`                         | snacks bufdelete (keeps the window layout)         |
| Gutter         | default                            | snacks statuscolumn                                |
| Completion     | nvim-cmp, 5 sources, luasnip       | blink.cmp with friendly-snippets                   |
| Git signs      | gitsigns, mini.diff                | gitsigns                                           |
| Nix LSP        | nil                                | nixd                                               |
| Formatting     | raw LSP autocmd                    | conform.nvim                                       |
| Diagnostics    | signs and underline only           | adds tiny-inline-diagnostic on the cursor line     |
| Rename         | none (noice preset with no plugin) | inc-rename                                         |
| Split movement | `Ctrl-hjkl` in nvim only           | tmux-navigator in nvim and tmux                    |

Also enabled from snacks: bigfile, quickfile and words.

Noice keeps everything it handles today (command line, messages, hover and
signature help); only its notifications go to the snacks notifier. **(call)**

Kept: noice, which-key, lualine,
mini.tabline, mini.ai, mini.surround, mini.comment, nvim-autopairs,
todo-comments, treesitter, treesitter-context, ts-autotag, sleuth,
rustaceanvim, crates, render-markdown, all other LSP servers.

LuaSnip is dropped because the config defines no custom snippets; blink
expands friendly-snippets natively. **(call)**

## Look

- Rounded borders on every float, a one-cell title, and no border on the tree.
- Highlights are defined in one place in terms of palette slots. The current
  `clear_ui_backgrounds` behaviour stays: gutter, statusline and tabline are
  transparent, and the current line is marked by a bold number.
- Floats use the same transparency as the editor. Accent: `base0D`; titles:
  `base0E`; borders: `base03`. **(call)**
- Lualine keeps the coloured mode block with a transparent bar. It shows mode,
  branch and diff on the left; diagnostics, LSP name, filetype and position on
  the right.
- The 80-column line becomes a thin `│` instead of `┃`. **(call)** It is drawn
  by a few lines of our own Lua instead of virt-column, which is one plugin
  fewer and never edits buffer marks during redraw. (An earlier draft blamed
  virt-column for the nvim crash of 2026-12-14 17:00; that crash points to a
  hardware fault instead, so it is not a reason here.)

### Start screen

Shown for `nvim` with no arguments. The tree no longer opens at startup.
**(call)** `nvim <dir>` opens the tree.

```
                 (NixOS snowflake from assets/logo.png)

                  f  Find file
                  w  Find text
                  p  Projects
                  c  NixOS config
                  q  Quit

            Recent files in this directory
                  1  home/nvim/default.nix
                  2  home/nvim/modules/ui.nix

                  workdesktop · started in N ms
```

The logo is converted to coloured text with `chafa` when the configuration is
built, so it needs no runtime dependency and works in both kitty and Neovide.
Its two blues are remapped to `base0D` and `base0C`, so it follows the
wallpaper like everything else. **(call)**
It replaces the "BASEDVIM" banner. **(call)**

### Motion

- Neovide: `pixiedust` cursor particles, echoing the Niri dust animation,
  tuned to stay subtle. Existing animation lengths stay.
- Terminal: kitty already draws a cursor trail, so no cursor plugin is added.
  Snacks scroll is capped at about 150 ms.
- Rounded Neovide floats, increased from the current 0.2 to suit Niri's 12 px
  window corners.

## System integration

- **Palette:** Nix passes Stylix colours into the Nixvim modules; no
  hard-coded hex values.
- **Opacity:** one source. The hard-coded `neovide_opacity = 0.8` and Stylix's
  0.78 currently both apply; only the Stylix value stays.
- **tmux:** the bar uses the same palette and shape as lualine, transparent
  with a coloured session block. `Ctrl-hjkl` crosses between nvim splits and
  tmux panes. tmux takes a key only when there is a pane in that direction, and
  passes it through to nvim, fzf, lazygit and Claude Code, where these keys
  already mean something. `prefix Ctrl-h/j/k/l` always sends the original key.
  **(call)**
- **nixd:** completes NixOS and Home Manager options from this flake,
  for the host currently in use, and nixpkgs packages from the pinned input.
- **Lazygit:** opens in a float with files opening in the current nvim.

## Languages

Every language gets a server, formatter and extra checks where a solid tool
exists, under the same keys. All tools come from Nix, including the Cucumber
server, which is currently a global npm install.

| Languages | Server | Formatter | Extra checks |
|---|---|---|---|
| TypeScript, JavaScript, Svelte, HTML, CSS | ts_ls, svelte, tailwindcss, html, cssls | prettier, or biome where configured | eslint or biome where configured |
| Rust | rust-analyzer (rustaceanvim) | rustfmt | clippy |
| Python | basedpyright | ruff | ruff |
| Go | gopls | goimports | staticcheck |
| Nix | nixd | alejandra | statix |
| Bash | bashls | shfmt | shellcheck |
| Nushell | nu's own | none | none |
| YAML, JSON, TOML | yamlls, jsonls, taplo, with schemas | prettier, taplo | none |
| Ansible | ansiblels | prettier | ansible-lint |
| C and C++ | clangd | clangd | clang-tidy |
| Zig, Java | zls, jdtls | from the server | none |
| SQL, Markdown, LaTeX, Lua, Cucumber, GDScript | one each; GDScript uses Godot's | where a solid one exists | none |

- A tool from the project's dev shell wins over the bundled one.
- Servers start only when a matching file opens.
- A tool missing from the pinned nixpkgs is reported, not silently skipped.
  Known gaps: the Cucumber server (we package it, or keep the npm install if
  that fails) and prettier's Svelte plugin (Svelte formats through its server).
- Emacs Lisp is out of scope. **(call)**

## Formatting on save

`<leader>tf` still toggles it, and `<leader>lf` formats on demand. A project's
own formatter configuration always wins. No message appears when nothing can
format.

Decided by the user: in a project that has not chosen a formatter, saving
formats only Rust, Go, Zig and Nix, which each have a widely used standard
formatter. Every other language is left alone on save and formatted with
`<leader>lf`. This also stops today's LSP formatting of TypeScript and others
on save in those projects.

## Key changes

All other current keys keep working, including `h`/`l`, `a`, `r`, `d`, `y`,
`x`, `p`, `z` and `H` in the tree.

| Key          | Change                                       |
| ------------ | -------------------------------------------- |
| `<leader>ln` | new: rename symbol with live preview         |
| `<leader>la` | new: code action                             |
| `<leader>lx` | new: diagnostics list (picker)               |
| `<leader>lf` | new: format now |
| `<leader>lI` | new: active and missing tools for this file |
| `<leader>r` | new: run the current file or project |
| `<leader>un` | new: notification history                    |
| `<leader>ut` | fixed: opens the colorscheme picker          |
| `<leader>fp` | fixed: later searches use the chosen project |
| `<leader>c`  | fixed: no longer closes splits               |
| `<leader>sP` | lists snacks pickers instead of Telescope's  |

`mini.diff` currently provides the only hunk keys (`gh`, `gH`, `[h`, `]h`,
`[H`, `]H`), so they are recreated on gitsigns, with `gh` still working as an
operator.

The colorscheme picker can only restore a named theme on cancel, so the Stylix
theme is registered under a name.

Projects are git repositories under `~/Code` and `~/uxtream`, plus `~/.nixos`
and recently used ones. This replaces today's list of every directory up to
three levels below home. **(call)**

Searches run from the current working directory. The existing picker exclusions
(`.git`, caches, `output/`, `data/`, notebooks) carry over.

## Performance

- Byte-compile Lua through Nixvim's `performance` options.
- Load plugins on first use where Nixvim supports it, such as completion on
  insert and `crates` on `Cargo.toml`.
- Plugin combining is optional, only if it measures faster without conflicts.
- Baseline on 2026-12-14, `nvim --headless --startuptime` on `flake.nix`:
  about 57 ms in `init.lua`, about 105 ms to opening buffers. Target: at least
  a third less to opening buffers. Report the result either way.

## Code structure

Keep `home/nvim/default.nix` plus `modules/`, one file per concern. Highlights
move into their own module. Lua lives in Nixvim options where an option
exists. Unused module arguments and commented-out blocks go.

## Verification

- `alejandra --check`, `just build`, and evaluation of all three hosts.
- The built nvim starts headless without errors or warnings on a sample
  file for every row in the Languages table, with the expected server attached
  and the formatter producing output.
- Every mapped key resolves to an existing command or function.
- Startup measured the same way as the baseline.
- Looks are judged by the user after `just home`, which the user runs.

## Order of work

Each step builds and is usable by itself:

1. Snacks migration and key parity.
2. Completion, languages, formatting and diagnostics.
3. Highlights, start screen, statusline and Neovide.
4. tmux integration.
5. Lazy loading and measurement.

## Left to the builder

Exact snacks layouts, lualine separators, particle settings, which plugins are
worth lazy loading, and how the palette and host reach the Nixvim modules.
