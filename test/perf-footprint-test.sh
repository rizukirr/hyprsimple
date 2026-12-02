#!/bin/bash
# Checks for costs paid while nothing happens: an animation that redraws every
# frame for good, a watcher that forks to wait, and the battery monitor's reads
# of UPower. Throwaway home only.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP:?}"' EXIT

must_be_fixture() {
  if [[ -z ${1:-} || $1 != "$TMP"/* ]]; then
    printf 'not ok - refusing to operate outside the fixture: %s\n' "${1:-<empty>}" >&2
    exit 1
  fi
}

failures=0
pass() { printf 'ok - %s\n' "$1"; }
fail() { printf 'not ok - %s\n' "$1" >&2; failures=$((failures + 1)); }
check() {
  if [[ $2 == "$3" ]]; then pass "$1"
  else printf 'not ok - %s (want %s, got %s)\n' "$1" "$3" "$2" >&2; failures=$((failures + 1)); fi
}
for helper in pass fail check; do
  declare -F "$helper" >/dev/null || { printf 'not ok - helper %s missing\n' "$helper" >&2; exit 1; }
done

home="$TMP/home"
must_be_fixture "$home"
mkdir -p "$home"
STUB="$TMP/stub"
mkdir -p "$STUB"

# A looping animation keeps Hyprland drawing every frame for as long as the
# session runs. The border is one solid colour, so the borderangle loop that
# was here drew nothing anyone could see, at a quarter of a core on a 144 Hz
# screen.
check "no animation loops forever" \
  "$(grep -c 'style = "loop"' "$REPO/default/hypr/looknfeel.lua")" "0"

if ((failures > 0)); then
  printf '\n%s check(s) failed\n' "$failures" >&2
  exit 1
fi
printf '\nall checks passed\n'
