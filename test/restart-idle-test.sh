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
printf '#!/bin/bash\n[[ $* == *hypridle* && -e $RUNNING ]] && echo 4242\n' >"$STUB/pgrep"
printf '#!/bin/bash\necho "    100"\n' >"$STUB/ps"
printf '#!/bin/bash\necho "pkill $*" >>"$LOG"\nrm -f "$RUNNING"\n' >"$STUB/pkill"
printf '#!/bin/bash\necho "uwsm $*" >>"$LOG"\n[[ -n ${BROKEN:-} ]] || : >"$RUNNING"\n' >"$STUB/uwsm"
printf '#!/bin/bash\necho "notify $*" >>"$LOG"\n' >"$STUB/notify-send"
# For the update at the end. Nothing here may reach the bar, the compositor or
# the package manager of the machine running this.
for tool in qs hyprctl sudo pacman busctl; do
  printf '#!/bin/bash\nexit 0\n' >"$STUB/$tool"
done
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

# ---- the update that brings the script ----------------------------------------
#
# 0.6.1 first shipped with the call in the updater alone, and restarted nothing
# on the update that brought it: a running update finishes on the copy it
# started with. So this updates with an updater that does not know the script.
WORK="$TMP/work"
INSTALL="$TMP/checkout"
FAKE_HOME="$TMP/home"
mkdir -p "$WORK/.local/bin" "$WORK/migrations" "$WORK/default/hypr" "$FAKE_HOME/.local/bin"
git init -q -b main "$WORK"
git -C "$WORK" config user.email test@example.com
git -C "$WORK" config user.name test
echo 0.6.0 >"$WORK/version"
grep -v 'hyprsimple-restart-idle.sh' "$REPO/.local/bin/hyprsimple-update.sh" >"$WORK/.local/bin/hyprsimple-update.sh"
cp "$REPO/.local/bin/hyprsimple-migrate.sh" "$WORK/.local/bin/"
git -C "$WORK" add -A && git -C "$WORK" commit -qm old
git clone -q "file://$WORK" "$INSTALL"
[[ -e $INSTALL/.git ]] || { printf 'not ok - fixture clone produced nothing\n' >&2; exit 1; }
cp "$INSTALL/.local/bin"/*.sh "$FAKE_HOME/.local/bin/"

migration=$(grep -l 'hyprsimple-restart-idle.sh' "$REPO/migrations"/*.sh)
check "one migration restarts hypridle" "$(grep -c . <<<"$migration")" 1
echo 0.6.1 >"$WORK/version"
cp "$migration" "$WORK/migrations/"
cp "$REPO/.local/bin"/hyprsimple-{update,restart-idle}.sh "$WORK/.local/bin/"
cp -r "$REPO/default/hypr/hypridle" "$WORK/default/hypr/"
git -C "$WORK" add -A && git -C "$WORK" commit -qm new

update() {
  : >"$LOG"
  env HOME="$FAKE_HOME" HYPRSIMPLE_PATH="$INSTALL" WAYLAND_DISPLAY=fake HYPRSIMPLE_IDLE_START_WAIT=0.3 \
    HYPRSIMPLE_UPDATE_MIN_FREE_GB=0 HYPRSIMPLE_SNAPPER="$TMP/no-snapper" PATH="$STUB:/usr/bin:/bin" \
    bash "$FAKE_HOME/.local/bin/hyprsimple-update.sh" >"$TMP/out" 2>&1 </dev/null
  printf '%s' "$?" >"$TMP/rc"
}
: >"$RUNNING"
update
check "the update that brings the script exits 0" "$(cat "$TMP/rc")" 0
check "and moves to the new version" "$(cat "$INSTALL/version")" 0.6.1
check "and restarts hypridle once" "$(calls)" "$RESTARTED"

if ((failures > 0)); then
  printf '\n%s check(s) failed\n' "$failures" >&2
  exit 1
fi
printf '\nall checks passed\n'
