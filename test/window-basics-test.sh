#!/bin/bash
# The basic window keys: fullscreen, a scratchpad you can get back from, window
# and workspace cycling, swapping, tabbed groups, popping a window out, and the
# touchpad swipe between workspaces.
#
# Three things are checked. Every one of those keys is bound. No key is bound
# twice across the files hyprsimple ships, because Hyprland runs both binds
# and one silently changes what the other does. And every dispatcher the
# bindings name exists in the Hyprland that is installed, where one is: a bind
# whose action is a Lua function only calls its dispatchers on a key press, so
# a misspelt one there passes every config check and fails only in use.
#
# Nothing here runs against the live session. Hyprland's --verify-config reads
# a copy of the config under a throwaway HOME and never starts a compositor.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP:?}"' EXIT

failures=0
pass() { printf 'ok - %s\n' "$1"; }
fail() { printf 'not ok - %s\n' "$1" >&2; failures=$((failures + 1)); }
check() {
  if [[ $2 == "$3" ]]; then pass "$1"
  else printf 'not ok - %s (want %s, got %s)\n' "$1" "$3" "$2" >&2; failures=$((failures + 1)); fi
}

BINDS=("$REPO"/default/hypr/bindings/*.lua "$REPO"/.config/hypr/bindings/*.lua)
# Every shipped key, comments dropped, one per line.
keys=$(sed 's/^[[:space:]]*--.*//' "${BINDS[@]}" | grep -oE 'hl\.bind\("[^"]+"' | sed -E 's/hl\.bind\("(.*)"/\1/')

bound() { grep -cxF "$1" <<<"$keys"; }
for key in "SUPER + SHIFT + F" "SUPER + ALT + F" "SUPER + CTRL + S" "ALT + TAB" "ALT + SHIFT + TAB" \
  "SUPER + TAB" "SUPER + SHIFT + TAB" "SUPER + CTRL + TAB" "SUPER + SHIFT + J" \
  "SUPER + ALT + H" "SUPER + ALT + J" "SUPER + ALT + K" "SUPER + ALT + L" \
  "SUPER + G" "SUPER + ALT + G" "SUPER + ALT + TAB" "SUPER + ALT + SHIFT + TAB" "SUPER + ALT + W"; do
  check "$key is bound" "$(bound "$key")" "1"
done

# The workspace loop builds SUPER + 1..0 and SUPER + SHIFT + 1..0 from a
# variable, so its keys are not literal strings and cannot collide with these.
dupes=$(sort <<<"$keys" | uniq -d | tr '\n' ',')
check "no key is bound twice" "$dupes" ""

check "the scratchpad shows the workspace windows are sent to" \
  "$(grep -c 'special:magic' "$REPO/default/hypr/bindings/workspaces.lua") $(grep -c 'toggle_special("magic")' "$REPO/default/hypr/bindings/workspaces.lua")" "1 1"

check "the three-finger workspace swipe is on" \
  "$(grep -cE '^hl\.gesture\(\{ fingers = 3, direction = "horizontal", action = "workspace" \}\)' "$REPO/default/hypr/input.lua")" "1"

# --- against the installed Hyprland ---------------------------------------------

META=/usr/share/hypr/stubs/hl.meta.lua
if [[ -f $META ]]; then
  missing=""
  while IFS= read -r name; do
    grep -qE "^---@field ${name##*.} fun\(" "$META" || missing+=" $name"
  done < <(sed 's/^[[:space:]]*--.*//' "${BINDS[@]}" | grep -oE 'hl\.dsp\.[a-z_]+\.[a-z_]+' | sort -u)
  check "every dispatcher the bindings call exists in this Hyprland" "$missing" ""
  check "and so does the active window the pop-out reads" "$(grep -c '^---@field get_active_window fun' "$META")" "1"
else
  pass "Hyprland's API description is not installed here, so dispatcher names are not checked"
fi

if command -v Hyprland >/dev/null 2>&1; then
  mkdir -p "$TMP/home/.config"
  cp -R "$REPO/.config/hypr" "$TMP/home/.config/"
  out=$(HOME="$TMP/home" HYPRSIMPLE_PATH="$REPO" XDG_RUNTIME_DIR="$TMP" \
    timeout 60 Hyprland --verify-config -c "$TMP/home/.config/hypr/hyprland.lua" 2>&1)
  check "Hyprland reads the shipped config without an error" "$(tail -1 <<<"$out")" "config ok"
else
  pass "Hyprland is not installed here, so the config is not verified by it"
fi

if ((failures)); then
  printf '\n%s check(s) failed\n' "$failures" >&2
  exit 1
fi
printf '\nall checks passed\n'
