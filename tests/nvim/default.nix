# Runs each *_spec.lua in a fresh headless nvim of the built editor.
{
  pkgs,
  nvim,
  # Files Home Manager puts under ~/.config, keyed by path (nvim/init.lua, ...).
  configFiles,
}:
pkgs.runCommand "nvim-tests" {
  nativeBuildInputs = [pkgs.git];
} ''
  export HOME=$TMPDIR/home
  export XDG_CONFIG_HOME=$HOME/.config XDG_DATA_HOME=$HOME/.local/share
  export XDG_STATE_HOME=$HOME/.local/state XDG_CACHE_HOME=$HOME/.cache
  mkdir -p "$HOME"
  ${pkgs.lib.concatStrings (pkgs.lib.mapAttrsToList (name: src: ''
      mkdir -p "$XDG_CONFIG_HOME/$(dirname ${name})"
      ln -s ${src} "$XDG_CONFIG_HOME/${name}"
    '')
    configFiles)}
  # Specs start child nvims from the same package.
  export NVIM_BIN=${nvim}/bin/nvim
  # Specs `require` the helpers and keys by name.
  export LUA_PATH="${./.}/?.lua;;"
  # A project spec runs git commits.
  git config --global user.email test@example.com
  git config --global user.name test
  git config --global init.defaultBranch main

  status=0
  for spec in ${./.}/*_spec.lua; do
    echo "== $(basename "$spec")"
    "$NVIM_BIN" --headless "+luafile $spec" || status=1
  done
  [ "$status" -eq 0 ] || exit 1
  touch $out
''
