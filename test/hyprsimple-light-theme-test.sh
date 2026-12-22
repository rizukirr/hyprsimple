#!/bin/bash
# The hyprsimple-light theme and the swap of the hyprsimple theme's wallpapers
# both reach existing installs through migrations. This checks the light theme
# itself, that its migration adds it where it is missing, and that the wallpaper
# migration brings in the new set and removes only the old files it shipped.
#
# Every migration run is against a throwaway HOME, so the machine running this
# suite is never edited.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

failures=0
pass() { printf 'ok - %s\n' "$1"; }
fail() { printf 'not ok - %s\n' "$1" >&2; failures=$((failures + 1)); }
check() {
  if [[ $2 == "$3" ]]; then pass "$1"
  else printf 'not ok - %s (want %s, got %s)\n' "$1" "$3" "$2" >&2; failures=$((failures + 1)); fi
}

THEME="$REPO/.config/hypr/themes/hyprsimple-light"
ADD=$(grep -l "Add the hyprsimple-light theme" "$REPO"/migrations/*.sh | head -1)
SWAP=$(grep -l "Replace the hyprsimple theme's wallpapers" "$REPO"/migrations/*.sh | head -1)
run() { HOME="$1" HYPRSIMPLE_PATH="$REPO" bash "$2" >"$TMP/out" 2>&1; }
count() { find "$1" -maxdepth 1 -type f | wc -l | tr -d ' '; }

# --- the light theme ------------------------------------------------------------

check "the light theme ships with its colours" "$([[ -f $THEME/colors.toml ]] && echo yes || echo no)" "yes"
check "and is marked light" "$([[ -e $THEME/light.mode ]] && echo yes || echo no)" "yes"
check "and has wallpapers" "$(( $(count "$THEME/backgrounds") > 0 ))" "1"
check "its background is the brand's light canvas" "$(grep -c '^background = "#F5F7FC"$' "$THEME/colors.toml")" "1"

# --- adding it ------------------------------------------------------------------

[[ -n $ADD ]] || fail "no migration adds the hyprsimple-light theme"
[[ -n $SWAP ]] || fail "no migration replaces the hyprsimple wallpapers"
if [[ -z $ADD || -z $SWAP ]]; then
  printf '\n%s check(s) failed\n' "$failures" >&2
  exit 1
fi

h="$TMP/add"
mkdir -p "$h/.config/hypr/themes/nord"
echo mine >"$h/.config/hypr/themes/nord/colors.toml"
run "$h" "$ADD"
check "the add migration succeeds" "$?" "0"
check "and copies the light theme in full" \
  "$(diff -r "$THEME" "$h/.config/hypr/themes/hyprsimple-light" >/dev/null && echo same || echo different)" "same"
check "leaving the other themes alone" "$(cat "$h/.config/hypr/themes/nord/colors.toml")" "mine"

echo edited >"$h/.config/hypr/themes/hyprsimple-light/colors.toml"
run "$h" "$ADD"
check "a second run succeeds" "$?" "0"
check "and keeps a light theme the user already has" "$(cat "$h/.config/hypr/themes/hyprsimple-light/colors.toml")" "edited"

# --- swapping the hyprsimple wallpapers -------------------------------------------

h="$TMP/swap"
bg="$h/.config/hypr/themes/hyprsimple/backgrounds"
mkdir -p "$bg"
# The old wallpapers are not in the checkout any more, so a copy of the
# migration is run with the first two shipped hashes pointed at stand-in files.
printf 'old one\n' >"$bg/1-rainy-workspace.jpg"
printf 'old two\n' >"$bg/2-neon-cafe-street.jpg"
SWAP_COPY="$TMP/swap-migration.sh"
sed -e "s/=50bd4c5fb7a1b7623e917efc7848c94df3488cab5d2d8d5c16b2f9cc1110a221/=$(sha256sum <"$bg/1-rainy-workspace.jpg" | cut -d' ' -f1)/" \
  -e "s/=3a9de534ff82830ecfe8f46d5d8d8956207c14139f7c7e260557367f17cd5143/=$(sha256sum <"$bg/2-neon-cafe-street.jpg" | cut -d' ' -f1)/" \
  "$SWAP" >"$SWAP_COPY"
check "the copy targets the stand-ins" "$(grep -c "$(sha256sum <"$bg/1-rainy-workspace.jpg" | cut -d' ' -f1)" "$SWAP_COPY")" "1"
echo "my own picture" >"$bg/3-hyprsimple-cafe.jpg"
run "$h" "$SWAP_COPY"
check "the wallpaper migration succeeds" "$?" "0"
missing=""
for f in "$REPO"/.config/hypr/themes/hyprsimple/backgrounds/*.jpg; do
  cmp -s "$f" "$bg/$(basename "$f")" || missing+=" $(basename "$f")"
done
check "and brings in every new wallpaper" "$missing" ""
check "and removes the old ones it shipped" \
  "$([[ -e $bg/1-rainy-workspace.jpg || -e $bg/2-neon-cafe-street.jpg ]] && echo left || echo gone)" "gone"
check "but keeps a file the user put under an old name" "$(cat "$bg/3-hyprsimple-cafe.jpg")" "my own picture"
run "$h" "$SWAP_COPY"
check "and a second run succeeds" "$?" "0"

run "$TMP/none" "$SWAP"
check "a home without the hyprsimple theme is left alone" "$?$([[ -e $TMP/none/.config ]] && echo touched)" "0"

# --- light themes keep terminal text readable ---------------------------------------
#
# A see-through terminal over a bright wallpaper puts pale shapes behind pale
# text. A light theme makes the terminal opaque in Hyprland and in ghostty, and
# turns bold-is-bright off, since on a light theme the bright colours are lighter.

for name in hyprsimple hyprsimple-light; do
  mkdir -p "$TMP/render/$name"
  cp "$REPO/.config/hypr/themes/$name/colors.toml" "$TMP/render/$name/"
  [[ -f $REPO/.config/hypr/themes/$name/light.mode ]] && : >"$TMP/render/$name/light.mode"
  HOME="$TMP/render-home" HYPRSIMPLE_PATH="$REPO" bash "$REPO/.local/bin/theme-apply-templates.sh" "$TMP/render/$name" >/dev/null 2>&1
done
LIGHT_LUA="$TMP/render/hyprsimple-light/generated/hyprland-colors.lua"
DARK_LUA="$TMP/render/hyprsimple/generated/hyprland-colors.lua"
check "a light theme's Hyprland colours make terminals opaque" "$(grep -c '^if true then$' "$LIGHT_LUA")" "1"
check "and a dark theme's leave them see-through" "$(grep -c '^if false then$' "$DARK_LUA")" "1"
check "no placeholder is left unrendered" "$(grep -c '{{' "$LIGHT_LUA" "$DARK_LUA" | awk -F: '{s+=$2} END {print s}')" "0"
if command -v luac5.4 >/dev/null 2>&1 || command -v luac >/dev/null 2>&1; then
  check "and both are valid Lua" \
    "$("$(command -v luac5.4 || command -v luac)" -p "$LIGHT_LUA" "$DARK_LUA" && echo valid || echo invalid)" "valid"
fi

DH="$TMP/deliver"
mkdir -p "$DH/.config/ghostty" "$DH/bin"
printf '#!/bin/bash\nexit 0\n' >"$DH/bin/busctl"
printf '#!/bin/bash\nexit 0\n' >"$DH/bin/pkill"
chmod +x "$DH/bin/busctl" "$DH/bin/pkill"
printf 'font-size = 12\nbackground-opacity = 0.9\nbold-is-bright = true\n' >"$DH/.config/ghostty/config"
deliver() {
  HOME="$DH" PATH="$DH/bin:$PATH" bash -c 'source "$1"; deliver_theme_configs "$2"' _ \
    "$REPO/.local/bin/hyprsimple-theme-deliver.sh" "$TMP/render/$1" >/dev/null 2>&1
}
last() { grep -E "^$1 = " "$DH/.config/ghostty/config" | tail -1; }

deliver hyprsimple-light
check "ghostty is opaque on a light theme" "$(last background-opacity)" "background-opacity = 1"
check "with bold-is-bright off" "$(last bold-is-bright)" "bold-is-bright = false"
deliver hyprsimple-light
check "and switching to it again writes the block once" "$(grep -c '^# hyprsimple: light theme$' "$DH/.config/ghostty/config")" "1"
deliver hyprsimple
check "switching to a dark theme gives back the user's opacity" "$(last background-opacity)" "background-opacity = 0.9"
check "and the user's bold-is-bright" "$(last bold-is-bright)" "bold-is-bright = true"
check "and keeps their other settings" "$(grep -c '^font-size = 12$' "$DH/.config/ghostty/config")" "1"
if command -v ghostty >/dev/null 2>&1; then
  deliver hyprsimple-light
  check "ghostty accepts the light theme config" \
    "$(ghostty +validate-config --config-file="$DH/.config/ghostty/config" >/dev/null 2>&1 && echo yes || echo no)" "yes"
fi

if ((failures)); then
  printf '\n%s check(s) failed\n' "$failures" >&2
  exit 1
fi
printf '\nall checks passed\n'
