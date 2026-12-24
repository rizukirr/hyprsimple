#!/bin/bash

# Set which app opens links, folders, images and PDFs, and which terminal the
# terminal key opens, where you have not chosen one yet.
#
# Without a choice, a link or a file opens in whichever installed app happens to
# claim its type, which on a machine with a few apps installed can be a design
# tool for a PNG or an unrelated file manager for a folder. This names the apps
# hyprsimple installs: Firefox for web links and PDFs, Nautilus for folders and
# swayimg for images.
#
# A type that ~/.config/mimeapps.list already names is left alone, so any app
# you picked stays picked, and so is a type whose app is not installed. To
# change one later, edit ~/.config/mimeapps.list, or run
# `xdg-mime default <app>.desktop <type>`.
#
# The terminal is Ghostty, written to ~/.config/xdg-terminals.list only when
# that file does not exist. To pick another, put its desktop file name, such as
# kitty.desktop, on the first line.
#
# Safe to run again. Exits 1 only when the file could not be written.

set -u

LIST="${XDG_CONFIG_HOME:-$HOME/.config}/mimeapps.list"
# Overridable so the suite can arrange which apps are installed.
APPS_DIRS="${HYPRSIMPLE_APPS_DIRS:-${XDG_DATA_HOME:-$HOME/.local/share}/applications:/usr/share/applications}"

DEFAULTS=(
  firefox.desktop:x-scheme-handler/http
  firefox.desktop:x-scheme-handler/https
  firefox.desktop:x-scheme-handler/about
  firefox.desktop:text/html
  firefox.desktop:application/xhtml+xml
  firefox.desktop:application/pdf
  org.gnome.Nautilus.desktop:inode/directory
)
for type in png jpeg gif webp bmp tiff svg+xml avif heif jxl x-icon; do
  DEFAULTS+=("swayimg.desktop:image/$type")
done

installed() {
  local dir
  local IFS=:
  for dir in $APPS_DIRS; do
    [[ -f $dir/$1 ]] && return 0
  done
  return 1
}

# The terminal. No MIME type names one, so the terminal key runs
# xdg-terminal-exec, which reads a list of its own. It is written only when
# there is none, so a terminal you picked stays.
TERMINALS="${XDG_CONFIG_HOME:-$HOME/.config}/xdg-terminals.list"
if [[ ! -e $TERMINALS ]] && installed com.mitchellh.ghostty.desktop; then
  mkdir -p "$(dirname "$TERMINALS")" || exit 1
  echo com.mitchellh.ghostty.desktop >"$TERMINALS" || exit 1
  echo "  Set Ghostty as the terminal in $TERMINALS."
  terminal_set=1
fi

# The types the user's list already sets, in its [Default Applications] section.
chosen=$(awk '
  /^\[/ { section = $0; next }
  section == "[Default Applications]" && /=/ { sub(/=.*/, ""); print }
' "$LIST" 2>/dev/null)

add=()
for pair in "${DEFAULTS[@]}"; do
  app=${pair%%:*} type=${pair#*:}
  grep -qxF "$type" <<<"$chosen" && continue
  installed "$app" || continue
  add+=("$type=$app")
done

if ((${#add[@]} == 0)); then
  [[ -n ${terminal_set:-} ]] || echo "  Every default is already set, so nothing changed."
  exit 0
fi

# A list kept as a symlink, as dotfile managers do, is written through, so the
# link stays a link.
[[ -L $LIST ]] && LIST=$(readlink -f "$LIST")
mkdir -p "$(dirname "$LIST")" || exit 1
# Added under the existing [Default Applications] header, or a new one at the
# end. Written beside the list and moved over it, so a failed write leaves the
# old list whole.
tmp="$LIST.hyprsimple.tmp"
if grep -qxF "[Default Applications]" "$LIST" 2>/dev/null; then
  ADD="$(printf '%s\n' "${add[@]}")" awk '
    { print }
    $0 == "[Default Applications]" && !done { print ENVIRON["ADD"]; done = 1 }
  ' "$LIST" >"$tmp" || exit 1
else
  {
    [[ -s $LIST ]] && { cat "$LIST"; echo; }
    echo "[Default Applications]"
    printf '%s\n' "${add[@]}"
  } >"$tmp" || exit 1
fi
mv "$tmp" "$LIST" || exit 1

echo "  Set ${#add[@]} default app(s) in $LIST."
