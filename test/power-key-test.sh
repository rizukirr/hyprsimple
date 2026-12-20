#!/bin/bash
# The power key opens the power menu only if logind leaves the key alone, so
# power-key.sh takes an inhibitor lock on it. A machine that already says what
# the key does, in logind's config or through another program, keeps that.
#
# systemd-inhibit, systemd-analyze and uwsm are stubs here, so no lock is ever
# taken on the machine running this and its own logind config is never read.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$REPO/.local/bin/power-key.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP:?}"' EXIT

failures=0
pass() { printf 'ok - %s\n' "$1"; }
check() {
  if [[ $2 == "$3" ]]; then pass "$1"
  else printf 'not ok - %s (want %s, got %s)\n' "$1" "$3" "$2" >&2; failures=$((failures + 1)); fi
}

STUB="$TMP/bin"; mkdir -p "$STUB" "$TMP/run"
export CALL_LOG="$TMP/calls" LOGIND="$TMP/logind" LOCKS="$TMP/locks"

cat >"$STUB/systemd-analyze" <<'STUBEOF'
#!/bin/bash
[[ $* == "cat-config systemd/logind.conf" ]] || exit 1
cat "$LOGIND"
STUBEOF
cat >"$STUB/systemd-inhibit" <<'STUBEOF'
#!/bin/bash
if [[ $* == "--list --json=short" ]]; then cat "$LOCKS"; exit; fi
printf '%s\n' "$*" >>"$CALL_LOG"
STUBEOF
cat >"$STUB/uwsm" <<'STUBEOF'
#!/bin/bash
[[ $1 == app && $2 == -- ]] || exit 1
shift 2
exec "$@"
STUBEOF
chmod +x "$STUB"/*

rc=0
run() {
  : >"$CALL_LOG"
  XDG_RUNTIME_DIR="$TMP/run" HOME="$TMP" PATH="$STUB:/usr/bin:/bin" \
    bash "$SCRIPT" "$@" >/dev/null 2>&1
  rc=$?
}

# ---- hold ----------------------------------------------------------------

printf '[Login]\n#HandlePowerKey=poweroff\n#HandlePowerKeyLongPress=ignore\nHandleLidSwitch=ignore\n' >"$LOGIND"
run hold
check "with the key not configured one lock is taken" "$(wc -l <"$CALL_LOG")" "1"
check "on the power key and nothing else" \
  "$(grep -oE -- '--what=[^ ]*' "$CALL_LOG")" "--what=handle-power-key"
check "that blocks" "$(grep -c -- '--mode=block ' "$CALL_LOG")" "1"
check "for as long as the session lasts" "$(grep -c ' sleep infinity$' "$CALL_LOG")" "1"

for setting in 'HandlePowerKey=ignore' 'HandlePowerKey=poweroff' ' HandlePowerKey = suspend' \
  'HandlePowerKeyLongPress=poweroff'; do
  printf '[Login]\n#HandlePowerKey=poweroff\n\n# /etc/systemd/logind.conf.d/key.conf\n[Login]\n%s\n' "$setting" >"$LOGIND"
  run hold
  check "a machine with '$setting' is left alone" "$(wc -l <"$CALL_LOG") $rc" "0 0"
done

rm -f "$LOGIND"
run hold
check "nothing is taken when logind's config cannot be read" "$(wc -l <"$CALL_LOG")" "0"

printf '[Login]\n' >"$LOGIND"
exec 9>"$TMP/run/hyprsimple-power-key.lock"
flock -n 9
run hold
check "a second hold while one runs takes nothing and succeeds" "$(wc -l <"$CALL_LOG") $rc" "0 0"
exec 9>&-
run hold
check "and the key is taken again once that one is gone" "$(wc -l <"$CALL_LOG")" "1"

# ---- held ----------------------------------------------------------------

lock() { printf '{"who":"%s","uid":1000,"what":"%s","mode":"block"}' "$1" "$2"; }
held() { printf '%s' "$2" >"$LOCKS"; run held; check "$1" "$rc" "$3"; }

held "held while hyprsimple has the key" \
  "[$(lock UPower sleep),$(lock hyprsimple handle-power-key)]" 0
held "not held when nobody has it" "[$(lock UPower sleep)]" 1
held "not held when only another program has it" "[$(lock other handle-power-key)]" 1
held "not held when another program has it as well" \
  "[$(lock hyprsimple handle-power-key),$(lock other sleep:handle-power-key:handle-lid-switch)]" 1
held "not held with no locks at all" "[]" 1
check "and a check that gets no answer is not a yes" \
  "$(: >"$LOCKS"; run held; (( rc != 0 )) && echo no || echo yes)" "no"

if (( failures > 0 )); then
  printf '\n%s check(s) failed\n' "$failures" >&2
  exit 1
fi
printf '\nall checks passed\n'
