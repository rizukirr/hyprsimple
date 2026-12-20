#!/bin/bash
# keep_small_panels_unscaled is taken out of install.sh and run on a copy of
# the shipped monitors.lua with a made-up /sys/class/drm.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP:?}"' EXIT

failures=0
pass() { printf 'ok - %s\n' "$1"; }
check() {
  if [[ $2 == "$3" ]]; then pass "$1"
  else printf 'not ok - %s (want %s, got %s)\n' "$1" "$3" "$2" >&2; failures=$((failures + 1)); fi
}

sed -n '/^keep_small_panels_unscaled() {/,/^}/p' "$REPO/install.sh" >"$TMP/funcs.sh"
check "install.sh defines the function" "$(grep -c 'scale = 1' "$TMP/funcs.sh")" 1
check "and calls it" "$(grep -cE '^keep_small_panels_unscaled( |$)' "$REPO/install.sh")" 1

cat >"$TMP/rules.lua" <<'LUA'
hl = { env = function() end, monitor = function(r) io.write(r.output, "=", r.scale, ";") end }
dofile(arg[1])
LUA

# rules <connector> <modes>: the rules monitors.lua sets after the function ran
# twice, since a second run must not add a second rule.
rules() {
  rm -rf "${TMP:?}/drm" "${TMP:?}/home"
  mkdir -p "$TMP/drm/$1" "$TMP/home/.config/hypr"
  printf '%b' "$2" >"$TMP/drm/$1/modes"
  cp "$REPO/.config/hypr/monitors.lua" "$TMP/home/.config/hypr/"
  HOME="$TMP/home" HYPRSIMPLE_DRM_DIR="$TMP/drm" \
    bash -euo pipefail -c 'source "$1"; keep_small_panels_unscaled >/dev/null; keep_small_panels_unscaled >/dev/null' _ "$TMP/funcs.sh" || echo "exit $?"
  lua "$TMP/rules.lua" "$TMP/home/.config/hypr/monitors.lua"
}

check "a 1080p panel gets scale 1, and other displays stay automatic" \
  "$(rules card1-eDP-1 '1920x1080\n1280x720\n')" "=auto;eDP-1=1;"
check "a 1200 line panel too" "$(rules card0-eDP-2 '1920x1200\n')" "=auto;eDP-2=1;"
check "a 1440p panel stays automatic" "$(rules card1-eDP-1 '2560x1440\n1920x1080\n')" "=auto;"
check "an external 1080p display stays automatic" "$(rules card1-HDMI-A-1 '1920x1080\n')" "=auto;"
check "a panel that lists no mode stays automatic" "$(rules card1-eDP-1 '')" "=auto;"

if ((failures > 0)); then
  printf '\n%s check(s) failed\n' "$failures" >&2
  exit 1
fi
printf '\nall checks passed\n'
