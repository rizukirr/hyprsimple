#!/bin/bash
# Runs hyprsimple-restart-idle.sh with every process command stubbed. Nothing
# here sees or touches the machine's own hypridle.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$REPO/.local/bin/hyprsimple-restart-idle.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP:?}"' EXIT

failures=0
pass() { printf 'ok - %s\n' "$1"; }
check() {
  if [[ $2 == "$3" ]]; then pass "$1"
  else printf 'not ok - %s (want %s, got %s)\n' "$1" "$3" "$2" >&2; failures=$((failures + 1)); fi
}

STUB="$TMP/stub"
CONF="$TMP/install/default/hypr/hypridle"
mkdir -p "$STUB" "$CONF"
export LOG="$TMP/log" RUNNING="$TMP/running"

# hypridle runs while $RUNNING exists, and started 100 seconds ago.
printf '#!/bin/bash\n[[ -e $RUNNING ]] && echo 4242\n' >"$STUB/pgrep"
printf '#!/bin/bash\necho "    100"\n' >"$STUB/ps"
printf '#!/bin/bash\necho "pkill $*" >>"$LOG"\nrm -f "$RUNNING"\n' >"$STUB/pkill"
printf '#!/bin/bash\necho "uwsm $*" >>"$LOG"\n[[ -n ${BROKEN:-} ]] || : >"$RUNNING"\n' >"$STUB/uwsm"
printf '#!/bin/bash\necho "notify $*" >>"$LOG"\n' >"$STUB/notify-send"
# Reads the updater's source and never runs it, so this is only a safeguard.
printf '#!/bin/bash\nexit 0\n' >"$STUB/qs"
chmod +x "$STUB"/*

# run <running|stopped> <age of the config in seconds> [VAR=value ...]
run() {
  : >"$LOG"
  rm -f "$RUNNING"
  [[ $1 == running ]] && : >"$RUNNING"
  touch -d "$2 seconds ago" "$CONF/40-dpms.conf"
  env WAYLAND_DISPLAY=fake HYPRSIMPLE_PATH="$TMP/install" HYPRSIMPLE_IDLE_START_WAIT=0.3 \
    PATH="$STUB:/usr/bin:/bin" "${@:3}" bash "$SCRIPT" >"$TMP/out" 2>&1
  printf '%s' "$?" >"$TMP/rc"
}
calls() { tr '\n' ';' <"$LOG"; }
RESTARTED='pkill -x hypridle;uwsm app -- hypridle;'

run running 10
check "a config newer than hypridle restarts it" "$(calls)" "$RESTARTED"
check "and exits 0" "$(cat "$TMP/rc")" 0
check "and leaves it running" "$([[ -e $RUNNING ]] && echo yes || echo no)" yes

run running 500
check "a config older than hypridle leaves it alone" "$(calls)" ""

run stopped 10
check "a hypridle the user stopped stays stopped" "$(calls)" ""
check "which is not a failure" "$(cat "$TMP/rc")" 0

run running 10 WAYLAND_DISPLAY=
check "with no display the running one is kept" "$(calls)" ""
check "and the user is told to log in again" "$(grep -c 'Log out and back in' "$TMP/out")" 1

run running 10 BROKEN=1
check "a hypridle that does not come back is a failure" "$(cat "$TMP/rc")" 1
check "and is announced" "$(grep -c '^notify -u critical' "$LOG")" 1

check "the updater calls it" \
  "$(grep -c '^"$HOME/.local/bin/hyprsimple-restart-idle.sh" || true$' "$REPO/.local/bin/hyprsimple-update.sh")" 1

if ((failures > 0)); then
  printf '\n%s check(s) failed\n' "$failures" >&2
  exit 1
fi
printf '\nall checks passed\n'
