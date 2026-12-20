#!/bin/bash
# Checks that fastfetch's Hypri.png switches between the dark and light shipped
# variants on theme change and during migration, without overwriting a logo the
# user replaced with their own file or symlink.
#
# Every run uses a throwaway HOME and stubbed desktop commands so the machine
# running this suite is never touched.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SHIPPED="$REPO/.config/fastfetch"
DARK_LOGO="$SHIPPED/Hypri.png"
LIGHT_LOGO="$SHIPPED/Hypri-light.png"
SWITCHER="$REPO/.local/bin/theme-switcher.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP:?}"' EXIT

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

check "shipped dark Hypri.png exists" "$([[ -s $DARK_LOGO ]] && echo yes || echo no)" "yes"
check "shipped light Hypri-light.png exists" "$([[ -s $LIGHT_LOGO ]] && echo yes || echo no)" "yes"

MIGRATION=$(grep -l "Switch fastfetch logo to Hypri-light on light themes" "$REPO"/migrations/*.sh | head -1)
if [[ -z $MIGRATION ]]; then
  fail "no migration switches the fastfetch logo to Hypri-light"
  printf '\n%s check(s) failed\n' "$failures" >&2
  exit 1
fi
pass "found the migration, $(basename "$MIGRATION")"
check "its first line says what it does" "$(head -1 "$MIGRATION")" \
  'echo "Switch fastfetch logo to Hypri-light on light themes"'

STUB="$TMP/stub"
mkdir -p "$STUB"
for cmd in gsettings hyprctl notify-send busctl qs; do
  printf '#!/bin/bash\nexit 0\n' >"$STUB/$cmd"
  chmod +x "$STUB/$cmd"
done

make_theme() {
  local home="$1" name="$2" light="${3-}"
  local theme="$home/.config/hypr/themes/$name"
  mkdir -p "$theme/generated" "$home/.config/hypr"
  [[ -n $light ]] && : >"$theme/light.mode"
  : >"$theme/generated/hyprland-colors.lua"
}

setup_switcher_home() {
  local h="$TMP/$1"
  mkdir -p "$h/.local/bin" "$h/.config/hypr"
  cp "$REPO/.local/bin"/*.sh "$h/.local/bin/"
  make_theme "$h" darkone
  make_theme "$h" lightone light
  printf '%s' "$h"
}

run_switcher() {
  local h="$1" theme="$2"
  HOME="$h" HYPRSIMPLE_PATH="$REPO" PATH="$STUB:$PATH" THEME_SWITCHER_NO_RELOAD=1 \
    bash "$SWITCHER" "$theme" >"$TMP/out" 2>&1
}

run_migration() {
  local h="$1"
  HOME="$h" HYPRSIMPLE_PATH="$REPO" PATH="$STUB:$PATH" \
    bash "$MIGRATION" >"$TMP/out" 2>&1
}

# --- theme-switcher.sh -------------------------------------------------------

h=$(setup_switcher_home switch-polarity)
mkdir -p "$h/.config/fastfetch"
cp "$DARK_LOGO" "$h/.config/fastfetch/Hypri.png"

run_switcher "$h" lightone
check "switching to a light theme succeeds" "$?" "0"
check "and turns an untouched regular Hypri.png into a symlink to Hypri-light.png" \
  "$(readlink "$h/.config/fastfetch/Hypri.png" 2>/dev/null || true)" "$LIGHT_LOGO"

run_switcher "$h" darkone
check "switching back to a dark theme succeeds" "$?" "0"
check "and points the symlink at dark Hypri.png" \
  "$(readlink "$h/.config/fastfetch/Hypri.png" 2>/dev/null || true)" "$DARK_LOGO"

h=$(setup_switcher_home switch-custom-file)
mkdir -p "$h/.config/fastfetch"
printf 'custom-mascot-bytes\n' >"$h/.config/fastfetch/Hypri.png"

run_switcher "$h" lightone
check "switching with a custom Hypri.png succeeds" "$?" "0"
check "leaves it as a regular file" \
  "$([[ -f $h/.config/fastfetch/Hypri.png && ! -L $h/.config/fastfetch/Hypri.png ]] && echo file || echo other)" "file"
check "and keeps the custom bytes untouched" \
  "$(cat "$h/.config/fastfetch/Hypri.png")" "custom-mascot-bytes"

h=$(setup_switcher_home switch-custom-link)
mkdir -p "$h/.config/fastfetch"
printf 'custom-target\n' >"$h/my-logo.png"
ln -sfn "$h/my-logo.png" "$h/.config/fastfetch/Hypri.png"

run_switcher "$h" lightone
check "switching with a custom symlink succeeds" "$?" "0"
check "and keeps the custom symlink target untouched" \
  "$(readlink "$h/.config/fastfetch/Hypri.png" 2>/dev/null || true)" "$h/my-logo.png"

h=$(setup_switcher_home switch-no-fastfetch)
run_switcher "$h" lightone
check "switching without ~/.config/fastfetch succeeds" "$?" "0"
check "and does not create ~/.config/fastfetch" \
  "$([[ -e $h/.config/fastfetch ]] && echo created || echo absent)" "absent"

# --- migration ---------------------------------------------------------------

h="$TMP/mig-light"
mkdir -p "$h/.config/fastfetch"
make_theme "$h" lightone light
cp "$DARK_LOGO" "$h/.config/fastfetch/Hypri.png"
ln -sfn "$h/.config/hypr/themes/lightone/generated/hyprland-colors.lua" "$h/.config/hypr/theme-active.lua"

run_migration "$h"
check "migration succeeds for an untouched logo on a light theme" "$?" "0"
check "and links Hypri.png to Hypri-light.png" \
  "$(readlink "$h/.config/fastfetch/Hypri.png" 2>/dev/null || true)" "$LIGHT_LOGO"

run_migration "$h"
check "running the migration again succeeds" "$?" "0"
check "and stays linked to Hypri-light.png" \
  "$(readlink "$h/.config/fastfetch/Hypri.png" 2>/dev/null || true)" "$LIGHT_LOGO"

h="$TMP/mig-dark"
mkdir -p "$h/.config/fastfetch"
make_theme "$h" darkone
cp "$DARK_LOGO" "$h/.config/fastfetch/Hypri.png"
ln -sfn "$h/.config/hypr/themes/darkone/generated/hyprland-colors.lua" "$h/.config/hypr/theme-active.lua"

run_migration "$h"
check "migration succeeds on a dark theme" "$?" "0"
check "and leaves dark Hypri.png as a regular file" \
  "$([[ -f $h/.config/fastfetch/Hypri.png && ! -L $h/.config/fastfetch/Hypri.png ]] && echo file || echo other)" "file"
check "with the shipped dark bytes" \
  "$(cmp -s "$DARK_LOGO" "$h/.config/fastfetch/Hypri.png" && echo same || echo different)" "same"

h="$TMP/mig-custom"
mkdir -p "$h/.config/fastfetch"
make_theme "$h" lightone light
printf 'my-custom-light-logo\n' >"$h/.config/fastfetch/Hypri.png"
ln -sfn "$h/.config/hypr/themes/lightone/generated/hyprland-colors.lua" "$h/.config/hypr/theme-active.lua"

run_migration "$h"
check "migration succeeds for a custom logo on a light theme" "$?" "0"
check "and leaves it as a regular file" \
  "$([[ -f $h/.config/fastfetch/Hypri.png && ! -L $h/.config/fastfetch/Hypri.png ]] && echo file || echo other)" "file"
check "with its custom bytes untouched" \
  "$(cat "$h/.config/fastfetch/Hypri.png")" "my-custom-light-logo"

h="$TMP/mig-bare"
mkdir -p "$h"
run_migration "$h"
check "migration succeeds on a bare home" "$?" "0"
check "and does not create ~/.config/fastfetch" \
  "$([[ -e $h/.config/fastfetch ]] && echo created || echo absent)" "absent"

if ((failures > 0)); then
  printf '\n%s check(s) failed\n' "$failures" >&2
  exit 1
fi
printf '\nall checks passed\n'
