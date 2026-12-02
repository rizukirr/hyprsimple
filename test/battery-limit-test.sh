#!/bin/bash
# Checks toggle-battery-limit.sh against a stub busctl that keeps UPower's
# properties in files, the re-arm in battery-monitor.sh after a one-time full
# charge, and the System panel's wiring. Throwaway homes only.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$REPO/.local/bin"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP:?}"' EXIT

must_be_fixture() {
  if [[ -z ${1:-} || $1 != "$TMP"/* ]]; then
    printf 'not ok - refusing to operate outside the fixture: %s\n' "${1:-<empty>}" >&2
    exit 1
  fi
}

failures=0
pass() { printf 'ok - %s\n' "$1"; }
fail() { printf 'not ok - %s\n' "$1" >&2; failures=$((failures + 1)); }
check() {
  if [[ $2 == "$3" ]]; then pass "$1"
  else printf 'not ok - %s (want %s, got %s)\n' "$1" "$3" "$2" >&2; failures=$((failures + 1)); fi
}
for helper in pass fail check; do
  declare -F "$helper" >/dev/null || { printf 'not ok - helper %s missing\n' "$helper" >&2; exit 1; }
done

STUB="$TMP/stub"
BUS="$TMP/bus"
mkdir -p "$STUB" "$BUS"
cat >"$STUB/busctl" <<'EOF'
#!/bin/bash
while [[ ${1-} == --* ]]; do shift; done
cmd=$1
shift
case $cmd in
  tree) cat "$BUS/paths" ;;
  get-property)
    file="$BUS/${2##*/}.$4"
    [[ -f $file ]] || exit 1
    cat "$file"
    ;;
  call)
    [[ -f $BUS/ignore ]] && exit 0
    printf 'b %s\n' "$6" >"$BUS/${2##*/}.ChargeThresholdEnabled"
    ;;
esac
EOF
chmod +x "$STUB/busctl"

home="$TMP/home"
must_be_fixture "$home"
mkdir -p "$home"
ONCE="$home/.local/state/hyprsimple/battery-limit-once"

limit() {
  HOME="$home" XDG_STATE_HOME="" BUS="$BUS" PATH="$STUB:$PATH" \
    bash "$BIN/toggle-battery-limit.sh" "$@" >"$TMP/out" 2>"$TMP/err"
  printf '%s' "$?" >"$TMP/rc"
}
rc() { cat "$TMP/rc"; }
out() { cat "$TMP/out"; }
battery() {  # supported enabled
  echo /org/freedesktop/UPower/devices/battery_BAT0 >"$BUS/paths"
  printf 'b %s\n' "$1" >"$BUS/battery_BAT0.ChargeThresholdSupported"
  printf 'b %s\n' "$2" >"$BUS/battery_BAT0.ChargeThresholdEnabled"
  rm -f "$BUS/ignore"
}

# --- unsupported ---------------------------------------------------------------
battery false false
limit status
check "a battery without support: status is unsupported" "$(out)" "unsupported"
limit on
check "and on fails" "$([[ $(rc) != 0 ]] && echo failed || echo ran)" failed
check "and says it is not supported" "$(grep -c 'not supported on this machine' "$TMP/err")" "1"

: >"$BUS/paths"
limit status
check "no battery at all: status is unsupported" "$(out)" "unsupported"

# --- supported -------------------------------------------------------------------
battery true false
limit status
check "supported and off: status is off" "$(out)" "off"
limit on
check "on exits 0" "$(rc)" 0
check "on sets the threshold" "$(cat "$BUS/battery_BAT0.ChargeThresholdEnabled")" "b true"
limit status
check "status is on" "$(out)" "on"
limit off
check "off exits 0" "$(rc)" 0
limit status
check "status is off again" "$(out)" "off"
limit once
check "once exits 0" "$(rc)" 0
check "once leaves the limit off" "$(cat "$BUS/battery_BAT0.ChargeThresholdEnabled")" "b false"
check "once writes its file" "$([[ -f $ONCE ]] && echo yes || echo no)" yes
limit status
check "status is once" "$(out)" "once"
limit on
check "on removes the once file" "$([[ -f $ONCE ]] && echo yes || echo no)" no

battery true false
touch "$BUS/ignore"
limit on
check "a call UPower does not apply fails" "$([[ $(rc) != 0 ]] && echo failed || echo ran)" failed
check "and names the battery" "$(grep -c 'BAT0' "$TMP/err")" "1"

limit sideways
check "an unknown argument exits 2" "$(rc)" 2

# --- battery-monitor.sh turns the limit back on -------------------------------
mon="$TMP/mon"
must_be_fixture "$mon"
mkdir -p "$mon/.local/bin" "$mon/.local/state/hyprsimple"
printf '#!/bin/bash\necho "$*" >>"%s/limit-calls"\n' "$TMP" >"$mon/.local/bin/toggle-battery-limit.sh"
chmod +x "$mon/.local/bin/toggle-battery-limit.sh"
cat >"$STUB/upower" <<'EOF'
#!/bin/bash
case $1 in
  -e) echo /org/freedesktop/UPower/devices/battery_BAT0 ;;
  -i) printf '  state:               %s\n  percentage:          %s%%\n' "$UP_STATE" "$UP_PCT" ;;
esac
EOF
printf '#!/bin/bash\nexit 0\n' >"$STUB/brightnessctl"
printf '#!/bin/bash\nexit 0\n' >"$STUB/powerprofilesctl"
printf '#!/bin/bash\nexit 0\n' >"$STUB/notify-send"
chmod +x "$STUB"/*

monitor() {  # state percent
  : >"$TMP/limit-calls"
  HOME="$mon" XDG_STATE_HOME="" UP_STATE="$1" UP_PCT="$2" PATH="$STUB:$PATH" \
    HYPRSIMPLE_BATTERY_FLAG="$TMP/flag" HYPRSIMPLE_BRIGHTNESS_FILE="$TMP/bright" HYPRSIMPLE_PROFILE_FILE="$TMP/profile" \
    bash "$BIN/battery-monitor.sh" >/dev/null 2>&1
  tr '\n' ' ' <"$TMP/limit-calls"
}

touch "$mon/.local/state/hyprsimple/battery-limit-once"
check "once, unplugged: the limit goes back on" "$(monitor discharging 50)" "on "
check "once, full: the limit goes back on" "$(monitor fully-charged 100)" "on "
check "once, charging at 100%: the limit goes back on" "$(monitor charging 100)" "on "
check "once, still charging: left alone" "$(monitor charging 60)" ""
rm "$mon/.local/state/hyprsimple/battery-limit-once"
check "no once file: never touched" "$(monitor fully-charged 100)" ""

# --- the System panel ------------------------------------------------------------
PANEL="$REPO/default/quickshell/panels/SystemPanel.qml"
check "the panel reads the status" "$(grep -c 'toggle-battery-limit.sh", "status"' "$PANEL")" "1"
check "the panel has the selector" "$(grep -c 'text: "Charge limit"' "$PANEL")" "1"
check "the script is executable" "$([[ -x $BIN/toggle-battery-limit.sh ]] && echo yes || echo no)" yes

if ((failures > 0)); then
  printf '\n%s check(s) failed\n' "$failures" >&2
  exit 1
fi
printf '\nall checks passed\n'
