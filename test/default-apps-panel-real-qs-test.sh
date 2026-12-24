#!/bin/bash
# The Default apps panel, in a real offscreen Quickshell, with the real
# hyprsimple-default-apps.sh behind it.
#
# The panel lists, per kind, the installed apps that can open it, shows the one
# chosen now, and sets the one picked. PopupPanel needs a layer-shell window,
# which offscreen Quickshell has no backend for, so a plain Item stands in for
# it. Every other file is the shipped one.
#
# xdg-mime is a stand-in that keeps its defaults in a file, so nothing on the
# machine running this changes. Installed apps are desktop files in a throwaway
# directory.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
command -v qs >/dev/null || { echo 'SKIP: Quickshell is required for this suite'; exit 77; }

# Under /tmp, since a longer path is too long for Quickshell's socket.
TMP="$(mktemp -d /tmp/qs-defaults.XXXXXX)"
QS_PID=""
stop_qs() { [[ -n $QS_PID ]] && kill "$QS_PID" 2>/dev/null; }
trap 'rm -rf "${TMP:?}"; stop_qs' EXIT

failures=0
check() {
  if [[ $2 == "$3" ]]; then printf 'ok - %s\n' "$1"
  else printf 'not ok - %s (want %s, got %s)\n' "$1" "$3" "$2" >&2; failures=$((failures + 1)); fi
}

mkdir -p "$TMP/run" "$TMP/home/.local/bin" "$TMP/home/.config" "$TMP/stub" "$TMP/apps" "$TMP/shell/panels"
chmod 700 "$TMP/run"
ln -s "$REPO/.local/bin/hyprsimple-default-apps.sh" "$TMP/home/.local/bin/hyprsimple-default-apps.sh"
for dir in system theme components; do ln -s "$REPO/default/quickshell/$dir" "$TMP/shell/$dir"; done
ln -s "$REPO/default/quickshell/launcher" "$TMP/shell/launcher"
# Copied, not linked, so PopupPanel and SidePanel resolve to the stand-ins
# beside them.
for panel in DefaultAppsPanel SystemPanel LauncherPanel; do
  cp "$REPO/default/quickshell/panels/$panel.qml" "$TMP/shell/panels/"
done
cat >"$TMP/shell/panels/SidePanel.qml" <<'QML'
import QtQuick
Item {
    property var bar
    property string name
    property string edge
    property Item focusTarget
    property real progress: 1
    readonly property bool open: bar.openPanel === name
    function dismiss() { if (open) bar.openPanel = "" }
}
QML
cat >"$TMP/shell/panels/PopupPanel.qml" <<'QML'
import QtQuick
Item {
    property var bar
    property Item anchorItem
    property string name
    property int panelWidth: 300
    property bool open: false
    property alias box: box
    default property alias content: box.data
    function dismiss() { open = false }
    Column { id: box; width: 300 }
}
QML
cat >"$TMP/shell/shell.qml" <<'QML'
import QtQuick
import Quickshell
import Quickshell.Io
import qs.panels
ShellRoot {
    QtObject {
        id: bar
        property string openPanel: ""
        function toggle(name) { openPanel = openPanel === name ? "" : name }
    }
    DefaultAppsPanel { id: panel }
    SystemPanel {
        id: system
        bar: bar
        stats: ({ cpu: 0, memory: 0, memoryUsedGiB: 0, memoryTotalGiB: 1, gpu: null, watchGpu: false })
    }
    LauncherPanel { id: launcher; bar: bar; name: "launcher" }
    IpcHandler {
        target: "test"
        function open(): void { panel.open = false; panel.open = true }
        // One kind per line: label, the current app, then every app offered.
        function rows(): string {
            return panel.box.children.filter(c => c.expanded !== undefined)
                .map(d => `${d.label}=${d.value}:${d.options.map(o => o.value).join(",")}`).join("\n")
        }
        function pick(label: string, app: string): void {
            panel.box.children.find(c => c.expanded !== undefined && c.label === label).changed(app)
        }
        // The System panel's Default apps row, clicked.
        function systemRow(): string {
            bar.openPanel = "system"
            system.box.children.find(c => c.title === "Default apps").clicked()
            return bar.openPanel
        }
        // The launcher's Default apps entry, searched for and started.
        function launch(): string {
            bar.openPanel = "launcher"
            launcher.launch(launcher.apps.find(a => a.name === "Default apps"))
            return bar.openPanel
        }
        function error(): string {
            return panel.box.children.filter(c => c.wrapMode === Text.WordWrap && c.visible).map(c => c.text).join("")
        }
    }
}
QML

desktop() {
  local id=$1; shift
  printf '[Desktop Entry]\nType=Application\n' >"$TMP/apps/$id.desktop"
  printf '%s\n' "$@" >>"$TMP/apps/$id.desktop"
}
desktop firefox "Name=Firefox" "MimeType=x-scheme-handler/https;x-scheme-handler/http;text/html;"
desktop chromium "Name=Chromium" "MimeType=x-scheme-handler/https;x-scheme-handler/http;"
desktop gone "Name=Gone" "MimeType=x-scheme-handler/https;" "Hidden=true"
desktop org.gnome.Nautilus "Name=Files" "MimeType=inode/directory;"
# swayimg is NoDisplay, and is still the image viewer.
desktop swayimg "Name=Swayimg" "MimeType=image/png;image/jpeg;" "NoDisplay=true"
desktop com.mitchellh.ghostty "Name=Ghostty" "Categories=System;TerminalEmulator;"
desktop kitty "Name=kitty" "Categories=System;TerminalEmulator;"

echo "x-scheme-handler/https=firefox.desktop" >"$TMP/mime"
cat >"$TMP/stub/xdg-mime" <<STUBEOF
#!/bin/bash
printf '%s\n' "\$*" >>"$TMP/xdg-mime.log"
if [[ \$1 == query ]]; then
  awk -F= -v t="\$3" '\$1 == t { print \$2 }' "$TMP/mime"
elif [[ \$1 == default ]]; then
  app=\$2; shift 2
  for t in "\$@"; do
    grep -v "^\$t=" "$TMP/mime" >"$TMP/mime.new"; echo "\$t=\$app" >>"$TMP/mime.new"; mv "$TMP/mime.new" "$TMP/mime"
  done
fi
STUBEOF
# A machine with xdg-terminal-exec would otherwise answer for the terminal.
printf '#!/bin/bash\nexit 1\n' >"$TMP/stub/xdg-terminal-exec"
printf '#!/bin/bash\necho "$*" >>"%s/uwsm.log"\n' "$TMP" >"$TMP/stub/uwsm"
chmod +x "$TMP/stub/xdg-mime" "$TMP/stub/xdg-terminal-exec" "$TMP/stub/uwsm"

export HOME="$TMP/home" PATH="$TMP/stub:$PATH" XDG_RUNTIME_DIR="$TMP/run" HYPRSIMPLE_APPS_DIRS="$TMP/apps"
export XDG_CACHE_HOME="$TMP/home/.cache" XDG_CONFIG_HOME="$TMP/home/.config" XDG_DATA_HOME="$TMP/home/.local/share" XDG_STATE_HOME="$TMP/home/.local/state"
export QT_QPA_PLATFORM=offscreen WAYLAND_DISPLAY=fake-display DBUS_SESSION_BUS_ADDRESS="unix:path=$TMP/no-bus"
unset DISPLAY HYPRLAND_INSTANCE_SIGNATURE

ask() { timeout 3 qs -p "$TMP/shell" ipc call test "$@" 2>/dev/null; }
# Waits up to five seconds for a line of rows to read as wanted, and prints it.
row() {
  local answer=""
  for _ in {1..25}; do
    answer=$(ask rows | grep "^$1=")
    [[ $answer == "$2" ]] && break
    sleep 0.2
  done
  printf '%s' "$answer"
}

qs -p "$TMP/shell" >"$TMP/qs.log" 2>&1 &
QS_PID=$!
started=0
for _ in {1..50}; do ask error >/dev/null && { started=1; break; }; sleep 0.1; done
((started)) || { echo 'not ok - the shell did not start' >&2; cat "$TMP/qs.log" >&2; exit 1; }
ask open

check "the browser row offers both browsers and shows the current one" \
  "$(row Browser 'Browser=firefox.desktop:chromium.desktop,firefox.desktop')" 'Browser=firefox.desktop:chromium.desktop,firefox.desktop'
check "a hidden app is not offered" "$(ask rows | grep -c gone.desktop)" "0"
check "the file manager row offers Nautilus" "$(row 'File manager' 'File manager=:org.gnome.Nautilus.desktop')" 'File manager=:org.gnome.Nautilus.desktop'
check "a NoDisplay image viewer is offered" "$(row 'Image viewer' 'Image viewer=:swayimg.desktop')" 'Image viewer=:swayimg.desktop'
check "the terminal row offers every terminal" "$(row Terminal 'Terminal=:com.mitchellh.ghostty.desktop,kitty.desktop')" 'Terminal=:com.mitchellh.ghostty.desktop,kitty.desktop'
check "a kind no installed app opens has no row" "$(ask rows | grep -c '^PDF viewer=')" "0"

ask pick Browser chromium.desktop
check "picking a browser shows it as current" \
  "$(row Browser 'Browser=chromium.desktop:chromium.desktop,firefox.desktop')" 'Browser=chromium.desktop:chromium.desktop,firefox.desktop'
check "and sets only the types it opens" \
  "$(grep '^default chromium' "$TMP/xdg-mime.log")" "default chromium.desktop x-scheme-handler/https x-scheme-handler/http"

printf '# mine\n-Alacritty.desktop\n' >"$TMP/home/.config/xdg-terminals.list"
ask pick Terminal kitty.desktop
check "picking a terminal shows it as current" \
  "$(row Terminal 'Terminal=kitty.desktop:com.mitchellh.ghostty.desktop,kitty.desktop')" 'Terminal=kitty.desktop:com.mitchellh.ghostty.desktop,kitty.desktop'
check "it goes first in xdg-terminals.list, and the user's lines stay" \
  "$(tr '\n' '|' <"$TMP/home/.config/xdg-terminals.list")" "kitty.desktop|# mine|-Alacritty.desktop|"

: >"$TMP/xdg-mime.log"
ask pick 'File manager' evil.desktop
for _ in {1..25}; do [[ -n $(ask error) ]] && break; sleep 0.2; done
check "an app that is not offered is refused, and the panel says so" \
  "$(ask error)" "evil.desktop is not an installed app for files."
check "and nothing is set" "$(grep -c '^default' "$TMP/xdg-mime.log")" "0"

# ---- how it is reached --------------------------------------------------------
check "the bar holds the panel as defaults" \
  "$(grep -c 'name: "defaults"' "$REPO/default/quickshell/bar/Bar.qml")" "1"
check "the System panel's row opens it" "$(ask systemRow)" "defaults"
check "the launcher's entry opens it" "$(ask launch)" "defaults"
sleep 0.5
check "and starts no program" "$([[ -s $TMP/uwsm.log ]] && cat "$TMP/uwsm.log" || echo none)" "none"

check "the shell logged no QML errors" "$(grep -ciE 'error|typeerror|referenceerror' "$TMP/qs.log")" "0"

stop_qs
QS_PID=""
exit $((failures > 0))
