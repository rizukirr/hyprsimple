#!/bin/bash
# Runs hyprsimple-lock.sh with stub qs, hyprlock and pgrep, so nothing locks.
# Checks that a working lock screen keeps hyprlock out, that one which never
# locks hands over to hyprlock, that a running lock screen is left alone, and
# that preview mode never locks or falls back.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$REPO/.local/bin/hyprsimple-lock.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

failures=0
pass() { printf 'ok - %s\n' "$1"; }
fail() { printf 'not ok - %s\n' "$1" >&2; failures=$((failures + 1)); }
check() {
  if [[ $2 == "$3" ]]; then pass "$1"
  else printf 'not ok - %s (want %s, got %s)\n' "$1" "$3" "$2" >&2; failures=$((failures + 1)); fi
}

mkdir -p "$TMP/stub" "$TMP/run" "$TMP/home"
export HOME="$TMP/home" XDG_RUNTIME_DIR="$TMP/run" HYPRSIMPLE_PATH="$TMP/install"
export PATH="$TMP/stub:$PATH"
LOG="$TMP/calls"
MARKER="$TMP/run/hyprsimple-lock.locked"

# qs writes the marker when QS_LOCKS is 1, as a lock screen that locked does.
cat >"$TMP/stub/qs" <<STUB
#!/bin/bash
printf 'qs preview=%s %s\n' "\${HYPRSIMPLE_LOCK_PREVIEW:-0}" "\$*" >>"$LOG"
[[ \${QS_LOCKS:-0} == 1 ]] && touch "$MARKER"
exit 0
STUB
printf '#!/bin/bash\necho hyprlock >>"%s"\n' "$LOG" >"$TMP/stub/hyprlock"
# pgrep finds a lock screen only when RUNNING names one.
cat >"$TMP/stub/pgrep" <<STUB
#!/bin/bash
[[ -n \${RUNNING:-} && "\$*" == *"\$RUNNING"* ]]
STUB
chmod +x "$TMP/stub/qs" "$TMP/stub/hyprlock" "$TMP/stub/pgrep"

run() { : >"$LOG"; rm -f "$MARKER"; env "$@" bash "$SCRIPT" "${EXTRA_ARG[@]}" >/dev/null 2>&1; sleep 0.2; }
count() { grep -c "$1" "$LOG"; }

EXTRA_ARG=()
run QS_LOCKS=1
check "a lock screen that locks starts qs once" "$(count '^qs preview=0')" "1"
check "a lock screen that locks keeps hyprlock out" "$(count '^hyprlock')" "0"

run QS_LOCKS=0
check "a lock screen that never locks still started qs" "$(count '^qs preview=0')" "1"
check "a lock screen that never locks hands over to hyprlock" "$(count '^hyprlock')" "1"

run RUNNING=lock.qml
check "a running lock screen starts no second qs" "$(count '^qs')" "0"
check "a running lock screen starts no hyprlock" "$(count '^hyprlock')" "0"

run RUNNING=hyprlock
check "a running hyprlock starts no qs" "$(count '^qs')" "0"

EXTRA_ARG=(--preview)
run QS_LOCKS=0
check "preview starts qs in preview mode" "$(count '^qs preview=1')" "1"
check "preview never falls back to hyprlock" "$(count '^hyprlock')" "0"

# Only hyprsimple-lock.sh may start hyprlock, or the fallback and the guard
# against a second lock screen are bypassed.
direct=$(grep -rnE '"hyprlock"|exec_cmd\("hyprlock|\|\| *hyprlock|lock_cmd *=.*hyprlock|^[[:space:]]*hyprlock([[:space:]]|$)' \
  "$REPO/default" "$REPO/.local/bin" | grep -v '/hyprsimple-lock.sh:')
if [[ -z $direct ]]; then pass "nothing but hyprsimple-lock.sh starts hyprlock"
else fail "these start hyprlock directly:"; printf '%s\n' "$direct" >&2; fi

if [[ $failures -eq 0 ]]; then echo "all checks passed"; exit 0; fi
echo "$failures check(s) failed" >&2
exit 1
