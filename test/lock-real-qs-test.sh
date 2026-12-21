#!/bin/bash
# Loads the real lock screen in the real Quickshell, in preview mode, and fails
# on any QML error. Preview mode never locks, and the display is offscreen, so
# this cannot lock the machine running it.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

command -v qs >/dev/null || { echo 'SKIP: Quickshell is required for this suite'; exit 77; }

# Under /tmp whatever TMPDIR says: Quickshell's socket path must stay short.
TMP="$(mktemp -d /tmp/qs-lock.XXXXXX)"
QS_PID=""
stop_qs() { [[ -n $QS_PID ]] && kill "$QS_PID" 2>/dev/null; }
trap 'rm -rf "${TMP:?}"; stop_qs' EXIT

failures=0
pass() { printf 'ok - %s\n' "$1"; }
fail() { printf 'not ok - %s\n' "$1" >&2; failures=$((failures + 1)); }

mkdir -p "$TMP/run" "$TMP/home"
chmod 700 "$TMP/run"
export HOME="$TMP/home" XDG_RUNTIME_DIR="$TMP/run" XDG_CACHE_HOME="$TMP/home/.cache"
export XDG_CONFIG_HOME="$TMP/home/.config" XDG_STATE_HOME="$TMP/home/.local/state"
export QT_QPA_PLATFORM=offscreen WAYLAND_DISPLAY=fake-display DBUS_SESSION_BUS_ADDRESS="unix:path=$TMP/no-bus"
export HYPRSIMPLE_LOCK_PREVIEW=1
unset DISPLAY HYPRLAND_INSTANCE_SIGNATURE

setsid qs -p "$REPO/default/quickshell/lock.qml" >"$TMP/qs.log" 2>&1 &
QS_PID=$!

for _ in {1..50}; do
  grep -q 'hyprsimple lock screen loaded' "$TMP/qs.log" && break
  sleep 0.1
done
# Bindings and the clock settle after the root completes.
sleep 1

if grep -q 'hyprsimple lock screen loaded' "$TMP/qs.log"; then pass "the lock screen loads"
else fail "the lock screen never finished loading"; fi

errors=$(grep -E 'ERROR|is not a type|is not defined|ReferenceError|TypeError|Cannot assign|Unable to assign|failed to load' "$TMP/qs.log")
if [[ -z $errors ]]; then pass "the lock screen loads without QML errors"
else fail "QML errors while loading the lock screen:"; printf '%s\n' "$errors" >&2; fi

if [[ ! -e $XDG_RUNTIME_DIR/hyprsimple-lock.locked ]]; then pass "preview mode never reports a lock"
else fail "preview mode wrote the lock marker"; fi

# Stopped here as well as on exit, so the log is complete before it is read.
stop_qs
if [[ $failures -eq 0 ]]; then echo "all checks passed"; exit 0; fi
echo "--- qs log" >&2
cat "$TMP/qs.log" >&2
echo "$failures check(s) failed" >&2
exit 1
