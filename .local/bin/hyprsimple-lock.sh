#!/bin/bash
# Locks the screen with hyprsimple's Quickshell lock screen, and falls back to
# hyprlock when that has not locked the session within a second, so the screen
# is never left unlocked. The only thing in hyprsimple that starts a lock screen.
#
#   hyprsimple-lock.sh            lock now
#   hyprsimple-lock.sh --preview  show the lock screen in a window, lock nothing

set -uo pipefail

LOCK_QML="${HYPRSIMPLE_PATH:-$HOME/.local/share/hyprsimple}/default/quickshell/lock.qml"
MARKER="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/hyprsimple-lock.locked"

if [[ ${1:-} == --preview ]]; then
  HYPRSIMPLE_LOCK_PREVIEW=1 exec qs -p "$LOCK_QML"
fi

# A lock screen is already up, this one or hyprlock. A second one would ask for
# the password twice.
if pgrep -f -- "$LOCK_QML" >/dev/null || pgrep -x hyprlock >/dev/null; then
  exit 0
fi

rm -f "$MARKER"
qs -p "$LOCK_QML" >/dev/null 2>&1 &
qs_pid=$!

for _ in {1..10}; do
  [[ -e $MARKER ]] && exit 0
  sleep 0.1
done

kill "$qs_pid" 2>/dev/null
exec hyprlock
