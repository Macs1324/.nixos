#!/usr/bin/env bash
# Prints the median milliseconds to the "opening buffers" line of --startuptime
# for a built Neovim configuration, so two configurations can be compared.
#
# Usage: nvim-startup.sh <nvim> [runs=20] [config-dir]
#   config-dir is an XDG config dir holding nvim/init.lua. It defaults to
#   .#nvim-config of this checkout, which is what Home Manager would install.
#   HOME and every XDG dir are private, so the user's own config and state are
#   never read.
#
# Exact command (from the repository root):
#   scripts/nvim-startup.sh "$(nix build --no-link --print-out-paths \
#     '.#homeConfigurations."macs@workdesktop".config.programs.nixvim.build.package')/bin/nvim" 20
# To measure another revision, run that command from a checkout of it, or pass
# that revision's `nix build --print-out-paths .#nvim-config` as config-dir.
#
# Baseline before the polish work: 105.57 ms (repeats 102.16, 108.36), opening
# flake.nix. These came from an earlier version of this script that never
# cleared the appended startuptime log, so each figure is a single first-run
# sample, not a median over 20 runs. Back to back, interleaved, under load
# average 10-36: old HEAD about 110 ms against about 74 ms for the final
# configuration. A clean re-measure on a quiet machine is still to be done.
set -euo pipefail

nvim=${1:?usage: nvim-startup.sh <nvim> [runs=20] [config-dir]}
runs=${2:-20}
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
config=${3:-$(cd "$root" && nix build --no-link --print-out-paths .#nvim-config)}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME=$tmp/home
export XDG_CONFIG_HOME=$config XDG_DATA_HOME=$tmp/data
export XDG_STATE_HOME=$tmp/state XDG_CACHE_HOME=$tmp/cache
mkdir -p "$HOME"

times=()
for ((i = 0; i < runs; i++)); do
  rm -f "$tmp/log" # --startuptime appends
  "$nvim" --headless --startuptime "$tmp/log" "$root/flake.nix" +qa
  t=$(awk '/opening buffers/ {print $1; exit}' "$tmp/log")
  if [[ -z $t ]]; then
    echo "nvim-startup.sh: no \"opening buffers\" line in the startuptime log of run $((i + 1))" >&2
    exit 1
  fi
  times+=("$t")
done

printf '%s\n' "${times[@]}" | sort -n | awk '{a[NR]=$1} END {print (NR % 2 ? a[(NR+1)/2] : (a[NR/2] + a[NR/2+1]) / 2)}'
