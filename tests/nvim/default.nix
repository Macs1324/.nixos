# Runs each *_spec.lua in a fresh headless nvim of the built editor.
{
  pkgs,
  nvim,
  # The XDG config dir Home Manager would build: nvim/init.lua and friends.
  config,
}:
pkgs.runCommand "nvim-tests" {
  nativeBuildInputs = [pkgs.git pkgs.coreutils pkgs.tmux];
} ''
  export HOME=$TMPDIR/home
  export XDG_CONFIG_HOME=${config} XDG_DATA_HOME=$HOME/.local/share
  export XDG_STATE_HOME=$HOME/.local/state XDG_CACHE_HOME=$HOME/.cache
  mkdir -p "$HOME"
  # Specs start child nvims from the same package.
  export NVIM_BIN=${nvim}/bin/nvim
  # Specs `require` the helpers and keys by name.
  export LUA_PATH="${./.}/?.lua;;"
  # A project spec runs git commits.
  git config --global user.email test@example.com
  git config --global user.name test
  git config --global init.defaultBranch main

  status=0
  export NVIM_TEST_DONE=$TMPDIR/spec-done
  for spec in ${./.}/*_spec.lua; do
    name=$(basename "$spec")
    echo "== $name"
    rm -f "$NVIM_TEST_DONE"
    # Commands run in order and a failing luafile does not stop the next one,
    # so a spec that errors or never calls T.run() is caught right after it.
    # The timeout catches a spec that hangs once started.
    rc=0
    timeout -k 10 120 "$NVIM_BIN" --headless "+luafile $spec" \
      '+lua if not vim.g.nvim_test_registered then io.stderr:write("spec never reached T.run()\n") vim.cmd("cquit 3") end' \
      || rc=$?
    if [ "$rc" -ne 0 ]; then
      echo "FAILED $name (exit $rc; 124 means timeout, 137 means it ignored SIGTERM and was killed, 3 means it never reached T.run())"
      status=1
    elif [ ! -e "$NVIM_TEST_DONE" ]; then
      echo "FAILED $name: exited 0 without completing T.run()"
      status=1
    fi
  done
  [ "$status" -eq 0 ] || exit 1
  touch $out
''
