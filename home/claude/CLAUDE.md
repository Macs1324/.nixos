# Global instructions

## Environment

- NixOS. There is no global `npm i -g`, `pip install`, or `apt`. For a one-off tool use `nix shell nixpkgs#<pkg> -c <cmd>` or `nix run nixpkgs#<pkg>`; for a project, look for a `flake.nix` / `shell.nix` and use `nix develop -c <cmd>`.
- Claude Code itself is configured from `~/.nixos/home/claude/`. Agents, commands and rules are read-only symlinks into the Nix store: change them there and run `just home`, never edit them in place. `~/.claude/settings.json` is writable, but every key declared in `default.nix` is reapplied on `just home`, so durable changes to those belong in Nix.
- Prefer `jq` for JSON in shell.

## How to work

- Read before you write. Find the existing pattern, then match it.
- Smallest diff that solves the problem. No drive-by refactors, no speculative abstractions, no new dependencies without saying why.
- Verification and git rules live in their own rule files; they always apply.

## Delegation

Specialised agents are available: `scout`, `architect`, `implementer`, `verifier`, `reviewer`, `security-reviewer`, `researcher`, `nix-engineer`. Use them when a task has separable phases or would otherwise flood the main context with file dumps. `/feature`, `/fix`, `/review`, and `/land` encode the standard pipelines. (`/ship` is Claude Code's built-in, which pushes and opens a PR; `/land` commits only.) For trivial changes, just do the work.
