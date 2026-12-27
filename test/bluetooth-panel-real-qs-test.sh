#!/bin/bash
# Pairing from the Bluetooth panel, in a real offscreen Quickshell, against a
# fake BlueZ on a private bus.
#
# BlueZ saves a pairing key only while the adapter is pairable. A headset paired
# without that showed as paired and connected, then lost its pairing the moment
# it disconnected. PopupPanel needs a layer-shell window, which offscreen
# Quickshell has no backend for, so a plain Item stands in for it.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
command -v qs >/dev/null || { echo 'SKIP: Quickshell is required for this suite'; exit 77; }
python3 -c 'import dbus, gi' 2>/dev/null || { echo 'SKIP: python-dbus and python-gobject are required for this suite'; exit 77; }

# Under /tmp, since a longer path is too long for Quickshell's socket.
TMP="$(mktemp -d /tmp/qs-bt.XXXXXX)"
PIDS=()
stop_all() { ((${#PIDS[@]})) && kill "${PIDS[@]}" 2>/dev/null; }
trap 'rm -rf "${TMP:?}"; stop_all' EXIT

failures=0
check() {
  if [[ $2 == "$3" ]]; then printf 'ok - %s\n' "$1"
  else printf 'not ok - %s (want %s, got %s)\n' "$1" "$3" "$2" >&2; failures=$((failures + 1)); fi
}

mkdir -p "$TMP/run" "$TMP/home" "$TMP/shell/panels"
chmod 700 "$TMP/run"
for dir in theme components; do ln -s "$REPO/default/quickshell/$dir" "$TMP/shell/$dir"; done
# Copied, not linked, so PopupPanel resolves to the stand-in beside them.
cp "$REPO/default/quickshell/panels/"{BluetoothPanel,DeviceRow}.qml "$TMP/shell/panels/"
cat >"$TMP/shell/panels/PopupPanel.qml" <<'QML'
import QtQuick
Item {
    property bool open: true
    default property alias content: box.data
    function sameList(a, b) { return a.length === b.length && a.every((item, i) => item === b[i]) }
    Column { id: box; width: 300 }
}
QML
cat >"$TMP/shell/shell.qml" <<'QML'
import QtQuick
import Quickshell
import Quickshell.Io
import qs.panels
ShellRoot {
    BluetoothPanel { id: panel }
    IpcHandler {
        target: "test"
        function click(): void { panel.activate(panel.devices[0]) }
        function state(): string {
            const d = panel.devices[0]
            if (!d) return "none"
            return `paired=${d.paired} bonded=${d.bonded} connected=${d.connected} pairing=${d.pairing} pairable=${panel.adapter.pairable}`
        }
    }
}
QML
cat >"$TMP/bus.conf" <<XML
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <listen>unix:path=$TMP/bus</listen>
  <policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/><allow user="*"/></policy>
</busconfig>
XML

export HOME="$TMP/home" XDG_RUNTIME_DIR="$TMP/run" FAIL_PAIR="$TMP/fail"
export XDG_CACHE_HOME="$HOME/.cache" XDG_CONFIG_HOME="$HOME/.config" XDG_DATA_HOME="$HOME/.local/share" XDG_STATE_HOME="$HOME/.local/state"
export DBUS_SYSTEM_BUS_ADDRESS="unix:path=$TMP/bus" DBUS_SESSION_BUS_ADDRESS="unix:path=$TMP/no-bus"
export QT_QPA_PLATFORM=offscreen WAYLAND_DISPLAY=fake-display
unset DISPLAY HYPRLAND_INSTANCE_SIGNATURE

dbus-daemon --config-file="$TMP/bus.conf" --nofork 2>"$TMP/bus.log" &
PIDS+=($!)
for _ in {1..50}; do [[ -S $TMP/bus ]] && break; sleep 0.1; done
python3 "$REPO/test/fixtures/fake-bluez.py" 2>"$TMP/bluez.log" &
PIDS+=($!)
for _ in {1..10}; do
  timeout 1 busctl --address="$DBUS_SYSTEM_BUS_ADDRESS" status org.bluez >/dev/null 2>&1 && break
  sleep 0.1
done
qs -p "$TMP/shell" >"$TMP/qs.log" 2>&1 &
PIDS+=($!)

ask() { timeout 1 qs -p "$TMP/shell" ipc call test "$@" 2>/dev/null; }
# Waits a few seconds for the state to read as wanted, and prints it.
state() {
  local answer=""
  for _ in {1..10}; do
    answer=$(ask state)
    [[ $answer == "$1" ]] && break
    sleep 0.2
  done
  printf '%s' "$answer"
}
expect() { check "$1" "$(state "$2")" "$2"; }

fresh="paired=false bonded=false connected=false pairing=false pairable=false"
[[ $(state "$fresh") == "$fresh" ]] || {
  echo 'not ok - the panel did not find the fake device' >&2
  cat "$TMP"/*.log >&2
  exit 1
}

touch "$FAIL_PAIR"
ask click
sleep 1
expect "a refused pairing leaves the adapter not pairable" "$fresh"
rm "$FAIL_PAIR"

ask click
expect "pairing saves the key, and the adapter stops being pairable" \
  "paired=true bonded=true connected=true pairing=false pairable=false"
ask click
expect "the headset is still paired after it disconnects" \
  "paired=true bonded=true connected=false pairing=false pairable=false"
ask click
expect "and connects again" "paired=true bonded=true connected=true pairing=false pairable=false"

check "the shell logged no QML errors" "$(grep -cE 'TypeError|ReferenceError|Failed to load' "$TMP/qs.log")" "0"
stop_all
PIDS=()
exit $((failures > 0))
