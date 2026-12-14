# Neovim Polish Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Turn the Nixvim config into a cohesive, Stylix-coloured editor with consistent tooling for every installed language.

**Architecture:** `snacks.nvim` supplies most UI and `blink.cmp` completion. Nix modules hold settings. Logic that needs tests lives in small Lua modules under `home/nvim/lua/macs/`, installed through Nixvim's `extraFiles`. A sandboxed Nix test builds the real nvim package and runs Lua specs headless.

**Tech Stack:** Nixvim, Stylix, snacks.nvim, blink.cmp, conform.nvim, gitsigns, tmux, Neovide. Versions are those in `flake.lock`.

**Spec:** `docs/superpowers/specs/2026-12-14-nvim-polish-design.md`

## Global Constraints

- Never change `flake.lock` or run `nix flake update`.
- Never run `just home` or `just switch`; the user activates.
- Never push. Commit only if the user approved commits for this work; otherwise skip the commit steps. Stage named files only.
- Flakes ignore untracked files: `git add -N <file>` every new file before building.
- Format Nix with `alejandra`. No hex colours outside Stylix.
- Existing keys keep their meaning except those in the spec's "Key changes".
- No debugger, test runner or AI plugin. Nothing opens by itself except the start screen.
- All three hosts must evaluate: `macs@workdesktop`, `macs@worklaptop`, `macs@homedesktop`.

## Review Focus

1. Saving while the file has a syntax error, or the formatter is missing or slow: the file is still written, unchanged, with at most one notification. (Task 6)
2. A formatter config in `$HOME` or above the git root: it does not count as the project's choice. (Task 6)
3. Search exclusions: `data/` and `output/` are skipped at the search root only; `src/data/x` is still found. (Task 2)
4. Cutting and pasting in the tree onto an existing name: it asks, and never overwrites silently. (Task 2)
5. A lone file outside any project: it opens without server errors. (Task 5)

## File Structure

| File                                                             | Responsibility                                                               |
| ---------------------------------------------------------------- | ---------------------------------------------------------------------------- |
| `home/nvim/default.nix`                                          | enable, imports, globals, clipboard, Neovide program                         |
| `home/nvim/modules/snacks.nix`                                   | new: snacks settings (picker, explorer, notifier, indent, scroll, and so on) |
| `home/nvim/modules/finder.nix`                                   | picker keymaps only                                                          |
| `home/nvim/modules/file-explorer.nix`                            | explorer source settings and key                                             |
| `home/nvim/modules/completion.nix`                               | blink, autopairs                                                             |
| `home/nvim/modules/languages.nix`                                | new: servers, linters and tool packages per language                         |
| `home/nvim/modules/formatting.nix`                               | new: conform                                                                 |
| `home/nvim/modules/lsp.nix`                                      | LSP keys, diagnostics display, rename                                        |
| `home/nvim/modules/highlights.nix`                               | new: palette, highlight groups, `stylix` colorscheme                         |
| `home/nvim/modules/dashboard.nix`                                | new: logo derivation and start screen                                        |
| `home/nvim/modules/ui.nix`                                       | lualine, noice, which-key, mini modules                                      |
| `home/nvim/lua/macs/{format,run,tools,hunks,ruler,explorer}.lua` | new: tested logic                                                            |
| `home/tmux.nix`                                                  | new: tmux, moved out of `home/programs.nix`                                  |
| `tests/nvim/`                                                    | new: `default.nix`, `helpers.lua`, `*_spec.lua`, `fixtures/`                 |

Modules receive Home Manager's config as the `hmConfig` argument. The palette is `hmConfig.lib.stylix.colors.withHashtag`.

---

### Task 1: Test harness and baseline

**Files:** Create `tests/nvim/default.nix`, `tests/nvim/helpers.lua`, `tests/nvim/smoke_spec.lua`, `scripts/nvim-startup.sh`. Modify `flake.nix` (the `tests` set) and `Justfile` (`check`).

**Interfaces — Produces:**

- `nix build .#nvim-tests` builds `homeConfigurations."macs@workdesktop".config.programs.nixvim.build.package` and runs each `*_spec.lua` in a fresh headless nvim, with `HOME` and the XDG directories inside the sandbox. It fails on any failed test or any text in `v:errmsg`.
- `helpers.lua`: `T.test(name, fn)`, `T.eq(actual, expected)`, `T.wait(ms, fn) -> boolean`, `T.project(files: table<string,string>) -> dir` (temporary git repo), `T.has_map(mode, lhs) -> boolean`, `T.run()` (exits non-zero on failure).
- `scripts/nvim-startup.sh <nvim> [runs=20]` prints the median milliseconds to the "opening buffers" line of `--startuptime` on `flake.nix`.

- [ ] **Step 1:** Write `smoke_spec.lua`: `vim.g.mapleader == " "`; `:messages` is empty after start; every current normal-mode mapping listed in `home/nvim/modules/*.nix` passes `T.has_map`. Store that list in `tests/nvim/keys.lua`, since later tasks reuse it.
- [ ] **Step 2:** Add a deliberately failing test. Run `nix build .#nvim-tests -L`. Expected: build fails and names the test. Remove it.
- [ ] **Step 3:** Run again. Expected: PASS against today's config.
- [ ] **Step 4:** Run `scripts/nvim-startup.sh` on the built package; record the median at the top of the script as a comment. Expected: near 105 ms.
- [ ] **Step 5:** Run `shellcheck scripts/nvim-startup.sh`, then commit `add nvim test harness`.

### Task 2: Move the UI to snacks

**Files:** Create `modules/snacks.nix`, `lua/macs/explorer.lua`, `tests/nvim/snacks_spec.lua`. Modify `finder.nix`, `file-explorer.nix`, `git.nix`, `ui.nix`, `ux.nix`, `navigation.nix`, `default.nix`.

**Interfaces — Produces:** global `Snacks`; `require("macs.explorer").cut(picker)` and `.paste(picker)`.

- [ ] **Step 1:** Write failing tests:
  - every key in `keys.lua` still maps, plus `<leader>un`
  - `require("telescope")`, `nvim-tree`, `notify`, `ibl`, `neoscroll` and `mini.starter` all fail to load
  - with `data/a.txt`, `src/data/b.txt` and `x.ipynb` in a project, the files picker finds only `src/data/b.txt`
  - with two splits on one buffer, `<leader>c` leaves two windows
  - selecting a project in `<leader>fp` changes `vim.fn.getcwd()`, and a following `<leader>ff` uses it
  - `cut` then `paste` moves a file; when the target exists, the original content of both files is unchanged until the prompt is confirmed
- [ ] **Step 2:** Run `nix build .#nvim-tests -L`. Expected: FAIL on the new tests.
- [ ] **Step 3:** Enable snacks modules: picker, explorer, notifier, indent, scroll, lazygit, bufdelete, statuscolumn, bigfile, quickfile, words, input. Values:
  - `scroll`: total 150 ms, `enabled` false when `vim.g.neovide` is set
  - `notifier`: timeout 5000, bottom up, as today
  - `picker.exclude`: `.git`, `.mypy_cache`, `__pycache__`, `*.ipynb`, and root-anchored `/output` and `/data`
  - `projects`: `dev = ["~/Code" "~/uxtream"]`, `projects = ["~/.nixos"]`, patterns `[".git"]`, confirm changes directory then opens files
  - `explorer`: right side, width 30, line numbers, dotfiles and ignored files hidden, `replace_netrw` on
- [ ] **Step 4:** Explorer keys: `l` and `<cr>` open, `h` close, `z` close all, `a`, `r`, `d`, `y`, `x` cut, `p` paste, `H` toggles hidden and ignored together. Snacks has no cut, so `macs.explorer` supplies `x` and `p`.
- [ ] **Step 5:** Port all `finder.nix` keys one to one to snacks sources. Delete `vim.g.initial_cwd`. `<leader>sT` keeps its TODO/FIX/FIXME filter. `<leader>ut` and `<leader>sc` open `colorschemes`.
- [ ] **Step 6:** Remove the replaced plugins, `mini.indentscope` and unused module arguments. Keep noice; its notifications use the snacks notifier.
- [ ] **Step 7:** Run the tests. Expected: PASS. Commit `replace telescope, nvim-tree and friends with snacks`.

### Task 3: Git hunks on gitsigns

**Files:** Create `lua/macs/hunks.lua`, `tests/nvim/hunks_spec.lua`. Modify `git.nix`, `ui.nix`.

**Interfaces — Produces:** `require("macs.hunks").operator(action: "stage"|"reset") -> string`, for expression mappings.

- [ ] **Step 1:** Failing tests in a project with two changed hunks: `]h`, `[h`, `]H` and `[H` land on the right lines; `ghgh` stages only the hunk under the cursor (check `git diff --cached`); `ghG` stages both; `gHgh` restores the hunk's text; visual `gh` stages only the selected lines.
- [ ] **Step 2:** Run. Expected: PASS for today's `mini.diff`. This proves the tests describe current behaviour.
- [ ] **Step 3:** Remove `mini.diff`. Run. Expected: FAIL.
- [ ] **Step 4:** Implement with `operatorfunc`, passing `{start, end}` lines to gitsigns, plus a `gh` hunk text object in operator-pending mode. Run. Expected: PASS. Commit `move hunk keys to gitsigns`.

### Task 4: Completion on blink.cmp

**Files:** Modify `completion.nix`. Create `tests/nvim/completion_spec.lua`.

- [ ] **Step 1:** Failing tests: `cmp` and `luasnip` do not load; typing a prefix of a buffer word shows the menu with nothing selected; `<CR>` then inserts a newline; `<Tab>` then `<CR>` accepts the first item; `<leader>tc` stops the menu in that buffer only and turns it back on.
- [ ] **Step 2:** Configure blink: sources `lsp`, `snippets`, `path`, `buffer`; `preselect = false`, `auto_insert = true`; auto brackets on; documentation shown automatically; rounded borders; `signature.enabled = false` (noice shows it); `cmdline.enabled = false` (as today). Use the prebuilt Nix fuzzy library, never a download.
- [ ] **Step 3:** Keys: `<C-p>`, `<C-n>`, arrows, `<C-u>`/`<C-d>` scroll docs, `<C-Space>`, `<C-e>`, `<CR>`, `<Tab>`/`<S-Tab>` (menu, then snippet, then fallback), `<C-j>`/`<C-k>` snippet jumps in insert and select mode.
- [ ] **Step 4:** Keep autopairs without its cmp hook. Keep `updatetime = 300` and `timeoutlen = 500`, moved to `opts`. Run. Expected: PASS. Commit `replace nvim-cmp with blink`.

### Task 5: Language servers

**Files:** Create `modules/languages.nix`, `tests/nvim/lsp_spec.lua`, `tests/nvim/fixtures/<language>/`. Modify `lsp.nix`, `rust.nix`, `default.nix`.

**Interfaces — Produces:** the Lua global `vim.g.macs_tools`, generated by Nix: `table<filetype, {servers: string[], tools: string[]}>`.

- [ ] **Step 1:** Failing test: opening each fixture attaches the expected server within 30 s: ts_ls, svelte, html, cssls, tailwindcss (with a config), rust-analyzer, basedpyright and ruff, gopls, nixd, bashls, nushell, yamlls, jsonls, taplo, ansiblels, clangd, zls, jdtls, sqls, marksman, texlab, lua_ls. For GDScript check only that the config exists, since its server is the running Godot editor.
- [ ] **Step 2:** Failing tests: eslint and biome attach only with their config file; a lone file of each language in an empty directory leaves `v:errmsg` empty; a fake `gopls` earlier on `PATH` is the one started.
- [ ] **Step 3:** Use Nixvim's `lsp.servers.<name>` with `packageFallback = true`, so project tools win. Other tools go in `extraPackagesAfter`. Add `direnv` so switching project loads its allowed environment.
- [ ] **Step 4:** Server settings: gopls `staticcheck = true`; clangd `--clang-tidy`; rust-analyzer checks with clippy; yamlls and jsonls use SchemaStore from Nix; ruff hover off; lua_ls knows `vim`. Register filetype `yaml.ansible` for `playbooks/`, `roles/*/{tasks,handlers,defaults,vars}/` and `site.yml`.
- [ ] **Step 5:** nixd: nixpkgs from this flake's input; NixOS options from `nixosConfigurations.<host>` and Home Manager options from `homeConfigurations."macs@<host>"`, with the host read at runtime from `vim.uv.os_gethostname()`. Test that the generated expression contains the host. `statix` runs through `plugins.lint`.
- [ ] **Step 6:** Package `@cucumber/language-server` with `buildNpmPackage` in `lib/cucumber-language-server.nix` and add a fixture test. If its native modules do not build after one focused attempt, drop the file, keep `package = null`, and tell the user.
- [ ] **Step 7:** Run. Expected: PASS. Commit `add servers for every installed language`.

### Task 6: Formatting

**Files:** Create `modules/formatting.nix`, `lua/macs/format.lua`, `tests/nvim/format_spec.lua`. Modify `lsp.nix`.

**Interfaces — Produces:**

- `require("macs.format").project_choice(bufnr) -> string|nil`: `"prettier"`, `"biome"`, `"ruff"`, `"stylua"`, `"taplo"`, `"sqlfluff"`, `"clang-format"`, `"treefmt"` or nil
- `.on_save(bufnr) -> boolean`
- `.formatters(bufnr) -> string[]`, used by conform

Project markers, searched upward from the file and never above the git root. Outside git, only the file's own directory counts.

| Choice   | Markers                                                                                                                   |
| -------- | ------------------------------------------------------------------------------------------------------------------------- |
| prettier | `.prettierrc*`, `prettier.config.*`, `prettier` key in `package.json`                                                     |
| biome    | `biome.json`, `biome.jsonc`                                                                                               |
| ruff     | `ruff.toml`, `.ruff.toml`, `[tool.ruff` in `pyproject.toml`                                                               |
| others   | `stylua.toml`, `.stylua.toml`; `taplo.toml`, `.taplo.toml`; `.sqlfluff`; `.clang-format`; `treefmt.toml` (Nix files only) |

- [ ] **Step 1:** Failing tests for `on_save`: true for rust, go, zig and nix with no markers; false for typescript, svelte, python, lua, sh, markdown, yaml, c and java with no markers; true for each once its marker exists; false after `<leader>tf`; false for a marker only above the git root.
- [ ] **Step 2:** Failing behaviour tests: badly formatted Nix is formatted on `:w`; badly formatted Python is not, but `<leader>lf` formats it; Rust with a syntax error is written unchanged; a formatter that sleeps 5 s does not block `:w` beyond 1 s; a filetype with no formatter gives no message.
- [ ] **Step 3:** Implement. Defaults for `<leader>lf`: prettier (JS, TS, CSS, HTML, JSON, YAML, Markdown), biome where chosen, ruff_format, goimports, alejandra, shfmt, taplo, stylua, sqlfluff (dialect postgres unless configured), tex-fmt, gdformat, rustfmt. Svelte, C, C++, Zig and Java use their server. Save timeout 1000 ms. Keep the `:ToggleAutoFormat` command.
- [ ] **Step 4:** Run. Expected: PASS. Commit `add consistent formatting`.

### Task 7: Diagnostics, rename, run and tool report

**Files:** Create `lua/macs/run.lua`, `lua/macs/tools.lua`, `tests/nvim/run_spec.lua`. Modify `lsp.nix`, `ui.nix`.

**Interfaces — Produces:**

- `require("macs.run").command(bufnr) -> {cmd: string[], cwd: string}|nil`
- `require("macs.tools").report(bufnr) -> {active: string[], missing: string[]}`, using `vim.g.macs_tools`

- [ ] **Step 1:** Failing tests for `command`, first match wins:

| Situation                          | Command                                               |
| ---------------------------------- | ----------------------------------------------------- |
| Rust with `Cargo.toml`             | `cargo run`                                           |
| Go with `go.mod`                   | `go run .` in the file's directory                    |
| Zig with `build.zig` / without     | `zig build run` / `zig run <file>`                    |
| JS, TS, Svelte with a `dev` script | `bun`, `pnpm` or `npm` `run dev`, chosen by lockfile  |
| JS or TS otherwise                 | `bun <file>`                                          |
| Python, Bash, Nushell, Java        | `python3`, `bash`, `nu`, `java` with the file         |
| Lua                                | `nvim -l <file>`                                      |
| C, C++ with a `Makefile`           | `make`                                                |
| LaTeX                              | `latexmk -pdf <file>`                                 |
| anything else                      | nil, with the message "Nothing to run for <filetype>" |

- [ ] **Step 2:** Failing test for `report`: with a server removed from `PATH`, it is listed under `missing`.
- [ ] **Step 3:** Implement. `<leader>r` saves the file, then runs in a snacks terminal at the bottom that stays open. `<leader>lI` shows the report in a float. Add `<leader>ln` (inc-rename), `<leader>la` (code action), `<leader>lx` (diagnostics picker) and which-key labels. Enable tiny-inline-diagnostic for the cursor line, with `virtual_text` still false.
- [ ] **Step 4:** Add the new keys to `keys.lua`. Run. Expected: PASS. Commit `add run, rename and tool report`.

### Task 8: One look

**Files:** Create `modules/highlights.nix`, `lua/macs/ruler.lua`, `tests/nvim/look_spec.lua`. Modify `ui.nix`, `treesitter.nix`.

**Interfaces — Produces:** colorscheme `stylix` (`colors/stylix.lua` through `extraFiles`); `require("macs.ruler").setup({column = 80, char = "│"})`.

- [ ] **Step 1:** Failing tests: `vim.g.colors_name == "stylix"`; `FloatBorder`, `SnacksPickerBorder`, `BlinkCmpMenuBorder` and `NoiceCmdlinePopupBorder` share one foreground (`base03`); float titles use `base0E`; the groups in today's `clear_ui_backgrounds` have no background; `:colorscheme habamax` then `:colorscheme stylix` restores all of these; `virt-column` does not load.
- [ ] **Step 2:** Move `clear_ui_backgrounds` into `highlights.nix` and define every group there from the palette, re-applied on `ColorScheme`. Accent `base0D`.
- [ ] **Step 3:** Implement `ruler` with a decoration provider that uses only `ephemeral = true` extmarks in `on_line`, and never clears or edits marks during redraw. It skips non-file buffers and lines longer than 80 columns. Remove virt-column.
- [ ] **Step 4:** Stress test: 2,000 random edits, undos and scrolls with `:redraw` in a Markdown file with Nix and Rust code blocks. Expected: no crash. This guards the ruler; it does not prove the two highlighting crashes are gone.
- [ ] **Step 5:** Lualine: left mode, branch, diff; right diagnostics, LSP name, filetype, position. Remove the treesitter `incremental_selection` block, which the pinned version no longer has.
- [ ] **Step 6:** Run. Expected: PASS. Commit `unify the look around the palette`.

### Task 9: Start screen and Neovide

**Files:** Create `modules/dashboard.nix`, `tests/nvim/dashboard_spec.lua`. Modify `neovide.nix`, `default.nix`, `ui.nix`.

- [ ] **Step 1:** Failing tests: plain `nvim` shows filetype `snacks_dashboard`; `nvim file` does not; `nvim dir` opens the explorer; the dashboard text contains "Find file", "Find text", "Projects", "NixOS config", "Quit" and the hostname; the logo file contains colour escapes and is at most 18 lines.
- [ ] **Step 2:** Build the logo with ImageMagick (greyscale, normalise, `+level-colors base0D,base0C`, alpha kept), then `chafa --format symbols --size 36x16`. Show it with a dashboard `terminal` section running `cat`.
- [ ] **Step 3:** Sections as in the spec: keys `f w p c q`, then recent files for the current directory. Snacks' own `startup` section needs lazy.nvim, so measure from the top of `init.lua` to `UIEnter` and print `<host> · started in N ms`.
- [ ] **Step 4:** Neovide: `neovide_cursor_vfx_mode = "pixiedust"` at low density, larger floating corner radius. Delete the hard-coded opacity so only Stylix's 0.78 applies. Keep all other values.
- [ ] **Step 5:** Run. Expected: PASS. Commit `add start screen and neovide particles`.

### Task 10: tmux

**Files:** Create `home/tmux.nix`, `tests/tmux.nix`. Modify `home/programs.nix`, `home/default.nix`, `flake.nix`, `navigation.nix`.

- [ ] **Step 1:** Failing test, `nix build .#tmux-tests`: start tmux on a private socket with the generated config. `list-keys` shows root bindings for `C-h/j/k/l` and prefix bindings that send the same key. Then, through a client attached with `script`, `C-l` moves right with two panes, and with one pane the key reaches the program.
- [ ] **Step 2:** Move the tmux block to `home/tmux.nix` unchanged, then add the bindings. Each passes the key through when the pane runs vim, nvim, fzf, lazygit, atuin or claude, or when `#{pane_at_left}` (and so on) is 1; otherwise it selects the pane. Check the real process names with `ps` first, since Nix wrappers rename programs.
- [ ] **Step 3:** Enable `tmux-navigator` in nvim with wrapping off, replacing the four `<C-w>` maps.
- [ ] **Step 4:** Style the bar from the palette: transparent, a `base0D` session block matching lualine's mode block, current window in the accent colour. Keep every existing setting and comment.
- [ ] **Step 5:** Run both test packages. Expected: PASS. Commit `share keys and look with tmux`.

### Task 11: Startup and final checks

**Files:** Modify `default.nix` and the modules concerned; `README.md` if its nvim line is out of date.

- [ ] **Step 1:** Measure the median with `scripts/nvim-startup.sh`.
- [ ] **Step 2:** Turn on `performance.byteCompileLua` (init, configs, plugins). Lazy load with lz-n: blink on `InsertEnter`, crates on `Cargo.toml`, render-markdown on its filetype, inc-rename on command, lint and conform on file events. Measure after each; keep only changes that help.
- [ ] **Step 3:** Try `combinePlugins`; keep it only if it is faster and every test passes.
- [ ] **Step 4:** Target: at least a third below the Task 1 median. Report the real number either way.
- [ ] **Step 5:** Run `just check`, `just build`, `nix build .#nvim-tests .#tmux-tests -L`, and evaluate all three home configurations. Expected: all succeed; paste any failure verbatim.
- [ ] **Step 6:** Commit `speed up nvim startup`. Give the user a short list of things to look at after `just home`: start screen, picker, tree, floats, Neovide particles, tmux bar.
