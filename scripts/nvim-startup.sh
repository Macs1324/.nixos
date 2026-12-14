#!/usr/bin/env bash
# Prints the median milliseconds to the "opening buffers" line of --startuptime.
# Usage: nvim-startup.sh <nvim> [runs=20]
# Baseline before the polish work: 111.49 ms median over 20 runs (nvim opening flake.nix).
# The config is read from XDG_CONFIG_HOME as usual; only state and caches are isolated.
set -euo pipefail

nvim=${1:?usage: nvim-startup.sh <nvim> [runs=20]}
runs=${2:-20}
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# Keep shada and caches out of the user's real state.
export XDG_STATE_HOME=$tmp/state XDG_CACHE_HOME=$tmp/cache XDG_DATA_HOME=$tmp/data

times=()
for ((i = 0; i < runs; i++)); do
  "$nvim" --headless --startuptime "$tmp/log" "$root/flake.nix" +qa
  times+=("$(awk '/opening buffers/ {print $1; exit}' "$tmp/log")")
done

printf '%s\n' "${times[@]}" | sort -n | awk '{a[NR]=$1} END {print (NR % 2 ? a[(NR+1)/2] : (a[NR/2] + a[NR/2+1]) / 2)}'
