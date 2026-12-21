# Resume Claude with the nvim session: design

Status: approach B chosen in conversation 2026-12-21.

Items marked **(call)** were chosen by Claude.

## Intent

Restoring an nvim session should bring back the Claude Code conversation that
was open beside it, without `claude --resume` and its picker.

## Approaches

- A. Only the nvim split. Simplest; ignores Claude in tmux panes.
- **B. Split and tmux pane, each where it was (chosen).**
- C. Always the split. Consistent, but moves work out of tmux panes.

## Behaviour

- Quitting with a session worth saving also records the conversation in the
  Claude split and the one in a tmux pane. No Claude open: the record goes.
- The pane is one whose Claude runs in the same directory: nvim's own window
  first, then its tmux session, then any other, since each kitty window is a
  session of its own. Only one is recorded **(call)**.
- Restoring reopens the split, and a pane beside nvim, on those conversations.
  Focus stays in the code.
- A conversation that is still running is left alone.
- A conversation without a transcript (nothing was said) is skipped **(call)**.
- Outside tmux, a recorded pane comes back as the split if that is free
  **(call)**.

## How

Claude Code keeps `~/.claude/sessions/<pid>.json` for each running session
(id, directory). `macs.claude` matches those pids to the split's job or the
pane's process through /proc. The record lives in
`stdpath("data")/claude-sessions/`, not beside the sessions, where
mini.sessions would list it as one.

That file is internal to Claude Code. If a split's Claude is not found there,
restoring opens Claude's own picker in the split instead.
