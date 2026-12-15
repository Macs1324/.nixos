# Starts tmux on a private socket with the generated config and delivers real
# keys through a client attached over a pty.
{
  pkgs,
  # The tmux.conf Home Manager generates.
  conf,
}:
pkgs.runCommand "tmux-tests" {
  nativeBuildInputs = [pkgs.tmux pkgs.util-linux pkgs.coreutils pkgs.gnugrep];
} ''
  export HOME=$TMPDIR/home TMUX_TMPDIR=$TMPDIR
  mkdir -p "$HOME" bin
  export SHELL=${pkgs.bash}/bin/bash
  unset TMUX
  export TERM=xterm-256color
  sock=$TMPDIR/test.sock
  t() { tmux -S "$sock" "$@"; }
  fail() { echo "FAILED: $*"; t kill-server 2>/dev/null || true; exit 1; }
  trap 't kill-server 2>/dev/null || true' EXIT

  # A program with a given process name that reports each key it reads, so the
  # name can be "nvim" without starting an editor.
  cat > bin/fakeprog <<'SH'
  #!${pkgs.bash}/bin/bash
  exec -a "$1" ${pkgs.bash}/bin/bash -c 'while IFS= read -rsn1 c; do printf "got:%q\n" "$c"; done'
  SH
  chmod +x bin/fakeprog

  start() { # start <command...>: a fresh server whose first pane runs it
    t kill-server 2>/dev/null || true
    t -f ${conf} new-session -d -x 80 -y 24 "$@"
    t set -g status off
  }
  # Type bytes through an attached client, so tmux's key tables apply.
  press() { # press <printf-format>
    { sleep 1; printf "$1"; sleep 1; } \
      | timeout 20 script -qec "stty cols 80 rows 24; tmux -S $sock attach" /dev/null >$TMPDIR/client.log 2>&1 || true
  }
  active() { t display -p '#{pane_index}'; }
  seen() { t capture-pane -p -t ":.$1"; }

  echo "== list-keys"
  start sleep 60
  root=$(t list-keys -T root)
  prefix=$(t list-keys -T prefix)
  for k in C-h C-j C-k C-l; do
    echo "$root" | grep -qE "bind-key +-T root +$k " || fail "no root binding for $k"
    echo "$prefix" | grep -E "bind-key +-T prefix +$k " | grep -q "send-keys $k" \
      || fail "prefix $k does not send $k"
  done

  echo "== moves between panes"
  start sleep 60
  t split-window -h sleep 60
  t select-pane -t 0
  press '\f'
  [ "$(active)" = 1 ] || fail "C-l did not move right (active pane $(active))"
  press '\b'
  [ "$(active)" = 0 ] || fail "C-h did not move left (active pane $(active))"

  echo "== vertical moves"
  start sleep 60
  t split-window -v sleep 60
  t select-pane -t 0
  press '\n'
  [ "$(active)" = 1 ] || fail "C-j did not move down"
  press '\v'
  [ "$(active)" = 0 ] || fail "C-k did not move up"

  echo "== one pane: the key reaches the program"
  start ${pkgs.bash}/bin/bash bin/fakeprog cat
  sleep 1
  press '\f'
  seen 0 | grep -qF "got:\$'\\f'" || fail "C-l did not reach the only pane: $(seen 0)"

  echo "== programs keep their keys"
  for prog in nvim vim fzf lazygit atuin .claude-wrapped; do
    echo "-- $prog"
    start ${pkgs.bash}/bin/bash bin/fakeprog "$prog"
    t split-window -h sleep 60
    t select-pane -t 0
    sleep 1
    press '\f'
    [ "$(active)" = 0 ] || fail "$prog lost focus on C-l"
    seen 0 | grep -qF "got:\$'\\f'" || fail "$prog did not receive C-l: $(seen 0)"
  done

  echo "== a plain program does not keep them"
  start ${pkgs.bash}/bin/bash bin/fakeprog cat
  t split-window -h sleep 60
  t select-pane -t 0
  sleep 1
  press '\f'
  [ "$(active)" = 1 ] || fail "cat kept C-l"

  echo "== prefix always sends the key"
  start ${pkgs.bash}/bin/bash bin/fakeprog cat
  t split-window -h sleep 60
  t select-pane -t 0
  sleep 1
  press '\x02\f'
  [ "$(active)" = 0 ] || fail "prefix C-l moved the pane"
  seen 0 | grep -qF "got:\$'\\f'" || fail "prefix C-l did not send C-l: $(seen 0)"

  echo "== bar"
  start sleep 60
  [ "$(t show -gv status-style)" != "" ] || fail "no status-style"
  echo "$(t show -gv status-style)" | grep -q 'bg=default' || fail "bar is not transparent"
  t show -gv status-left | grep -q 'bg=#' || fail "no coloured session block"

  echo PASS
  touch $out
''
