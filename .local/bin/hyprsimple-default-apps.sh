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
#
# The bar's Default apps panel uses two more forms:
#
#   hyprsimple-default-apps.sh --list            kind, app, name and whether it
#                                                is the current one, per line
#   hyprsimple-default-apps.sh --set <kind> <app>
#
# The kinds are browser, files, terminal, images and pdf.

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

TERMINALS="${XDG_CONFIG_HOME:-$HOME/.config}/xdg-terminals.list"

# The types one kind of app opens. An app is offered for a kind when it opens
# the first one, and choosing it sets every one of them it opens.
kind_types() {
  case $1 in
    browser) echo x-scheme-handler/https x-scheme-handler/http x-scheme-handler/about text/html application/xhtml+xml ;;
    files) echo inode/directory ;;
    images) printf 'image/%s ' png jpeg gif webp bmp tiff svg+xml avif heif jxl x-icon ;;
    pdf) echo application/pdf ;;
    *) return 1 ;;
  esac
}

# Every installed app, as id, name, ;types; and ;categories;. An id found in an
# earlier directory hides the same id in a later one, as it does for xdg-open.
apps() {
  local dir file id
  local -A seen=()
  local IFS=:
  for dir in $APPS_DIRS; do
    for file in "$dir"/*.desktop; do
      [[ -f $file ]] || continue
      id=${file##*/}
      [[ -n ${seen[$id]:-} ]] && continue
      seen[$id]=1
      awk -F= -v id="$id" '
        /^\[/ { entry = ($0 == "[Desktop Entry]"); next }
        !entry { next }
        $1 == "Name" && name == "" { name = substr($0, 6) }
        $1 == "MimeType" { types = $2 }
        $1 == "Categories" { cats = $2 }
        $1 == "Type" { type = $2 }
        # Hidden means deleted. NoDisplay only keeps an app out of menus, and
        # swayimg sets it while still being the image viewer.
        $1 == "Hidden" && $2 == "true" { hidden = 1 }
        END { if (type == "Application" && !hidden && name != "") printf "%s\t%s\t;%s;\t;%s;\n", id, name, types, cats }
      ' "$file"
    done
  done
}

# The terminal xdg-terminal-exec takes first from the list: a line that is not a
# comment, a directive or an exclusion.
current_terminal() {
  [[ -f $TERMINALS ]] || return 0
  grep -vE '^[[:space:]]*($|#|/|-)' "$TERMINALS" | head -1 | sed -E 's/^\+//; s/[[:space:]]+$//'
}

if [[ ${1:-} == --list ]]; then
  all=$(apps)
  for kind in browser files terminal images pdf; do
    if [[ $kind == terminal ]]; then
      current=$(current_terminal)
      # With no list, the one xdg-terminal-exec would pick on its own.
      [[ -z $current ]] && command -v xdg-terminal-exec >/dev/null && current=$(xdg-terminal-exec --print-id 2>/dev/null)
    else
      read -r first _ <<<"$(kind_types "$kind")"
      current=$(xdg-mime query default "$first" 2>/dev/null)
    fi
    while IFS=$'\t' read -r id name types cats; do
      [[ -n $id ]] || continue
      if [[ $kind == terminal ]]; then
        [[ $cats == *";TerminalEmulator;"* ]] || continue
      else
        [[ $types == *";$first;"* ]] || continue
      fi
      printf '%s\t%s\t%s\t%s\n' "$kind" "$id" "$name" "$([[ $id == "$current" ]] && echo 1 || echo 0)"
    done <<<"$all"
  done
  exit 0
fi

if [[ ${1:-} == --set ]]; then
  kind=${2:-} app=${3:-}
  # Only an app --list would offer for the kind, so a stray id never lands in
  # either list.
  offered=$("$0" --list | awk -F'\t' -v k="$kind" -v a="$app" '$1 == k && $2 == a')
  if [[ -z $kind || -z $app || -z $offered ]]; then
    echo "  $app is not an installed app for $kind." >&2
    exit 1
  fi
  if [[ $kind == terminal ]]; then
    [[ -L $TERMINALS ]] && TERMINALS=$(readlink -f "$TERMINALS")
    mkdir -p "$(dirname "$TERMINALS")" || exit 1
    # The choice goes first and every other line stays, so exclusions and
    # directives the user wrote survive.
    {
      echo "$app"
      [[ -f $TERMINALS ]] && grep -vxF -e "$app" -e "+$app" "$TERMINALS"
    } >"$TERMINALS.hyprsimple.tmp" || exit 1
    mv "$TERMINALS.hyprsimple.tmp" "$TERMINALS" || exit 1
  else
    types=$(apps | awk -F'\t' -v a="$app" '$1 == a { print $3 }')
    set_types=()
    for type in $(kind_types "$kind"); do
      [[ $types == *";$type;"* ]] && set_types+=("$type")
    done
    xdg-mime default "$app" "${set_types[@]}" || exit 1
  fi
  echo "  Set $app for $kind."
  exit 0
fi

# The terminal. No MIME type names one, so the terminal key runs
# xdg-terminal-exec, which reads a list of its own. It is written only when
# there is none, so a terminal you picked stays.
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
