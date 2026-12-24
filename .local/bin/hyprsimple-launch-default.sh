#!/bin/bash

# Open the app the system names for a type, so the browser and file manager keys
# open the same app a clicked link or folder does.
#
#   hyprsimple-launch-default.sh x-scheme-handler/https firefox
#
# The type's default comes from xdg-mime, which reads ~/.config/mimeapps.list.
# When no default is set, or its desktop file is not installed, the fallback
# command after the type runs instead. Set browser or fileManager in
# ~/.config/hypr/vars.lua to bypass this.

set -u

type="${1:?usage: $(basename "$0") <mime-type> <fallback command...>}"
shift

app="$(xdg-mime query default "$type" 2>/dev/null)"

if [[ $app == *.desktop ]]; then
  IFS=: read -ra dirs <<<"${XDG_DATA_HOME:-$HOME/.local/share}:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
  for dir in "${dirs[@]}"; do
    [[ -f $dir/applications/$app ]] && exec uwsm app -- "$app"
  done
fi

exec uwsm app -- "$@"
