#!/bin/bash
# The bar asks hyprsimple-update --check for a newer version a minute after it
# starts. A check that could not reach origin, most often because the network
# was not up yet at login, used to wait the full six hours for the next one.
# Now it is retried after 2, 5 and 10 minutes, then every 30, until a check gets
# an answer, and six hours after that.
#
# The schedule lives in bar/updateSchedule.js. It is run here under node where
# node exists, and loaded into a real offscreen Quickshell where qs exists, so
# the file is proved to load in the engine the bar uses. The bar itself needs a
# compositor to show its window, so Bar.qml is checked for the wiring alone.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LIB="$REPO/default/quickshell/bar/updateSchedule.js"
BAR="$REPO/default/quickshell/bar/Bar.qml"
# Under /tmp, since a longer path is too long for Quickshell's socket.
TMP="$(mktemp -d /tmp/qs-upd.XXXXXX)"
QS_PID=""
stop_qs() { [[ -n $QS_PID ]] && kill "$QS_PID" 2>/dev/null; }
trap 'rm -rf "${TMP:?}"; stop_qs' EXIT

failures=0
pass() { printf 'ok - %s\n' "$1"; }
fail() { printf 'not ok - %s\n' "$1" >&2; failures=$((failures + 1)); }
check() {
  if [[ $2 == "$3" ]]; then pass "$1"
  else printf 'not ok - %s (want %s, got %s)\n' "$1" "$3" "$2" >&2; failures=$((failures + 1)); fi
}

# Minutes until the next check after 0 to 6 failures in a row.
EXPECTED="360 2 5 10 30 30 30"

# --- the schedule ------------------------------------------------------------------

if command -v node >/dev/null 2>&1; then
  got=$(node -e '
    const src = require("fs").readFileSync(process.argv[1], "utf8").replace(/^\.pragma library$/m, "")
    const nextCheckMs = new Function(src + "; return nextCheckMs")()
    console.log([0, 1, 2, 3, 4, 5, 6].map((n) => nextCheckMs(n) / 60000).join(" "))
  ' "$LIB")
  check "after an answer six hours, after failures 2, 5, 10, then 30 minutes" "$got" "$EXPECTED"
else
  pass "node is not installed here, so the schedule is checked in Quickshell alone"
fi

# --- in the engine the bar uses ---------------------------------------------------------

if command -v qs >/dev/null 2>&1; then
  mkdir -p "$TMP/run" "$TMP/home" "$TMP/shell"
  chmod 700 "$TMP/run"
  cp "$LIB" "$TMP/shell/"
  cat >"$TMP/shell/shell.qml" <<'QML'
import Quickshell
import Quickshell.Io
import "updateSchedule.js" as UpdateSchedule
ShellRoot {
    IpcHandler {
        target: "test"
        function minutes(): string {
            return [0, 1, 2, 3, 4, 5, 6].map(n => UpdateSchedule.nextCheckMs(n) / 60000).join(" ")
        }
    }
}
QML
  got=$(
    export HOME="$TMP/home" XDG_RUNTIME_DIR="$TMP/run" XDG_CACHE_HOME="$TMP/home/.cache" \
      XDG_CONFIG_HOME="$TMP/home/.config" XDG_DATA_HOME="$TMP/home/.local/share" \
      XDG_STATE_HOME="$TMP/home/.local/state" QT_QPA_PLATFORM=offscreen \
      WAYLAND_DISPLAY=fake-display DBUS_SESSION_BUS_ADDRESS="unix:path=$TMP/no-bus"
    unset DISPLAY HYPRLAND_INSTANCE_SIGNATURE
    qs -p "$TMP/shell" >"$TMP/qs.log" 2>&1 &
    echo $! >"$TMP/pid"
    for _ in {1..50}; do
      answer=$(timeout 3 qs -p "$TMP/shell" ipc call test minutes 2>/dev/null) && [[ -n $answer ]] && { echo "$answer"; break; }
      sleep 0.1
    done
  )
  QS_PID=$(cat "$TMP/pid")
  check "Quickshell loads the schedule and gets the same answers" "$got" "$EXPECTED"
else
  pass "Quickshell is not installed here, so the schedule is not loaded in it"
fi

# --- the bar uses it ---------------------------------------------------------------------

check "the bar imports the schedule" "$(grep -c '^import "updateSchedule.js" as UpdateSchedule$' "$BAR")" "1"
check "and sets the next check from it after every check" \
  "$(grep -c 'updateTimer.interval = UpdateSchedule.nextCheckMs(bar.updateCheckFailures)' "$BAR")" "1"
check "an answer, newer or not, resets the failures" \
  "$(grep -c 'bar.updateCheckFailures = (exitCode === 0 || exitCode === 1) ? 0 : bar.updateCheckFailures + 1' "$BAR")" "1"
check "the timer runs once per check rather than repeating on its own" \
  "$(awk '/id: updateTimer/,/^    }/' "$BAR" | grep -c 'repeat: true')" "0"

if ((failures)); then
  printf '\n%s check(s) failed\n' "$failures" >&2
  exit 1
fi
printf '\nall checks passed\n'
