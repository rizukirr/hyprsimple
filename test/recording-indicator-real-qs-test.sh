#!/bin/bash
# The bar's recording indicator, in a real offscreen Quickshell.
#
# A plugin change or an update restarts the bar. One restarted during a
# recording came back without the indicator, and so without its stop button,
# because only the start of a recording was ever announced.
#
# pgrep is a stand-in, so a recorder on the machine running this changes nothing.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
command -v qs >/dev/null || { echo 'SKIP: Quickshell is required for this suite'; exit 77; }

# Under /tmp, since a longer path is too long for Quickshell's socket.
TMP="$(mktemp -d /tmp/qs-rec.XXXXXX)"
QS_PID=""
stop_qs() { [[ -n $QS_PID ]] && kill "$QS_PID" 2>/dev/null; }
trap 'rm -rf "${TMP:?}"; stop_qs' EXIT

failures=0
check() {
  if [[ $2 == "$3" ]]; then printf 'ok - %s\n' "$1"
  else printf 'not ok - %s (want %s, got %s)\n' "$1" "$3" "$2" >&2; failures=$((failures + 1)); fi
}

mkdir -p "$TMP/run" "$TMP/home" "$TMP/stub" "$TMP/shell"
chmod 700 "$TMP/run"
for dir in system theme; do ln -s "$REPO/default/quickshell/$dir" "$TMP/shell/$dir"; done
cat >"$TMP/shell/shell.qml" <<'QML'
import Quickshell
import Quickshell.Io
import qs.system
ShellRoot {
    Recorder { id: recorder }
    IpcHandler {
        target: "test"
        function set(active: bool): void { recorder.active = active }
        function get(): bool { return recorder.active }
    }
}
QML
# Holds its answer back while "hold" exists, to land a look late on purpose.
cat >"$TMP/stub/pgrep" <<STUBEOF
#!/bin/bash
[[ \$* == "-x \$(cat "$TMP/recorder" 2>/dev/null)" ]]; answer=\$?
echo look >>"$TMP/looks"
while [[ -e $TMP/hold ]]; do sleep 0.05; done
exit \$answer
STUBEOF
chmod +x "$TMP/stub/pgrep"

export HOME="$TMP/home" PATH="$TMP/stub:$PATH" XDG_RUNTIME_DIR="$TMP/run"
export XDG_CACHE_HOME="$TMP/home/.cache" XDG_CONFIG_HOME="$TMP/home/.config" XDG_DATA_HOME="$TMP/home/.local/share" XDG_STATE_HOME="$TMP/home/.local/state"
export QT_QPA_PLATFORM=offscreen WAYLAND_DISPLAY=fake-display DBUS_SESSION_BUS_ADDRESS="unix:path=$TMP/no-bus"
unset DISPLAY HYPRLAND_INSTANCE_SIGNATURE

ask() { timeout 3 qs -p "$TMP/shell" ipc call test "$@" 2>/dev/null; }
# Waits up to five seconds, longer than one poll, and prints the last answer.
lit() {
  local answer=""
  for _ in {1..25}; do
    answer=$(ask get); [[ $answer == "$1" ]] && break
    sleep 0.2
  done
  printf '%s' "$answer"
}
start() {
  [[ -n $QS_PID ]] && { kill "$QS_PID"; wait "$QS_PID" 2>/dev/null; }
  : >"$TMP/looks"
  qs -p "$TMP/shell" >"$TMP/qs.log" 2>&1 &
  QS_PID=$!
  for _ in {1..50}; do [[ -n $(ask get) ]] && return; sleep 0.1; done
  echo 'not ok - the shell did not start' >&2; cat "$TMP/qs.log" >&2; exit 1
}

for recorder in wf-recorder wl-screenrec; do
  echo "$recorder" >"$TMP/recorder"
  start
  check "a bar started while $recorder runs shows the indicator" "$(lit true)" true
done
rm "$TMP/recorder"
check "and clears it once the recorder is gone" "$(lit false)" false

start
sleep 0.5
check "a bar started with nothing recording shows none" "$(ask get)" false

# The script reports a stop while a look that saw the recorder is still out.
echo wf-recorder >"$TMP/recorder"
ask set true
touch "$TMP/hold"; : >"$TMP/looks"
for _ in {1..50}; do [[ -s $TMP/looks ]] && break; sleep 0.1; done
check "a lit indicator keeps looking" "$([[ -s $TMP/looks ]] && echo yes || echo no)" yes
ask set false
rm "$TMP/hold" "$TMP/recorder"
sleep 0.5
check "a late look does not light it again after a stop" "$(ask get)" false

if ((failures > 0)); then
  printf '\n%s check(s) failed\n' "$failures" >&2
  exit 1
fi
printf '\nall checks passed\n'
