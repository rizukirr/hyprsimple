#!/bin/bash
# Usage: toggle-battery-limit.sh <on|off|once|status>
#   on     - stop charging at the firmware's limit, which is often 80%
#   off    - charge to 100%
#   once   - charge to 100% this time. battery-monitor.sh turns the limit back
#            on once the battery is full or the charger comes out.
#   status - print on, off, once or unsupported
#
# Through UPower, which allows this for the active session without sudo. Only
# batteries that report ChargeThresholdSupported are touched.

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/hyprsimple"
ONCE_FILE="$STATE_DIR/battery-limit-once"

usage() {
  echo "Usage: toggle-battery-limit.sh <on|off|once|status>" >&2
  exit 2
}

# busctl prints a typed value, such as: b true
prop() {
  local raw
  raw=$(busctl --system get-property org.freedesktop.UPower "$1" org.freedesktop.UPower.Device "$2" 2>/dev/null) || return 1
  raw=${raw#* }
  printf '%s\n' "${raw//\"/}"
}

batteries=()
while IFS= read -r path; do
  [[ $(prop "$path" ChargeThresholdSupported) == true ]] && batteries+=("$path")
done < <(busctl --system --no-pager tree --list org.freedesktop.UPower 2>/dev/null |
  grep '^/org/freedesktop/UPower/devices/battery_')

status() {
  if ((${#batteries[@]} == 0)); then
    echo unsupported
    return
  fi
  local path all_on=true
  for path in "${batteries[@]}"; do
    [[ $(prop "$path" ChargeThresholdEnabled) == true ]] || all_on=false
  done
  if [[ $all_on == true ]]; then
    echo on
  elif [[ -f $ONCE_FILE ]]; then
    echo once
  else
    echo off
  fi
}

# Set, then read back: a call UPower accepted but did not apply is a failure.
apply() {
  local want="$1" word=off path
  [[ $want == true ]] && word=on
  if ((${#batteries[@]} == 0)); then
    echo "Battery charge limit is not supported on this machine." >&2
    exit 1
  fi
  for path in "${batteries[@]}"; do
    busctl --system call org.freedesktop.UPower "$path" org.freedesktop.UPower.Device \
      EnableChargeThreshold b "$want" >/dev/null 2>&1
    if [[ $(prop "$path" ChargeThresholdEnabled) != "$want" ]]; then
      echo "UPower did not turn the charge limit $word on ${path##*/}." >&2
      exit 1
    fi
  done
}

case "${1-}" in
  status) status ;;
  on)
    apply true
    rm -f "$ONCE_FILE"
    ;;
  off)
    apply false
    rm -f "$ONCE_FILE"
    ;;
  once)
    apply false
    mkdir -p "$STATE_DIR"
    : >"$ONCE_FILE"
    ;;
  *) usage ;;
esac
