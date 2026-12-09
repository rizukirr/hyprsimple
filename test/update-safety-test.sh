#!/bin/bash
# Checks the guards around hyprsimple-update.sh: one run at a time, a lock no
# child keeps, a free-space floor, a snapper snapshot only when one is due, and
# the reboot notice. The real script runs against a throwaway file:// origin
# with HOME redirected and sudo, snapper, pgrep and hyprctl stubbed.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UPDATE="$REPO/.local/bin/hyprsimple-update.sh"
TMP="$(mktemp -d)"
SLEEPER_PID=""
# Starts with rm -rf on purpose: suite-hygiene-test.sh looks for that trap.
trap 'rm -rf "${TMP:?}"; [[ -n $SLEEPER_PID ]] && kill "$SLEEPER_PID" 2>/dev/null' EXIT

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
mkdir -p "$STUB"
# pgrep answers only for Hyprland, and only when the case sets HYPR_PID.
cat >"$STUB/pgrep" <<'EOF'
#!/bin/bash
[[ -n ${HYPR_PID:-} && $* == *Hyprland* ]] && { echo "$HYPR_PID"; exit 0; }
exit 1
EOF
printf '#!/bin/bash\nexit 0\n' >"$STUB/hyprctl"
printf '#!/bin/bash\nexit 0\n' >"$STUB/qs"
printf '#!/bin/bash\n"$@"\n' >"$STUB/sudo"
cat >"$STUB/snapper" <<'EOF'
#!/bin/bash
echo "$*" >>"$SNAPPER_LOG"
case "$*" in
  *list-configs*) echo "config,subvolume"; [[ ${SNAPPER_ROOT:-yes} == yes ]] && echo "root,/" ;;
  *create*) exit "${SNAPPER_CREATE_RC:-0}" ;;
esac
exit 0
EOF
chmod +x "$STUB"/*

FAKE_HOME="$TMP/home"
must_be_fixture "$FAKE_HOME"
mkdir -p "$FAKE_HOME/.local/bin" "$FAKE_HOME/.local/state/hyprsimple"
printf '#!/bin/bash\nexit 0\n' >"$FAKE_HOME/.local/bin/hyprsimple-migrate.sh"
chmod +x "$FAKE_HOME/.local/bin/hyprsimple-migrate.sh"

MODULES="$TMP/modules"
mkdir -p "$MODULES/$(uname -r)"
touch "$MODULES/$(uname -r)/modules.builtin"
PROC="$TMP/proc"
mkdir -p "$PROC/4242"
ln -s "/usr/bin/Hyprland (deleted)" "$PROC/4242/exe"

ORIGIN="$TMP/origin.git"
WORK="$TMP/work"
INSTALL="$TMP/install"
git init -q --bare "$ORIGIN"
git -C "$ORIGIN" symbolic-ref HEAD refs/heads/main
git clone -q "$ORIGIN" "$WORK" 2>/dev/null
git -C "$WORK" config user.email test@example.com
git -C "$WORK" config user.name test
n=0
new_commit() {
  n=$((n + 1))
  printf '0.0.%s\n' "$n" >"$WORK/version"
  git -C "$WORK" add version
  git -C "$WORK" commit -qm "version $n"
  git -C "$WORK" push -q origin main
}
new_commit
git clone -q "file://$ORIGIN" "$INSTALL"
[[ -e $INSTALL/.git ]] || { printf 'not ok - fixture clone produced nothing\n' >&2; exit 1; }

SNAPPER_LOG="$TMP/snapper.log"
run_update() {
  : >"$SNAPPER_LOG"
  HOME="$FAKE_HOME" HYPRSIMPLE_PATH="$INSTALL" PATH="$STUB:$PATH" \
    HYPRSIMPLE_UPDATE_MIN_FREE_GB="${MIN_GB:-0}" HYPRSIMPLE_SNAPPER="${SNAPPER_BIN:-$STUB/snapper}" \
    HYPRSIMPLE_KERNEL_MODULES_PATH="$MODULES" HYPRSIMPLE_PROC="$PROC" SNAPPER_LOG="$SNAPPER_LOG" \
    bash "$UPDATE" >"$TMP/out" 2>&1
  printf '%s' "$?" >"$TMP/rc"
}
rc() { cat "$TMP/rc"; }
said() { grep -c -- "$1" "$TMP/out"; }
creates() { grep -c 'create' "$SNAPPER_LOG"; }

# --- a plain update works under the lock --------------------------------------
new_commit
run_update
check "an update exits 0" "$(rc)" 0
check "and moves to the new commit" "$(cat "$INSTALL/version")" "0.0.2"

# --- a second update while one runs -----------------------------------------
new_commit
exec 8>"$FAKE_HOME/.local/state/hyprsimple/update.lock"
flock -n 8 || { printf 'not ok - the test could not take the lock itself\n' >&2; exit 1; }
run_update
exec 8>&-
check "an update while another holds the lock fails" "$([[ $(rc) != 0 ]] && echo failed || echo ran)" failed
check "and says another update is running" "$(said 'Another hyprsimple-update is already running')" 1
check "and does not pull" "$(cat "$INSTALL/version")" "0.0.2"

# --- a program started during the update does not keep the lock ------------
cat >"$FAKE_HOME/.local/bin/hyprsimple-migrate.sh" <<EOF
#!/bin/bash
setsid sleep 30 >/dev/null 2>&1 </dev/null &
echo \$! >"$TMP/sleeper.pid"
exit 0
EOF
run_update
SLEEPER_PID=$(cat "$TMP/sleeper.pid" 2>/dev/null)
check "the update that started a background program exits 0" "$(rc)" 0
printf '#!/bin/bash\nexit 0\n' >"$FAKE_HOME/.local/bin/hyprsimple-migrate.sh"
check "the background program is still running" "$(kill -0 "$SLEEPER_PID" 2>/dev/null && echo yes || echo no)" yes
run_update
check "the next update runs while it does" "$(rc)" 0
kill "$SLEEPER_PID" 2>/dev/null
SLEEPER_PID=""

# --- not enough free space --------------------------------------------------
new_commit
MIN_GB=100000000 run_update
check "an update on a full disk fails" "$([[ $(rc) != 0 ]] && echo failed || echo ran)" failed
check "and says how much is free" "$(said 'free on /')" 1
check "and stops before the pull" "$(cat "$INSTALL/version")" "0.0.3"

# --- snapshots --------------------------------------------------------------
run_update
check "a pull that moved HEAD exits 0" "$(rc)" 0
check "takes one snapshot" "$(creates)" 1
check "described with both commits" "$(grep -cE 'create .*hyprsimple-update [0-9a-f]{7} to [0-9a-f]{7}' "$SNAPPER_LOG")" 1

run_update
check "an update that moved nothing takes no snapshot" "$(creates)" 0

new_commit
SNAPPER_ROOT=no run_update
check "no root config: no snapshot" "$(creates)" 0
check "and says so" "$(said 'no root config')" 1

new_commit
SNAPPER_BIN="$TMP/no-such-snapper" run_update
check "no snapper: exits 0" "$(rc)" 0
check "no snapper: nothing runs" "$(wc -l <"$SNAPPER_LOG")" 0

new_commit
SNAPPER_CREATE_RC=1 run_update
check "a failed snapshot does not stop the update" "$(rc)" 0
check "and is reported" "$(said 'The snapshot failed')" 1

# --- reboot notice ------------------------------------------------------------
run_update
check "nothing owed: no reboot notice" "$(said 'Reboot when you can')" 0

rm "$MODULES/$(uname -r)/modules.builtin"
run_update
check "a removed kernel: reboot notice" "$(said 'Reboot when you can: the running kernel')" 1
touch "$MODULES/$(uname -r)/modules.builtin"

HYPR_PID=4242 run_update
check "a replaced Hyprland: reboot notice" "$(said 'Reboot when you can: Hyprland')" 1

if ((failures > 0)); then
  printf '\n%s check(s) failed\n' "$failures" >&2
  exit 1
fi
printf '\nall checks passed\n'
