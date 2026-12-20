#!/bin/bash

# Toggle between extended and mirror mode
# Auto-detects primary (built-in) and external monitors
#
# Usage: toggle-monitor-mirror.sh [on|off|toggle|restore|recover|lid] [quiet]
#   on      - force mirror mode
#   off     - force extended mode
#   toggle  - flip current mode (default)
#   restore - re-apply mirroring if it was asked for, after a config reload
#   recover - once the external display has gone, forget mirroring and turn the
#             laptop screen back on if the lid had turned it off
#   lid     - the lid opened or closed: turn the laptop screen on, or off while
#             an external display is on
#   quiet   - say nothing, for a caller that is not a keypress
#
# "on quiet" is what the monitor.added handler in default/hypr/autostart.lua
# runs, so plugging in an external display (a projector) mirrors the laptop
# screen rather than extending onto it. SUPER + SHIFT + M flips it afterwards.
#
# That handler did not exist until now. This comment claimed it did from the
# moment on|off|quiet were added, and nothing called any of them, so the modes
# were unreachable and quiet was never exercised. It did not work either: it
# suppressed the two error notifications and neither of the success ones, so
# the one caller it was written for would have popped a notification on every
# hotplug.

MODE="${1:-toggle}"
QUIET="${2:-}"

# Every notification goes through here. Putting the check in the two error
# paths only was what left quiet half done.
notify() {
  [[ $QUIET == "quiet" ]] && return 0
  notify-send "$@"
}

case "$MODE" in
on | off | toggle | restore | recover | lid) ;;
*)
  echo "Usage: $(basename "$0") [on|off|toggle|restore|recover|lid] [quiet]" >&2
  exit 2
  ;;
esac

# Whether mirroring is wanted, which is a different question from whether it is
# in force right now.
#
# hyprctl eval applies a monitor at runtime, and a runtime monitor does not
# survive hyprctl reload: the reload re-runs monitors.lua, whose hl.monitor call
# covers every output, and the mirror is gone. theme-switcher.sh reloads on
# every theme switch, so changing theme un-mirrored a projector mid
# presentation and said nothing.
#
# The intent is recorded here instead and re-applied on config.reloaded. It
# sits beside live_wallpaper_enabled, which records the same kind of thing the
# same way.
FLAG="${HYPRSIMPLE_MIRROR_FLAG:-${XDG_CACHE_HOME:-$HOME/.cache}/monitor_mirror_enabled}"

# Exists while the laptop screen is off because of the lid.
PANEL_OFF="$(dirname "$FLAG")/laptop_screen_off"

# One run at a time, so closing and opening the lid quickly cannot finish in
# the wrong order. The lid and the displays are read after the wait.
mkdir -p "$(dirname "$FLAG")"
exec 9<"$(dirname "$FLAG")"
flock -w 5 9

# "all", because hyprctl monitors leaves a mirroring display out. Disabled ones
# are dropped here instead. FALLBACK is what Hyprland makes up when no display
# is left, and nobody can look at it or at a headless one.
MONITORS=$(hyprctl monitors all -j | jq -c 'map(select(.disabled | not))')
PRIMARY=$(jq -r 'map(select(.name | test("^eDP")))[0].name // empty' <<<"$MONITORS")
# A display that is not mirroring yet comes first, so plugging in a second one
# mirrors that one.
EXTERNAL=$(jq -r 'map(select(.name | test("^(eDP|FALLBACK$|HEADLESS-)") | not))
  | sort_by(.mirrorOf != "none")[0].name // empty' <<<"$MONITORS")

# Both of these used to be `hyprctl keyword monitor "..."`, and Hyprland refuses
# that outright when the config is lua rather than hyprlang:
#
#   $ hyprctl keyword monitor "HDMI-A-1,preferred,auto,1"
#   keyword can't work with non-legacy parsers. Use eval.
#
# hyprsimple's config has been lua since the config split, so both calls have
# always failed, and the notifications below announced a change that had not
# happened. SUPER + SHIFT + M has never mirrored anything on any install.
#
# hyprctl eval runs a lua string against the same config, and hl.monitor takes
# the mirror as a field. It answers "ok", so a failure is visible rather than
# assumed away.
apply_monitor() {
  local out
  out=$(hyprctl "$@" 2>&1)
  if [[ $out != "ok" ]]; then
    echo "hyprctl rejected the monitor change: $out" >&2
    notify -u critical "Monitor Mode" "Hyprland rejected the change"
    return 1
  fi
}

# Reads the kernel's own answer, which is current by the time the lid event
# reaches Hyprland. A machine with no lid counts as open.
lid_closed() {
  grep -qs closed "${HYPRSIMPLE_LID_DIR:-/proc/acpi/button/lid}"/*/state
}

# Only called with an external display on. recover undoes it if that one goes.
panel_off() {
  : >"$PANEL_OFF"
  apply_monitor eval "hl.monitor({ output = \"$PRIMARY\", disabled = true })"
}

# A reload applies monitors.lua again, so the screen comes back the way the
# user set it up. A screen this script did not turn off is left alone.
panel_on() {
  [[ -f $PANEL_OFF ]] || return 0
  apply_monitor reload && rm -f "$PANEL_OFF"
}

# Nobody can see a laptop screen with the lid closed, so there is nothing to
# mirror and it goes off instead.
mirror_on() {
  if lid_closed; then
    panel_off
    return
  fi
  apply_monitor eval "hl.monitor({ output = \"$EXTERNAL\", mode = \"preferred\", position = \"auto\", scale = 1, mirror = \"$PRIMARY\" })" || return 1
  : >"$FLAG"
  notify "Monitor Mode" "Mirror mode enabled"
}

# A reload drops the mirror and applies monitors.lua again, so the display gets
# the scale and position the user chose there. The flag goes first, because the
# reload runs restore, which would mirror the display again.
mirror_off() {
  rm -f "$FLAG"
  apply_monitor reload || return 1
  notify "Monitor Mode" "Extended display enabled"
}

# mirrorOf holds the id of the mirrored display, not its name.
is_mirrored() {
  jq -e --arg external "$EXTERNAL" --arg primary "$PRIMARY" \
    '(map(select(.name == $primary))[0].id | tostring) as $id
      | any(.[]; .name == $external and .mirrorOf == $id)' <<<"$MONITORS" >/dev/null
}

# recover runs when a display is unplugged, so it has to work with no external
# monitor present. That is the state the checks below refuse, hence its place
# above them.
if [[ $MODE == recover ]]; then
  [[ -n $EXTERNAL ]] && exit 0
  rm -f "$FLAG"
  panel_on
  exit
fi

if [[ $MODE == lid ]]; then
  QUIET=quiet
  if ! lid_closed; then
    panel_on
    exit
  fi
  # With no external display the laptop screen is the only one, so it stays.
  [[ -n $PRIMARY && -n $EXTERNAL ]] || exit 0
  # A mirroring display has nothing to show once its source is off, so the
  # mirror goes first. The reload runs restore, which turns the screen off.
  if is_mirrored; then
    apply_monitor reload
    exit
  fi
  MODE=on
fi

# restore does nothing unless mirroring was asked for or the lid is closed, and
# is never a keypress. A reload turns the laptop screen on again.
if [[ $MODE == restore ]]; then
  [[ -f $FLAG ]] || lid_closed || exit 0
  MODE=on
  QUIET=quiet
fi

if [[ -z $EXTERNAL ]]; then
  notify "Monitor Mode" "No external monitor detected"
  exit 1
fi

if [[ -z $PRIMARY ]]; then
  notify "Monitor Mode" "No built-in (eDP) display detected"
  exit 1
fi

case "$MODE" in
on) mirror_on ;;
off) mirror_off ;;
toggle)
  if is_mirrored; then
    mirror_off
  else
    mirror_on
  fi
  ;;
esac
