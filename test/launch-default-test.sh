#!/bin/bash
# hyprsimple-launch-default.sh is what the browser and file manager keys run.
# This checks it opens the app mimeapps names for the type, and falls back to
# the shipped app when nothing is named or the named app is not installed.
#
# xdg-mime and uwsm are stubs on PATH, so nothing is launched and the machine
# running this suite is never edited.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$REPO/.local/bin/hyprsimple-launch-default.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP:?}"' EXIT

failures=0
pass() { printf 'ok - %s\n' "$1"; }
check() {
  if [[ $2 == "$3" ]]; then pass "$1"
  else printf 'not ok - %s (want %s, got %s)\n' "$1" "$3" "$2" >&2; failures=$((failures + 1)); fi
}

mkdir -p "$TMP/bin" "$TMP/data/applications" "$TMP/sys/applications"
# The stub answers with whatever $TMP/default holds, as xdg-mime does with the
# desktop file mimeapps.list names for the queried type.
cat >"$TMP/bin/xdg-mime" <<STUB
#!/bin/bash
[[ "\$1 \$2" == "query default" ]] && cat "$TMP/default" 2>/dev/null
STUB
cat >"$TMP/bin/uwsm" <<STUB
#!/bin/bash
printf '%s\n' "\$*" >"$TMP/launched"
STUB
chmod +x "$TMP/bin/xdg-mime" "$TMP/bin/uwsm"

run() {
  rm -f "$TMP/launched"
  PATH="$TMP/bin:$PATH" XDG_DATA_HOME="$TMP/data" XDG_DATA_DIRS="$TMP/sys" \
    bash "$SCRIPT" "$@"
  cat "$TMP/launched" 2>/dev/null
}

: >"$TMP/sys/applications/chromium.desktop"
echo chromium.desktop >"$TMP/default"
check "opens the default app from a system directory" \
  "$(run x-scheme-handler/https firefox)" "app -- chromium.desktop"

: >"$TMP/data/applications/thunar.desktop"
echo thunar.desktop >"$TMP/default"
check "opens the default app from the user's directory" \
  "$(run inode/directory nautilus)" "app -- thunar.desktop"

echo gone.desktop >"$TMP/default"
check "falls back when the default app is not installed" \
  "$(run x-scheme-handler/https firefox)" "app -- firefox"

rm -f "$TMP/default"
check "falls back when no default is set" \
  "$(run inode/directory nautilus --new-window)" "app -- nautilus --new-window"

check "the browser key runs this script" \
  "$(grep -c 'launch_default .. "x-scheme-handler/https firefox"' "$REPO/default/hypr/vars.lua")" "1"
check "the file manager key runs this script" \
  "$(grep -c 'launch_default .. "inode/directory nautilus"' "$REPO/default/hypr/vars.lua")" "1"

exit $((failures > 0))
