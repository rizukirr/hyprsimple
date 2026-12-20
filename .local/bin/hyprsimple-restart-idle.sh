#!/bin/bash

# Restart hypridle when its config changed after it started. hypridle reads its
# config once, so an update to default/hypr/hypridle reached nobody until their
# next login: the fixed screen-off commands in 0.6.0 sat unused that way.
#
# A hypridle that is not running stays that way, since SUPER + SHIFT + I stops
# it on purpose.

CONF="${HYPRSIMPLE_PATH:-$HOME/.local/share/hyprsimple}/default/hypr/hypridle"

# Overridable so the suite need not sit through the waits.
WAIT="${HYPRSIMPLE_IDLE_START_WAIT:-0.4}"

pid=$(pgrep -xo hypridle) || exit 0

age=$(ps -o etimes= -p "$pid" | tr -d ' ')
[[ $age =~ ^[0-9]+$ ]] || exit 0
started=$(($(date +%s) - age))
[[ -n $(find -L "$CONF" -name '*.conf' -newermt "@$started" -print -quit 2>/dev/null) ]] || exit 0

# Over SSH or on a TTY a new one could not start, and an old hypridle still
# locks the screen where none at all does not.
if [[ -z ${WAYLAND_DISPLAY:-} ]]; then
  echo "The idle settings changed. Log out and back in to use them."
  exit 0
fi

pkill -x hypridle || exit 1
for _ in {1..20}; do
  pgrep -x hypridle >/dev/null || break
  sleep 0.1
done

setsid uwsm app -- hypridle >/dev/null 2>&1 &
sleep "$WAIT"
if ! pgrep -x hypridle >/dev/null; then
  echo "hypridle would not start again, so the screen will not lock when idle. Press SUPER + SHIFT + I to start it." >&2
  notify-send -u critical "Idle" "hypridle would not start, so the screen will not lock when idle"
  exit 1
fi
echo "The idle settings changed, so hypridle was restarted."
