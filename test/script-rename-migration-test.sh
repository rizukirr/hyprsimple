#!/bin/bash
# Checks the migration that moves an install's own ~/.config/hypr and
# ~/.local/bin over to the renamed scripts. Runs against throwaway homes only.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MIGRATION="$(grep -l 'Rename scripts to match the naming rule' "$REPO"/migrations/*.sh | head -1)"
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

[[ -n $MIGRATION ]] || { printf 'not ok - the rename migration is not in migrations/\n' >&2; exit 1; }

home="$TMP/home"
must_be_fixture "$home"
mkdir -p "$home/.config/hypr/bindings" "$home/.local/bin" "$TMP/elsewhere"
cp "$REPO/test/fixtures/presplit/bindings/applications.lua" "$home/.config/hypr/bindings/applications.lua" || {
  echo "fixture: cannot copy applications.lua" >&2; exit 2; }
cat >"$home/.config/hypr/bindings/mine.lua" <<'EOT'
hl.bind("SUPER + F9", hl.dsp.exec_cmd(home .. "/.local/bin/toggle_cpu_mode.sh on"))
hl.bind("SUPER + F10", hl.dsp.exec_cmd(home .. "/.local/bin/wifi-powersave.sh off"))
hl.bind("SUPER + F11", hl.dsp.exec_cmd(home .. "/.local/bin/toggle-wifi-powersave.sh on"))
EOT
printf 'exec %s/.local/bin/monitor-mirror-toggle.sh\n' "$HOME" >"$TMP/elsewhere/linked.lua"
ln -s "$TMP/elsewhere/linked.lua" "$home/.config/hypr/linked.lua"
linked_before=$(md5sum "$TMP/elsewhere/linked.lua" | cut -d' ' -f1)
apps_before=$(md5sum "$home/.config/hypr/bindings/applications.lua" | cut -d' ' -f1)
for old in toggle_cpu_mode.sh live-wallpaper-toggle.sh hyprsimple-hw-nvidia.sh; do
  printf '#!/bin/bash\n' >"$home/.local/bin/$old"
done

HOME="$home" HYPRSIMPLE_PATH="$REPO" bash "$MIGRATION" >"$TMP/out1" 2>&1
check "migration exits 0" "$?" "0"

check "the shipped binding now calls the new name" \
  "$(grep -c 'toggle-live-wallpaper.sh' "$home/.config/hypr/bindings/applications.lua")" "1"
check "a binding the user added is renamed" \
  "$(grep -c 'toggle-cpu-mode.sh on' "$home/.config/hypr/bindings/mine.lua")" "1"
check "wifi-powersave.sh becomes toggle-wifi-powersave.sh" \
  "$(grep -c '/toggle-wifi-powersave.sh off' "$home/.config/hypr/bindings/mine.lua")" "1"
check "a name already new is not prefixed again" \
  "$(grep -c 'toggle-toggle' "$home/.config/hypr/bindings/mine.lua")" "0"
check "no old name is left in the user's hypr config" \
  "$(grep -rlE --exclude='*.bak.*' '(^|[^A-Za-z0-9_.-])(toggle_cpu_mode|live-wallpaper-toggle|wifi-powersave)\.sh' "$home/.config/hypr" | wc -l)" "0"

backup=$(find "$home/.config/hypr/bindings" -name 'applications.lua.bak.*' | head -1)
check "a changed file is backed up" "$([[ -n $backup ]] && echo yes || echo no)" yes
check "the backup holds the original" "$([[ -n $backup ]] && md5sum "$backup" | cut -d' ' -f1)" "$apps_before"
check "the output names the changed file" "$(grep -c 'applications.lua' "$TMP/out1" | awk '{print ($1 > 0)}')" "1"
check "a file reached through a symlink is untouched" \
  "$(md5sum "$TMP/elsewhere/linked.lua" | cut -d' ' -f1)" "$linked_before"
check "the symlink is still a symlink" "$([[ -L $home/.config/hypr/linked.lua ]] && echo yes || echo no)" yes

left=0
for old in toggle_cpu_mode.sh live-wallpaper-toggle.sh hyprsimple-hw-nvidia.sh; do
  [[ -e $home/.local/bin/$old ]] && left=$((left + 1))
done
check "old copies are removed from ~/.local/bin" "$left" "0"

snapshot_before=$(find "$home" -type f -exec md5sum {} + | sort)
HOME="$home" HYPRSIMPLE_PATH="$REPO" bash "$MIGRATION" >/dev/null 2>&1
check "a second run exits 0" "$?" "0"
check "a second run changes nothing" "$(find "$home" -type f -exec md5sum {} + | sort)" "$snapshot_before"

empty="$TMP/empty"
must_be_fixture "$empty"
mkdir -p "$empty"
HOME="$empty" HYPRSIMPLE_PATH="$REPO" bash "$MIGRATION" >/dev/null 2>&1
check "an empty home exits 0" "$?" "0"
check "an empty home is left empty" "$(find "$empty" -mindepth 1 | wc -l)" "0"

if ((failures > 0)); then
  printf '\n%s check(s) failed\n' "$failures" >&2
  exit 1
fi
printf '\nall checks passed\n'
