#!/bin/bash
# Runs your own scripts when something happens in hyprsimple:
#
#   ~/.config/hyprsimple/hooks/<name>
#   ~/.config/hyprsimple/hooks/<name>.d/*    (in name order)
#
# Each runs with bash and gets the arguments after the name. Files ending in
# .sample are skipped. A hook that fails is reported and the others still run,
# and this always exits 0 for a valid name, so the caller carries on.
#
#   hyprsimple-hook.sh theme-set <theme>
#   hyprsimple-hook.sh wallpaper-set <path>
#   hyprsimple-hook.sh post-update

name="${1-}"
# The name becomes a path under the hooks directory, so nothing that could
# leave it is accepted.
if [[ -z $name || $name == */* || $name == . || $name == .. ]]; then
  echo "hyprsimple-hook: invalid hook name: $name" >&2
  exit 2
fi
shift

HOOKS="$HOME/.config/hyprsimple/hooks"

run_hook() {
  local hook="$1"
  shift
  [[ -f $hook && $hook != *.sample ]] || return 0
  if ! bash "$hook" "$@"; then
    echo "Hook failed: $hook" >&2
    # Said on screen too: theme and wallpaper changes run from the bar, where
    # stderr goes nowhere anyone reads.
    command -v notify-send >/dev/null &&
      notify-send -u critical "hyprsimple" "Hook failed: $hook" >/dev/null 2>&1
  fi
  return 0
}

run_hook "$HOOKS/$name" "$@"
for hook in "$HOOKS/$name.d"/*; do
  run_hook "$hook" "$@"
done
exit 0
