#!/bin/bash
# Three defects that shipped because nothing ran the code: an unquoted path in
# screenshot.sh, a misspelled hyprshot flag beside it, and a battery loop that
# sent one notification per threshold rather than one per crossing.
# Never invokes hyprshot, upower or brightnessctl for real.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$REPO/.local/bin"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

failures=0
pass() { printf 'ok - %s\n' "$1"; }
check() {
  if [[ $2 == "$3" ]]; then pass "$1"
  else printf 'not ok - %s (want %s, got %s)\n' "$1" "$3" "$2" >&2; failures=$((failures + 1)); fi
}

STUB="$TMP/bin"; mkdir -p "$STUB"
LOG="$TMP/calls"

# Records one line per invocation: the argument count, then the arguments. The
# count is the point. An unquoted path containing a space arrives as two
# arguments and the count goes up, which is the defect, and no assertion on the
# text alone would see it.
cat >"$STUB/hyprshot" <<'STUBEOF'
#!/bin/bash
printf '%s|%s\n' "$#" "$*" >>"${CALL_LOG:?}"
STUBEOF
chmod +x "$STUB/hyprshot"
printf '#!/bin/bash\nexit 0\n' >"$STUB/notify-send"; chmod +x "$STUB/notify-send"

# A home directory with a space in it, which is what the quoting bug needs to
# show itself. Nothing here touches the real home.
SPACED="$TMP/home with space"
mkdir -p "$SPACED"

for mode in window region monitor; do
  : >"$LOG"
  CALL_LOG="$LOG" HOME="$SPACED" PATH="$STUB:$PATH" bash "$BIN/screenshot.sh" "$mode" >/dev/null 2>&1
  check "screenshot $mode passes the output folder as one argument" \
    "$(cut -d'|' -f1 <"$LOG")" "5"
done

# hyprshot documents -z, --freeze. screenshot.sh spent its whole life passing
# --freze, which getopt rejects while the screenshot proceeds unfrozen, so the
# one mode where freezing matters never froze.
check "no screenshot mode passes a flag hyprshot does not know" \
  "$(grep -c -- '--freze' "$BIN/screenshot.sh")" "0"

# hyprshot notifies unless told not to, so a mode that also notifies here sent
# two messages for one keypress. Measured before the fix, with a hyprshot stub
# notifying the way the real one does: two notifications, "Image copied to the
# clipboard" and "Copied to clipboard".
cat >"$STUB/hyprshot" <<'STUBEOF'
#!/bin/bash
printf '%s|%s
' "$#" "$*" >>"${CALL_LOG:?}"
# The real hyprshot notifies unless --silent is passed.
for a in "$@"; do [[ $a == --silent ]] && exit 0; done
notify-send "Screenshot saved" "Image copied to the clipboard"
STUBEOF
chmod +x "$STUB/hyprshot"
NLOG_SHOT="$TMP/shot-notifications"
cat >"$STUB/notify-send" <<'STUBEOF'
#!/bin/bash
printf '%s
' "$*" >>"${NOTIFY_LOG:?}"
STUBEOF
chmod +x "$STUB/notify-send"

for mode in clipboard window region monitor; do
  : >"$LOG"; : >"$NLOG_SHOT"
  CALL_LOG="$LOG" NOTIFY_LOG="$NLOG_SHOT" HOME="$SPACED" PATH="$STUB:$PATH"     bash "$BIN/screenshot.sh" "$mode" >/dev/null 2>&1
  check "screenshot $mode notifies exactly once" \
    "$(wc -l <"$NLOG_SHOT" | tr -d ' ')" "1"
done

# A mode that is not one of the four used to fall past every branch and exit 0.
: >"$LOG"; : >"$NLOG_SHOT"
CALL_LOG="$LOG" NOTIFY_LOG="$NLOG_SHOT" HOME="$SPACED" PATH="$STUB:$PATH" \
  bash "$BIN/screenshot.sh" clipbaord >"$TMP/shot-out" 2>"$TMP/shot-err"
check "an unknown mode exits non-zero" "$?" "1"
check "and takes no screenshot" "$(wc -l <"$LOG" | tr -d ' ')" "0"
check "and puts its usage on stderr" "$(grep -c 'Usage:' "$TMP/shot-err")" "1"
check "and nothing on stdout" "$(wc -c <"$TMP/shot-out" | tr -d ' ')" "0"

# The original hyprshot stub, restored for anything after this point.
cat >"$STUB/hyprshot" <<'STUBEOF'
#!/bin/bash
printf '%s|%s
' "$#" "$*" >>"${CALL_LOG:?}"
STUBEOF
chmod +x "$STUB/hyprshot"
printf '#!/bin/bash
exit 0
' >"$STUB/notify-send"; chmod +x "$STUB/notify-send"
# Read from the region case itself. Counted across the whole file it also found
# region-clipboard, which freezes the same way, and read 2.
check "region freezes the screen" \
  "$(sed -n '/^region)/,/;;/p' "$BIN/screenshot.sh" | grep -c -- '-m region --freeze')" "1"

# --- battery ---------------------------------------------------------------

# The dimming is logged rather than swallowed. It used to be `exit 0`, which is
# why nothing noticed that it ran on every tick instead of once per crossing.
BLOG="$TMP/brightness"
cat >"$STUB/brightnessctl" <<'STUBEOF'
#!/bin/bash
printf '%s\n' "$*" >>"${BRIGHT_LOG:?}"
STUBEOF
chmod +x "$STUB/brightnessctl"
NLOG="$TMP/notifications"
cat >"$STUB/notify-send" <<'STUBEOF'
#!/bin/bash
printf '%s\n' "$*" >>"${NOTIFY_LOG:?}"
STUBEOF
chmod +x "$STUB/notify-send"
# The monitor switches the power profile, so it must never reach the real
# powerprofilesctl from here: on a machine that has the daemon, this suite
# would put it into power-saver. The stub keeps a profile of its own in a file,
# and refuses a switch when REFUSE_PROFILE is set, as the daemon can.
PROFILE="$TMP/profile"
PF="$TMP/profile-before-low"
cat >"$STUB/powerprofilesctl" <<'STUBEOF'
#!/bin/bash
case "$1" in
  get) cat "${PROFILE_STATE:?}" ;;
  set) [[ -z ${REFUSE_PROFILE:-} ]] || exit 1; printf '%s\n' "$2" >"${PROFILE_STATE:?}" ;;
esac
STUBEOF
chmod +x "$STUB/powerprofilesctl"
export PROFILE_STATE="$PROFILE"
printf 'balanced\n' >"$PROFILE"

battery_at() {
  cat >"$STUB/upower" <<STUBEOF
#!/bin/bash
[[ \$1 == -e ]] && { echo /org/freedesktop/UPower/devices/BAT0; exit 0; }
echo "    percentage:          $1%"
echo "    state:               discharging"
STUBEOF
  chmod +x "$STUB/upower"
}

# Both under the suite's own temp directory. These used to be the real paths,
# so running the suite deleted the live notification flag out from under the
# running service and left a record of 500 behind it, which the next charge
# would have restored the screen to.
FLAG="$TMP/battery-flag"
run_battery() {
  battery_at "$1"
  HYPRSIMPLE_BATTERY_FLAG="$FLAG" HYPRSIMPLE_BRIGHTNESS_FILE="$TMP/record" \
    HYPRSIMPLE_PROFILE_FILE="$PF" \
    NOTIFY_LOG="$NLOG" BRIGHT_LOG="$BLOG" PATH="$STUB:$PATH" \
    bash "$BIN/battery-monitor.sh" >/dev/null 2>&1
}

# 9% is at or below 20, 15 and 10. The old loop notified once for each.
rm -f "$FLAG"; : >"$NLOG"; : >"$BLOG"
run_battery 9
check "one reading crossing three thresholds notifies once" \
  "$(grep -c 'Battery Low' "$NLOG")" "1"
check "the notification names the level the battery is at" \
  "$(grep -c 'Battery at 9%' "$NLOG")" "1"

# 2% is at or below all five.
rm -f "$FLAG"; : >"$NLOG"; : >"$BLOG"
run_battery 2
check "one reading crossing five thresholds still notifies once" \
  "$(grep -c 'Battery Low' "$NLOG")" "1"

# Falling into a lower band must notify again. This is the half that a naive
# once-ever flag would break, so it is asserted rather than assumed.
rm -f "$FLAG"; : >"$NLOG"; : >"$BLOG"
run_battery 9
run_battery 4
check "falling into a lower band notifies again" \
  "$(grep -c 'Battery Low' "$NLOG")" "2"

# Staying in the same band must not.
: >"$NLOG"; : >"$BLOG"
run_battery 4
check "a second reading in the same band does not notify again" \
  "$(grep -c 'Battery Low' "$NLOG")" "0"

# The dimming has to follow the same rule as the message, and did not. The
# timer fires every 30 seconds, so a battery sitting below 20% had its screen
# forced back to 5% twice a minute: raise it to read something and half a
# minute later it was dark again. Four ticks in one band produced four sets.
rm -f "$FLAG"; : >"$NLOG"; : >"$BLOG"
run_battery 9
run_battery 9
run_battery 9
run_battery 9
check "four readings in one band dim the screen once, not four times" \
  "$(grep -c 'set 5%' "$BLOG")" "1"
check "and notify once" "$(grep -c 'Battery Low' "$NLOG")" "1"

# Falling further still has to act, or the fix above would be a way to dim
# never rather than once.
run_battery 4
check "falling into a lower band dims again" \
  "$(grep -c 'set 5%' "$BLOG")" "2"

# Charging clears the flag, so the next discharge dims again.
cat >"$STUB/upower" <<'STUBEOF'
#!/bin/bash
[[ $1 == -e ]] && { echo /org/freedesktop/UPower/devices/BAT0; exit 0; }
echo "    percentage:          80%"
echo "    state:               charging"
STUBEOF
chmod +x "$STUB/upower"
HYPRSIMPLE_BATTERY_FLAG="$FLAG" HYPRSIMPLE_BRIGHTNESS_FILE="$TMP/record" \
  HYPRSIMPLE_PROFILE_FILE="$PF" \
  NOTIFY_LOG="$NLOG" BRIGHT_LOG="$BLOG" PATH="$STUB:$PATH" \
  bash "$BIN/battery-monitor.sh" >/dev/null 2>&1
check "charging clears the flag" \
  "$([[ -f $FLAG ]] && echo present || echo gone)" "gone"
: >"$BLOG"
run_battery 9
check "and the next discharge dims once more" \
  "$(grep -c 'set 5%' "$BLOG")" "1"

# Above every threshold nothing happens at all.
rm -f "$FLAG"; : >"$NLOG"; : >"$BLOG"
run_battery 55
check "a healthy battery is left alone" "$(wc -l <"$BLOG" | tr -d ' ')" "0"
check "and says nothing" "$(wc -l <"$NLOG" | tr -d ' ')" "0"

rm -f "$FLAG"

# --- and the dim is undone when the charger goes in --------------------------
#
# The dimming had no counterpart. A low battery took the screen to 5% and left
# it there: plugging in cleared the flag and nothing else, so the screen stayed
# dark until it was raised by hand, every time, long after the notification
# explaining it had gone. Measured on a live machine charging at 4% with the
# panel sitting at 5%.
#
# The stub tracks a real level, so these read what the script actually left the
# screen at rather than which commands it issued.

BF="$TMP/before-dim"
LEVEL="$TMP/level"
cat >"$STUB/brightnessctl" <<'STUBEOF'
#!/bin/bash
if [[ $1 == -m ]]; then
  printf 'intel_backlight,backlight,%s,%s%%,48000\n' "$(cat "$LEVEL_FILE")" "$(cat "$LEVEL_FILE")"
  exit 0
fi
if [[ $1 == set ]]; then
  printf '%s' "${2%\%}" >"$LEVEL_FILE"
  printf '%s\n' "$*" >>"${BRIGHT_LOG:?}"
fi
STUBEOF
chmod +x "$STUB/brightnessctl"

charging_at() {
  cat >"$STUB/upower" <<STUBEOF
#!/bin/bash
[[ \$1 == -e ]] && { echo /org/freedesktop/UPower/devices/BAT0; exit 0; }
echo "    percentage:          $1%"
echo "    state:               charging"
STUBEOF
  chmod +x "$STUB/upower"
}
run_at() {
  local pct="$1" state="${2:-discharging}"
  if [[ $state == charging ]]; then charging_at "$pct"; else battery_at "$pct"; fi
  LEVEL_FILE="$LEVEL" HYPRSIMPLE_BRIGHTNESS_FILE="$BF" \
    HYPRSIMPLE_BATTERY_FLAG="$FLAG" HYPRSIMPLE_PROFILE_FILE="$PF" \
    NOTIFY_LOG="$NLOG" BRIGHT_LOG="$BLOG" PATH="$STUB:$PATH" \
    bash "$BIN/battery-monitor.sh" >/dev/null 2>&1
}
level() { cat "$LEVEL"; }

rm -f "$FLAG" "$BF"; : >"$NLOG"; : >"$BLOG"; printf '80' >"$LEVEL"
run_at 9
check "a low battery dims the screen" "$(level)" "5"
check "and records where it was" "$(cat "$BF" 2>/dev/null)" "80"

run_at 4
check "falling further dims again" "$(level)" "5"
check "without overwriting the recorded value with the dim one" \
  "$(cat "$BF" 2>/dev/null)" "80"

run_at 20 charging
check "plugging in puts the brightness back" "$(level)" "80"
check "and says so" "$(grep -c 'brightness 80% restored' "$NLOG")" "1"
check "and forgets the record, so the next discharge starts clean" \
  "$([[ -f $BF ]] && echo kept || echo cleared)" "cleared"

# 5% is too dark to work at, so the usual thing is to nudge it up to read.
# That nudge used to cancel the restore: the charger went in, the screen stayed
# where the nudge left it and nothing was said. Reported from a real machine.
rm -f "$FLAG" "$BF" "$PF"; : >"$NLOG"; : >"$BLOG"; printf '80' >"$LEVEL"
run_at 9
printf '45' >"$LEVEL"
run_at 20 charging
check "a screen raised a little since the dim still goes back to where it was" "$(level)" "80"
check "and that is announced" "$(grep -c '^Charging .*brightness 80% restored' "$NLOG")" "1"

# Brighter than before is a choice, and is left alone.
rm -f "$FLAG" "$BF" "$PF"; : >"$NLOG"; : >"$BLOG"; printf '80' >"$LEVEL"
run_at 9
printf '95' >"$LEVEL"
run_at 20 charging
check "a screen set brighter than before the dim is left alone" "$(level)" "95"
check "and nothing is announced about restoring it" \
  "$(grep -c 'brightness .* restored' "$NLOG")" "0"
check "but the record is still cleared" \
  "$([[ -f $BF ]] && echo kept || echo cleared)" "cleared"

# Charging with no dim behind it must not touch the screen at all.
rm -f "$FLAG" "$BF"; : >"$NLOG"; : >"$BLOG"; printf '70' >"$LEVEL"
run_at 90 charging
check "charging with nothing to restore leaves the screen alone" "$(level)" "70"
check "and issues no brightness command" "$(grep -c 'set' "$BLOG")" "0"
check "and says nothing, because the bar already shows a charger" "$(wc -l <"$NLOG" | tr -d ' ')" "0"

# --- and a low battery switches to the power-saver profile -------------------
#
# The same shape as the dimming: the profile in use is remembered once, the
# switch is made, and the charger puts it back.

profile() { cat "$PROFILE"; }
rm -f "$FLAG" "$BF" "$PF"; : >"$NLOG"; : >"$BLOG"; printf '80' >"$LEVEL"; printf 'balanced\n' >"$PROFILE"
run_at 19
check "a low battery switches to power-saver" "$(profile)" "power-saver"
check "and records the profile it left" "$(cat "$PF" 2>/dev/null)" "balanced"
check "and the warning says so" "$(grep -c 'Battery Low Battery at 19%, brightness reduced to 5%, power saver on' "$NLOG")" "1"

run_at 9
check "falling further does not record power-saver as the profile to return to" \
  "$(cat "$PF" 2>/dev/null)" "balanced"

: >"$NLOG"
run_at 25 charging
check "plugging in puts the profile back" "$(profile)" "balanced"
check "and the brightness with it" "$(level)" "80"
check "and one notification names both" \
  "$(grep -c '^Charging Battery at 25%, balanced mode and brightness 80% restored$' "$NLOG")" "1"
check "and it is not a critical one" "$(grep -c -- '-u critical' "$NLOG")" "0"
check "and the record is cleared" "$([[ -f $PF ]] && echo kept || echo cleared)" "cleared"

: >"$NLOG"
run_at 30 charging
check "the next tick on the charger says nothing more" "$(wc -l <"$NLOG" | tr -d ' ')" "0"

# A profile chosen since the warning, in the system panel or a terminal, is a
# choice. It is left alone, and the charger is still announced.
rm -f "$FLAG" "$BF" "$PF"; : >"$NLOG"; printf '80' >"$LEVEL"; printf 'balanced\n' >"$PROFILE"
run_at 19
printf 'performance\n' >"$PROFILE"
printf '95' >"$LEVEL"
run_at 25 charging
check "a profile chosen since the warning is left alone" "$(profile)" "performance"
check "and the charger is still announced, with nothing claimed as restored" \
  "$(grep -c '^Charging Battery at 25%$' "$NLOG")" "1"

# Already in power-saver: nothing to remember, and nothing to go back to.
rm -f "$FLAG" "$BF" "$PF"; : >"$NLOG"; printf '80' >"$LEVEL"; printf 'power-saver\n' >"$PROFILE"
run_at 19
check "a machine already in power-saver records nothing" "$([[ -f $PF ]] && echo kept || echo none)" "none"
run_at 25 charging
check "and stays in power-saver on the charger" "$(profile)" "power-saver"

# The daemon can refuse. The warning must not claim a switch that did not happen.
rm -f "$FLAG" "$BF" "$PF"; : >"$NLOG"; printf '80' >"$LEVEL"; printf 'balanced\n' >"$PROFILE"
REFUSE_PROFILE=1 run_at 19
check "a refused switch leaves the profile where it was" "$(profile)" "balanced"
check "and the warning does not claim power saver" "$(grep -c 'power saver on' "$NLOG")" "0"
check "while the low battery is still announced" "$(grep -c 'Battery Low' "$NLOG")" "1"

# The profile record survives a reboot, because the daemon's profile does. A
# machine that ran flat in power-saver comes back on the charger with no flag
# and no brightness record, and must still be taken out of power-saver.
rm -f "$FLAG" "$BF" "$PF"; : >"$NLOG"; printf '80' >"$LEVEL"; printf 'power-saver\n' >"$PROFILE"
printf 'performance\n' >"$PF"
run_at 12 charging
check "a profile record alone, as after a reboot, is still acted on" "$(profile)" "performance"
check "and announced" "$(grep -c '^Charging Battery at 12%, performance mode restored$' "$NLOG")" "1"

# A record that is not a profile name is never passed to the daemon.
rm -f "$FLAG" "$BF" "$PF"; : >"$NLOG"; printf 'power-saver\n' >"$PROFILE"
printf -- '--evil\n' >"$PF"
run_at 12 charging
check "a damaged profile record is discarded, not used" "$(profile)" "power-saver"
check "and removed" "$([[ -f $PF ]] && echo kept || echo cleared)" "cleared"
check "the default record is outside /tmp, where a reboot would lose it" \
  "$(grep -c '^STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/hyprsimple"$' "$BIN/battery-monitor.sh")" "1"
printf 'balanced\n' >"$PROFILE"


# A leftover record that is not a number counts as no record. /tmp is shared,
# and an empty file left there would otherwise block the real brightness from
# ever being written, losing the restore with nothing to show for it.
rm -f "$FLAG"; : >"$NLOG"; : >"$BLOG"; printf '80' >"$LEVEL"
printf '\n' >"$BF"
run_at 9
check "an empty leftover record is replaced with the real brightness" \
  "$(cat "$BF" 2>/dev/null)" "80"
run_at 20 charging
check "so the restore still happens" "$(level)" "80"

rm -f "$FLAG"; : >"$NLOG"; : >"$BLOG"; printf '80' >"$LEVEL"
printf 'garbage' >"$BF"
run_at 9
check "and so is a record that is not a number" \
  "$(cat "$BF" 2>/dev/null)" "80"

# hypridle dims to the same level, and gets there first: its brightness
# listener fires after ten minutes idle, and a battery falls past a threshold
# whenever it does. A crossing during that idle used to read the screen at 5
# and record 5 as the brightness to go back to, and the restore rejects 5, so
# the charger went in and the screen stayed dark. This is the whole sequence.

rm -f "$FLAG" "$BF"; : >"$NLOG"; : >"$BLOG"; printf '80' >"$LEVEL"
printf '5' >"$LEVEL"                       # hypridle has dimmed it
run_at 19
check "a crossing while the screen is already dim records nothing" \
  "$([[ -f $BF ]] && cat "$BF" || echo none)" "none"
check "and issues no brightness command, because it is already there" \
  "$(grep -c 'set 5%' "$BLOG")" "0"
check "while still announcing the low battery" \
  "$(grep -c 'Battery Low' "$NLOG")" "1"

printf '80' >"$LEVEL"                      # hypridle restores on activity
run_at 14
check "the next crossing after that restore records the real brightness" \
  "$(cat "$BF" 2>/dev/null)" "80"
check "and dims" "$(level)" "5"

run_at 40 charging
check "so the charger puts the screen back rather than leaving it dark" \
  "$(level)" "80"

# The same shape when the user chose 5 themselves rather than hypridle.
rm -f "$FLAG" "$BF"; : >"$NLOG"; : >"$BLOG"; printf '5' >"$LEVEL"
run_at 9
check "a screen the user set to the dim level is not recorded either" \
  "$([[ -f $BF ]] && cat "$BF" || echo none)" "none"

# The script must not use the save slot hypridle uses for its idle dim, or the
# two overwrite each other.
# Comments stripped before counting. The script explains in a comment why it
# keeps its own record rather than using brightnessctl -s and -r, and an
# unanchored grep counted that explanation as a call.
script_code() { sed 's/#.*//' "$1"; }
check "the monitor keeps its own record rather than brightnessctl -s" \
  "$(script_code "$BIN/battery-monitor.sh" | grep -c 'brightnessctl -s')" "0"
check "and does not restore with -r either" \
  "$(script_code "$BIN/battery-monitor.sh" | grep -c 'brightnessctl -r')" "0"
check "and stripping comments leaves its real calls behind" \
  "$(script_code "$BIN/battery-monitor.sh" | grep -c 'brightnessctl set')" "2"

# The timer fires every 30 seconds, so the bar runs the monitor at the moment
# the charger goes in or out. Otherwise the restore can take half a minute and
# looks like it did not happen.
check "the bar runs the monitor when the charger state changes" \
  "$(grep -c 'Quickshell.execDetached(\["systemctl", "--user", "start", "--no-block", "battery-monitor.service"\])' "$REPO/default/quickshell/shell.qml")" "1"
check "from one place, not once per monitor" \
  "$(grep -rc 'battery-monitor.service' "$REPO/default/quickshell" --include='*.qml' | grep -vc ':0$')" "1"
check "while hypridle still uses that slot for idle" \
  "$(grep -c 'brightnessctl -s' "$REPO/default/hypr/hypridle/20-brightness.conf")" "1"

# The premise of the checks above: hypridle really does dim to the same number
# the battery monitor uses. If it ever dims to something else, those checks stop
# describing a collision and this one says so.
idle_level=$(grep -oE 'brightnessctl -s set [0-9]+' \
  "$REPO/default/hypr/hypridle/20-brightness.conf" | grep -oE '[0-9]+$')
monitor_level=$(sed 's/#.*//' "$BIN/battery-monitor.sh" |
  grep -oE '^LOW_BATTERY_BRIGHTNESS=[0-9]+' | cut -d= -f2)
check "and dims to the same level the battery monitor does, which is why they collide" \
  "$idle_level" "$monitor_level"
check "and that level was really read out of both files" \
  "$([[ -n $idle_level && -n $monitor_level ]] && echo yes || echo no)" "yes"

# --- two batteries -----------------------------------------------------------
#
# UPower lists each battery, and combines them in its display device. The stub
# answers per path as the real tool does: one path per call, and an empty
# device with no state for a path it does not know.
two_batteries() {  # combined-percent state [kind]
  cat >"$STUB/upower" <<STUBEOF
#!/bin/bash
devices=/org/freedesktop/UPower/devices
device() {
  printf '  power supply:         yes\n  %s\n    present:             yes\n' "\$1"
  printf '    state:               %s\n    percentage:          %s%%\n' "\$2" "\$3"
}
case "\$1 \${2:-}" in
  "-e ") printf '%s\n' "\$devices/battery_BAT0" "\$devices/battery_BAT1" "\$devices/DisplayDevice" ;;
  "-i \$devices/battery_BAT0") device battery "$2" 4 ;;
  "-i \$devices/battery_BAT1") device battery "$2" 90 ;;
  "-i \$devices/DisplayDevice") device "${3:-battery}" "$2" "$1" ;;
  *) printf '  native-path:          (null)\n  unknown\n    percentage:          0%% (should be ignored)\n' ;;
esac
STUBEOF
  chmod +x "$STUB/upower"
  LEVEL_FILE="$LEVEL" HYPRSIMPLE_BRIGHTNESS_FILE="$BF" \
    HYPRSIMPLE_BATTERY_FLAG="$FLAG" HYPRSIMPLE_PROFILE_FILE="$PF" \
    NOTIFY_LOG="$NLOG" BRIGHT_LOG="$BLOG" PATH="$STUB:$PATH" \
    bash "$BIN/battery-monitor.sh" >/dev/null 2>&1
}
fresh_battery() {
  rm -f "$FLAG" "$BF" "$PF"; : >"$NLOG"; : >"$BLOG"
  printf '80' >"$LEVEL"; printf 'balanced\n' >"$PROFILE"
}

fresh_battery
two_batteries 47 discharging
check "one empty battery of two is no low battery" "$(level)" "80"
check "and nothing is said about it" "$(wc -l <"$NLOG" | tr -d ' ')" "0"

two_batteries 9 discharging
check "two batteries low together dim the screen" "$(level)" "5"
check "and switch to power saver" "$(cat "$PROFILE")" "power-saver"
check "and the warning carries the combined charge" "$(grep -c 'Battery at 9%' "$NLOG")" "1"

two_batteries 12 charging
check "charging two batteries puts the brightness back" "$(level)" "80"
check "and the power profile" "$(cat "$PROFILE")" "balanced"

# On a desktop UPower builds the display device from a UPS.
fresh_battery
two_batteries 9 discharging ups
check "a UPS is not a laptop battery" "$(level)/$(wc -l <"$NLOG" | tr -d ' ')" "80/0"

# Restore the plain stubs for anything after this point.
cat >"$STUB/brightnessctl" <<'STUBEOF'
#!/bin/bash
printf '%s\n' "$*" >>"${BRIGHT_LOG:?}"
STUBEOF
chmod +x "$STUB/brightnessctl"
rm -f "$FLAG" "$BF"

# --- the monitor waits for a session to notify -------------------------------
#
# battery-monitor.timer was WantedBy=timers.target, so it started with the user
# manager, before any compositor. The service said
# After=graphical-session.target, which is ordering only and does nothing when
# that target is not part of the same job.
#
# Measured on a login: "Starting Battery Monitor Service..." at 11:54:23 and
# "uwsm: Selected compositor ID" in the same second, after it. With a low
# battery that means this script dims the panel to 5% at the greeter, and its
# notify-send activates dunst over D-Bus into a session with no Wayland
# display, where dunst aborts on "Couldn't initialize X11 output", is retried
# five times and burns its start limit. The notification is lost and
# dunst.service is left failed, which #106 made visible.

UNITS="$REPO/.config/systemd/user"
TIMER="$UNITS/battery-monitor.timer"
SERVICE="$UNITS/battery-monitor.service"

# Comments stripped before counting. The new timer explains in a comment what
# it used to say, and an unanchored grep counts that explanation as the
# setting, which is how this check first passed the wrong way round.
unit_code() { sed 's/^[[:space:]]*#.*//' "$1"; }

check "the timer is wanted by the graphical session" \
  "$(unit_code "$TIMER" | grep -c '^WantedBy=graphical-session.target$')" "1"
check "and not by timers.target, which starts with the user manager" \
  "$(unit_code "$TIMER" | grep -c 'WantedBy=timers.target')" "0"
check "stripping comments leaves the settings intact" \
  "$(unit_code "$TIMER" | grep -c '^Requires=')" "1"
check "and is part of the session, so it stops with it" \
  "$(grep -c '^PartOf=graphical-session.target$' "$TIMER")" "1"
check "the schedule counts from the session, not from boot" \
  "$(grep -c '^OnActiveSec=' "$TIMER")" "1"
check "so OnBootSec is gone" "$(unit_code "$TIMER" | grep -c '^OnBootSec=')" "0"
check "and Persistent with it, there being no missed run worth catching up" \
  "$(unit_code "$TIMER" | grep -c '^Persistent=')" "0"
check "the service is part of the session too" \
  "$(grep -c '^PartOf=graphical-session.target$' "$SERVICE")" "1"
check "and has no Install section inviting it to be enabled on its own" \
  "$(unit_code "$SERVICE" | grep -c '^\[Install\]')" "0"
check "the timer still requires the service, or nothing would run" \
  "$(grep -c '^Requires=battery-monitor.service$' "$TIMER")" "1"

# systemd's own verdict, where it is available.
if ! command -v systemd-analyze >/dev/null 2>&1; then
  pass "systemd-analyze is not installed here, so its verdict is skipped"
else
  complaints=$(systemd-analyze --user verify "$TIMER" 2>&1 | grep -c . || true)
  check "systemd accepts the timer with no complaint" "$complaints" "0"
fi

# install.sh must not start it during an install, where no session exists.
check "install.sh enables the timer without starting it" \
  "$(grep -c 'systemctl --user enable battery-monitor.timer$' "$REPO/install.sh")" "1"
check "and no longer uses --now, which fired it with no compositor" \
  "$(grep -c 'enable --now battery-monitor.timer' "$REPO/install.sh")" "0"

# --- and the change reaches machines that already exist ----------------------

MIGRATION="$REPO/migrations/1788702842.sh"
check "a migration carries it" "$([[ -f $MIGRATION ]] && echo yes || echo no)" "yes"

PRE="$REPO/test/fixtures/pre-session-timer"
check "it records two checksums, one per unit" \
  "$(grep -cE '^(TIMER|SERVICE)_SUM="[a-f0-9]{32}"$' "$MIGRATION")" "2"
check "and the timer fixture is the version it records" \
  "$(md5sum "$PRE/battery-monitor.timer" | cut -d' ' -f1)" \
  "$(grep -oE '^TIMER_SUM="[a-f0-9]+"' "$MIGRATION" | cut -d'"' -f2)"
check "and the service fixture likewise" \
  "$(md5sum "$PRE/battery-monitor.service" | cut -d' ' -f1)" \
  "$(grep -oE '^SERVICE_SUM="[a-f0-9]+"' "$MIGRATION" | cut -d'"' -f2)"
check "and the fixture really is the old shape, or this proves nothing" \
  "$(grep -c 'WantedBy=timers.target' "$PRE/battery-monitor.timer")" "1"

BHOME="$TMP/battery-home"
BSTUB="$TMP/battery-bin"; mkdir -p "$BSTUB"
cat >"$BSTUB/systemctl" <<'STUBEOF'
#!/bin/bash
printf 'systemctl %s\n' "$*" >>"$SYSTEMCTL_LOG"
case "$*" in
  *"is-enabled battery-monitor.timer") exit "${TIMER_ENABLED_RC:-0}" ;;
  *"is-active graphical-session.target") exit "${SESSION_RC:-0}" ;;
esac
exit 0
STUBEOF
chmod +x "$BSTUB/systemctl"

setup_units() {
  rm -rf "${TMP:?}/battery-home"; mkdir -p "$BHOME/.config/systemd/user"
  cp "$PRE/battery-monitor.timer" "$PRE/battery-monitor.service" \
    "$BHOME/.config/systemd/user/"
}
run_migration() {
  : >"$TMP/systemctl.log"
  SYSTEMCTL_LOG="$TMP/systemctl.log" HOME="$BHOME" HYPRSIMPLE_PATH="$REPO" \
    PATH="$BSTUB:/usr/bin:/bin" "$@" bash "$MIGRATION" >"$TMP/mig-out" 2>&1
}

setup_units
run_migration
check "an unedited timer is replaced" \
  "$(grep -c 'WantedBy=graphical-session.target' "$BHOME/.config/systemd/user/battery-monitor.timer")" "1"
check "and the service with it" \
  "$(grep -c 'PartOf=graphical-session.target' "$BHOME/.config/systemd/user/battery-monitor.service")" "1"
check "the enabling symlink is moved, not left under timers.target" \
  "$(grep -c 'disable battery-monitor.timer' "$TMP/systemctl.log")" "1"
check "and re-enabled afterwards" \
  "$(grep -c 'enable battery-monitor.timer' "$TMP/systemctl.log")" "1"
check "with a daemon-reload, or systemd would still hold the old unit" \
  "$(grep -c 'daemon-reload' "$TMP/systemctl.log")" "1"

# A machine that turned the timer off keeps it off.
setup_units
run_migration env TIMER_ENABLED_RC=1
check "a disabled timer is not enabled behind the user's back" \
  "$(grep -c 'enable battery-monitor.timer' "$TMP/systemctl.log")" "0"
check "but the units are still corrected" \
  "$(grep -c 'WantedBy=graphical-session.target' "$BHOME/.config/systemd/user/battery-monitor.timer")" "1"

# An edited unit is left alone and named.
setup_units
printf '[Unit]\nDescription=mine\n' >"$BHOME/.config/systemd/user/battery-monitor.timer"
run_migration
check "an edited unit is left as it is" \
  "$(grep -c 'Description=mine' "$BHOME/.config/systemd/user/battery-monitor.timer")" "1"
check "and named, so the user knows theirs still runs early" \
  "$(grep -c 'battery-monitor.timer' "$TMP/mig-out")" "1"

# --- the whole-screen clipboard mode -------------------------------------------
#
# The docs once listed a key as copying a region to the clipboard while it ran
# this mode, which grabs the whole monitor. The key is gone, but the mode is
# pinned to the output so it cannot quietly start taking a region instead.
check "the clipboard mode captures the whole output, not a region" \
  "$(sed -n '/^clipboard)/,/;;/p' "$BIN/screenshot.sh" | grep -c -- '-m output')" "1"

if (( failures > 0 )); then
  printf '\n%d check(s) failed\n' "$failures" >&2
  exit 1
fi
printf '\nall checks passed\n'
