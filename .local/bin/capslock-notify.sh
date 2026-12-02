#!/bin/bash

# Find capslock LED sysfs path
CAPS_LED=""
for led in /sys/class/leds/input*::capslock; do
  [ -r "$led/brightness" ] && CAPS_LED="$led/brightness" && break
done

if [ -z "$CAPS_LED" ]; then
  echo "No capslock LED found in sysfs, falling back to hyprctl" >&2
  check_capslock() {
    hyprctl devices -j | jq -r '.keyboards[] | select(.main == true) | .capsLock'
  }
  read_state() { check_capslock; }
else
  read_state() {
    local val
    read -r val < "$CAPS_LED"
    [ "$val" = "1" ] && echo "true" || echo "false"
  }
fi

# Initialize state
previous_state=$(read_state)

# Something to wait on without starting a process each time: a pipe this script
# holds both ends of, so a read on it never sees data or an end of file and
# returns at its timeout. /usr/bin/sleep here was two processes a second for
# the whole session.
exec {wait_fd}<> <(:)

# Poll for capslock state changes
while true; do
  current_state=$(read_state)

  if [ "$current_state" != "$previous_state" ]; then
    if [ "$current_state" = "true" ]; then
      notify-send -u normal -t 2000 "Caps Lock" "ON"
    else
      notify-send -u normal -t 2000 "Caps Lock" "OFF"
    fi
    previous_state="$current_state"
  fi

  read -rt 0.5 -u "$wait_fd"
done
