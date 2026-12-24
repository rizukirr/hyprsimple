#!/bin/bash
# hyprsimple-default-apps.sh names the app that opens links, folders, images and
# PDFs, and only where the user has not chosen one. This checks it fills in an
# empty list, keeps every choice already made, skips an app that is not
# installed, adds nothing on a second run, writes through a symlinked list, and
# that install.sh and a migration both run it.
#
# Every run is against a throwaway HOME, so the machine running this suite is
# never edited.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$REPO/.local/bin/hyprsimple-default-apps.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP:?}"' EXIT

failures=0
pass() { printf 'ok - %s\n' "$1"; }
fail() { printf 'not ok - %s\n' "$1" >&2; failures=$((failures + 1)); }
check() {
  if [[ $2 == "$3" ]]; then pass "$1"
  else printf 'not ok - %s (want %s, got %s)\n' "$1" "$3" "$2" >&2; failures=$((failures + 1)); fi
}

# Installed apps, as desktop files in a directory of their own.
APPS="$TMP/apps"
mkdir -p "$APPS"
for app in firefox org.gnome.Nautilus swayimg com.mitchellh.ghostty; do : >"$APPS/$app.desktop"; done

run() { HOME="$1" XDG_CONFIG_HOME="" HYPRSIMPLE_APPS_DIRS="$APPS" bash "$SCRIPT" >"$TMP/out" 2>&1; }
value() { awk -F= -v t="$2" '/^\[/{s=$0;next} s=="[Default Applications]" && $1==t {print $2}' "$1/.config/mimeapps.list"; }

# --- an empty home ------------------------------------------------------------

h="$TMP/empty"; mkdir -p "$h"
run "$h"
check "it succeeds on a home with no list" "$?" "0"
check "links open in Firefox" "$(value "$h" x-scheme-handler/https)" "firefox.desktop"
check "PDFs open in Firefox" "$(value "$h" application/pdf)" "firefox.desktop"
check "folders open in Nautilus" "$(value "$h" inode/directory)" "org.gnome.Nautilus.desktop"
check "PNGs open in swayimg" "$(value "$h" image/png)" "swayimg.desktop"
check "the terminal is Ghostty" "$(cat "$h/.config/xdg-terminals.list")" "com.mitchellh.ghostty.desktop"
before=$(cat "$h/.config/mimeapps.list")
run "$h"
check "a second run changes nothing" "$(cat "$h/.config/mimeapps.list")" "$before"
check "and says so" "$(grep -c 'nothing changed' "$TMP/out")" "1"

# --- a home where the user chose apps ------------------------------------------

h="$TMP/chosen"; mkdir -p "$h/.config"
cat >"$h/.config/mimeapps.list" <<'EOF'
[Added Associations]
image/png=gimp.desktop;

[Default Applications]
x-scheme-handler/https=brave-browser.desktop
inode/directory=org.kde.dolphin.desktop;
EOF
run "$h"
check "it succeeds on a list the user wrote" "$?" "0"
check "the user's browser stays" "$(value "$h" x-scheme-handler/https)" "brave-browser.desktop"
check "and their file manager" "$(value "$h" inode/directory)" "org.kde.dolphin.desktop;"
check "a type they did not set is filled in" "$(value "$h" image/png)" "swayimg.desktop"
check "their other sections are kept" "$(grep -c '^image/png=gimp.desktop;$' "$h/.config/mimeapps.list")" "1"
check "there is still one Default Applications section" "$(grep -c '^\[Default Applications\]$' "$h/.config/mimeapps.list")" "1"
check "and no temporary file is left" "$(find "$h/.config" -name '*.tmp' | wc -l | tr -d ' ')" "0"

# --- a list with no Default Applications section ---------------------------------

h="$TMP/nosection"; mkdir -p "$h/.config"
printf '[Added Associations]\ntext/html=firefox.desktop;\n' >"$h/.config/mimeapps.list"
run "$h"
check "a section is added where the list had none" "$(value "$h" text/html)" "firefox.desktop"
check "after what was there" "$(head -1 "$h/.config/mimeapps.list")" "[Added Associations]"

# --- a terminal the user chose -----------------------------------------------------

h="$TMP/term"; mkdir -p "$h/.config"
echo kitty.desktop >"$h/.config/xdg-terminals.list"
run "$h"
check "a terminal list the user wrote is kept" "$(cat "$h/.config/xdg-terminals.list")" "kitty.desktop"

h="$TMP/termonly"; mkdir -p "$h/.config"
cp "$TMP/empty/.config/mimeapps.list" "$h/.config/"
run "$h"
check "a home with every type set still gets a terminal" "$(cat "$h/.config/xdg-terminals.list")" "com.mitchellh.ghostty.desktop"
check "and does not claim nothing changed" "$(grep -c 'nothing changed' "$TMP/out")" "0"

# --- an app that is not installed ---------------------------------------------------

h="$TMP/noimg"; mkdir -p "$h"
rm "$APPS/swayimg.desktop"
run "$h"
check "a type whose app is missing is left unset" "$(value "$h" image/png)" ""
check "while the others are set" "$(value "$h" inode/directory)" "org.gnome.Nautilus.desktop"
h="$TMP/noterm"; mkdir -p "$h"
rm "$APPS/com.mitchellh.ghostty.desktop"
run "$h"
check "no terminal list is written when Ghostty is missing" "$([[ -e $h/.config/xdg-terminals.list ]] && echo written || echo absent)" "absent"
: >"$APPS/com.mitchellh.ghostty.desktop"
: >"$APPS/swayimg.desktop"

# --- a symlinked list ----------------------------------------------------------------

h="$TMP/link"; mkdir -p "$h/.config" "$h/dotfiles"
printf '[Default Applications]\n' >"$h/dotfiles/mimeapps.list"
ln -s "$h/dotfiles/mimeapps.list" "$h/.config/mimeapps.list"
run "$h"
check "a symlinked list stays a symlink" "$([[ -L $h/.config/mimeapps.list ]] && echo link || echo file)" "link"
check "and is written through" "$(grep -c '^image/png=swayimg.desktop$' "$h/dotfiles/mimeapps.list")" "1"

# --- who runs it ------------------------------------------------------------------------

mapfile -t MIGRATIONS < <(grep -l 'hyprsimple-default-apps.sh' "$REPO"/migrations/*.sh)
check "two migrations run it, the second for the terminal" "${#MIGRATIONS[@]}" "2"
for MIGRATION in "${MIGRATIONS[@]}"; do
  name=$(basename "$MIGRATION")
  check "$name says what it does first" "$(head -1 "$MIGRATION" | grep -c '^echo ')" "1"
  h="$TMP/migrated-$name"; mkdir -p "$h"
  HOME="$h" XDG_CONFIG_HOME="" HYPRSIMPLE_PATH="$REPO" HYPRSIMPLE_APPS_DIRS="$APPS" bash "$MIGRATION" >/dev/null 2>&1
  check "$name succeeds" "$?" "0"
  check "$name sets the defaults" "$(value "$h" inode/directory)" "org.gnome.Nautilus.desktop"
  check "$name sets the terminal" "$(cat "$h/.config/xdg-terminals.list")" "com.mitchellh.ghostty.desktop"
done
check "install.sh runs it on a new install" \
  "$(grep -c '"$HOME/.local/bin/hyprsimple-default-apps.sh"' "$REPO/install.sh")" "1"

if ((failures)); then
  printf '\n%s check(s) failed\n' "$failures" >&2
  exit 1
fi
printf '\nall checks passed\n'
