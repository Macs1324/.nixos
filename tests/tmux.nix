# Starts tmux on a private socket with the generated config and delivers real
# keys through a client attached over a pty.
{
  pkgs,
  # The tmux.conf Home Manager generates.
  conf,
  # The text of the Home Manager activation step that reloads running servers.
  reload,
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
  fail() { echo "FAILED: $*"; echo "--- client log:"; tail -c 400 $TMPDIR/client.log | tr "\\033" "~"; echo "--- panes:"; for i in 0 1; do echo "pane $i:"; seen $i; done; t kill-server 2>/dev/null || true; exit 1; }
  trap 't kill-server 2>/dev/null || true' EXIT

  # A program with a given process name that reports each key it reads, so the
  # name can be "nvim" without starting an editor. It says "ready" once the
  # terminal is raw, so keys are not typed into a cooked line.
  cat > bin/fakeprog <<'SH'
  #!${pkgs.bash}/bin/bash
  exec -a "$1" ${pkgs.bash}/bin/bash -c 'stty -echo -icanon; echo ready; while IFS= read -rsn1 c; do printf "got:%q\n" "$c"; done'
  SH
  chmod +x bin/fakeprog

  # waitfor <command...>: retry for about 10 s until the command succeeds.
  waitfor() {
    for _ in $(seq 100); do
      if "$@" 2>/dev/null; then return 0; fi
      sleep 0.1
    done
    return 1
  }
  active() { t display -p '#{pane_index}'; }
  seen() { t capture-pane -p -t ":.$1"; }
  has_client() { [ -n "$(t list-clients)" ]; }
  is_active() { [ "$(active)" = "$1" ]; }
  got_l() { seen "$1" | grep -qF "got:\$'\\f'"; }
  is_ready() { seen "$1" | grep -qF ready; }

  start() { # start <command...>: a fresh server whose first pane runs it
    t kill-server 2>/dev/null || true
    t -f ${conf} new-session -d -x 80 -y 24 "$@"
    t set -g status off
  }
  # startfake <name> [split]: pane 0 runs a fake program called <name>.
  startfake() {
    start ${pkgs.bash}/bin/bash bin/fakeprog "$1"
    if [ -n "''${2:-}" ]; then
      t split-window -h sleep 300
      t select-pane -t 0
    fi
    waitfor is_ready 0 || fail "$1 never became ready: $(seen 0)"
  }
  # press <printf-format> <condition...>: type bytes through an attached client,
  # so tmux's key tables apply, and wait (bounded) until the condition holds.
  press() {
    fmt=$1; shift
    {
      waitfor has_client
      printf "$fmt"
      waitfor "$@" || true
      # script only ends with the client, which stdin closing does not do.
      t detach-client 2>/dev/null || true
    } | timeout 30 script -qec "stty cols 80 rows 24; tmux -S $sock attach" /dev/null >$TMPDIR/client.log 2>&1 || true
  }

  # The activation step defines its side effects through HM's run helper.
  { echo 'run() { "$@"; }'; cat ${pkgs.writeText "reload.sh" reload}; } > reload.sh
  echo "== reload with no server"
  res=$(PATH=${pkgs.tmux}/bin:$PATH bash reload.sh 2>&1) || fail "reload failed with no server: $res"
  [ -z "$res" ] || fail "reload printed with no server: $res"

  echo "== reload with a live server and a stale socket"
  rdir=$TMPDIR/tmux-$(id -u)
  mkdir -p "$rdir"
  chmod 700 "$rdir"
  touch "$rdir/default-\$0-vimbridge"
  tmux -S "$rdir/stale" -f /dev/null new-session -d sleep 300
  kill -9 "$(tmux -S "$rdir/stale" display -p '#{pid}')"
  [ -S "$rdir/stale" ] || fail "no stale socket to test with"
  tmux -S "$rdir/default" -f /dev/null new-session -d sleep 300
  tmux -S "$rdir/default" show -gv status-left | grep -qF vimbridge && fail "status-left already has vimbridge"
  res=$(PATH=${pkgs.tmux}/bin:$PATH bash reload.sh 2>&1) || fail "reload failed: $res"
  [ -z "$res" ] || fail "reload printed: $res"
  tmux -S "$rdir/default" show -gv status-left | grep -qF vimbridge || fail "live server was not reloaded"
  tmux -S "$rdir/default" kill-server

  echo "== list-keys"
  start sleep 300
  root=$(t list-keys -T root)
  prefix=$(t list-keys -T prefix)
  for k in C-h C-j C-k C-l; do
    echo "$root" | grep -qE "bind-key +-T root +$k " || fail "no root binding for $k"
    echo "$prefix" | grep -E "bind-key +-T prefix +$k " | grep -q "send-keys $k" \
      || fail "prefix $k does not send $k"
  done

  echo "== moves between panes"
  start sleep 300
  t split-window -h sleep 300
  t select-pane -t 0
  press '\f' is_active 1
  is_active 1 || fail "C-l did not move right (active pane $(active))"
  press '\b' is_active 0
  is_active 0 || fail "C-h did not move left (active pane $(active))"

  echo "== vertical moves"
  start sleep 300
  t split-window -v sleep 300
  t select-pane -t 0
  press '\n' is_active 1
  is_active 1 || fail "C-j did not move down"
  press '\v' is_active 0
  is_active 0 || fail "C-k did not move up"

  echo "== one pane: the key reaches the program"
  startfake cat
  press '\f' got_l 0
  got_l 0 || fail "C-l did not reach the only pane"

  echo "== programs keep their keys"
  for prog in nvim vim vimdiff nvimdiff view fzf lazygit atuin .nvim-wrapped; do
    echo "-- $prog"
    startfake "$prog" split
    press '\f' got_l 0
    is_active 0 || fail "$prog lost focus on C-l"
    got_l 0 || fail "$prog did not receive C-l"
  done

  # Claude is left with tmux, so Ctrl-h/j/k/l leave a Claude pane too.
  echo "== other names do not keep them"
  for prog in cat nvim-foo myvim vimx2 claude-code claude .claude-wrapped; do
    echo "-- $prog"
    startfake "$prog" split
    press '\f' is_active 1
    is_active 1 || fail "$prog kept C-l"
  done

  echo "== prefix always sends the key"
  startfake cat split
  press '\x02\f' got_l 0
  is_active 0 || fail "prefix C-l moved the pane"
  got_l 0 || fail "prefix C-l did not send C-l"

  echo "== bar"
  start sleep 300
  [ "$(t show -gv status-style)" != "" ] || fail "no status-style"
  echo "$(t show -gv status-style)" | grep -q 'bg=default' || fail "bar is not transparent"
  t show -gv status-left | grep -q 'bg=#' || fail "no coloured session block"
  # nvim's status line (vim-tpipeline) sits after the session block and on the
  # right, with the window list centred between them.
  t show -gv status-left | grep -qF '#(cat #{socket_path}-\#{session_id}-vimbridge)' || fail "nvim's left status is not embedded"
  t show -gv status-right | grep -qF '#(cat #{socket_path}-\#{session_id}-vimbridge-R)' || fail "nvim's right status is not embedded"
  [ "$(t show -gv status-justify)" = absolute-centre ] || fail "window list is not centred"
  t show-environment -g CLAUDE_CODE_AUTO_CONNECT_IDE | grep -qx 'CLAUDE_CODE_AUTO_CONNECT_IDE=1' \
    || fail "Claude in a pane does not auto-connect to nvim"

  echo PASS
  touch $out
''
