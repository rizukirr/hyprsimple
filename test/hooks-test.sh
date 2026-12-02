#!/bin/bash
# Checks hyprsimple-hook.sh, which runs a user's own scripts on theme-set,
# wallpaper-set and post-update, and that each of those events is fired.
# Throwaway home only.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$REPO/.local/bin"
HOOK="$BIN/hyprsimple-hook.sh"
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
mkdir -p "$STUB"
printf '#!/bin/bash\necho "$*" >>"%s/notified"\n' "$TMP" >"$STUB/notify-send"
# Never run here, but this suite names theme-switcher.sh, which calls the bar,
# and suite-hygiene-test.sh wants a qs of its own in front of it.
printf '#!/bin/bash\nexit 0\n' >"$STUB/qs"
chmod +x "$STUB/notify-send" "$STUB/qs"

home="$TMP/home"
must_be_fixture "$home"
HOOKS="$home/.config/hyprsimple/hooks"
LOG="$TMP/ran"
mkdir -p "$HOOKS/theme-set.d"
printf 'echo "main $*" >>"%s"\n' "$LOG" >"$HOOKS/theme-set"
printf 'echo "a $*" >>"%s"\n' "$LOG" >"$HOOKS/theme-set.d/10-a"
printf 'echo "b $*" >>"%s"\nexit 3\n' "$LOG" >"$HOOKS/theme-set.d/20-b"
printf 'echo "c $*" >>"%s"\n' "$LOG" >"$HOOKS/theme-set.d/30-c"
printf 'echo "sample" >>"%s"\n' "$LOG" >"$HOOKS/theme-set.d/40-d.sample"

run_hook() { HOME="$home" PATH="$STUB:$PATH" bash "$HOOK" "$@" 2>"$TMP/err"; }

run_hook theme-set nord
check "the runner exits 0 when a hook fails" "$?" "0"
check "the file hook and every .d hook ran in order, with the arguments" \
  "$(tr '\n' '|' <"$LOG")" "main nord|a nord|b nord|c nord|"
check "a .sample hook is skipped" "$(grep -c sample "$LOG")" "0"
check "the failure is named on stderr" "$(grep -c "Hook failed: $HOOKS/theme-set.d/20-b" "$TMP/err")" "1"
check "and sent as a notification" "$(grep -c '20-b' "$TMP/notified" 2>/dev/null || echo 0)" "1"

: >"$LOG"
run_hook post-update
check "an event with no hooks exits 0" "$?" "0"
check "and runs nothing" "$(wc -l <"$LOG")" "0"

empty="$TMP/empty"
must_be_fixture "$empty"
mkdir -p "$empty"
HOME="$empty" PATH="$STUB:$PATH" bash "$HOOK" theme-set nord >/dev/null 2>&1
check "no hooks directory exits 0" "$?" "0"
check "and creates nothing" "$(find "$empty" -mindepth 1 | wc -l)" "0"

for bad in "" "../x" "." ".."; do
  HOME="$home" PATH="$STUB:$PATH" bash "$HOOK" "$bad" >/dev/null 2>&1
  check "the name '$bad' is refused" "$?" "2"
done

check "theme-switcher.sh fires theme-set" \
  "$(grep -c 'hyprsimple-hook.sh" theme-set "\$THEME"' "$BIN/theme-switcher.sh")" "1"
check "wallpaper-switcher.sh fires wallpaper-set" \
  "$(grep -c 'hyprsimple-hook.sh" wallpaper-set "\$SELECTED"' "$BIN/wallpaper-switcher.sh")" "1"
check "hyprsimple-update.sh fires post-update" \
  "$(grep -c 'hyprsimple-hook.sh" post-update' "$BIN/hyprsimple-update.sh")" "1"
check "the runner is executable" "$([[ -x $HOOK ]] && echo yes || echo no)" yes

if ((failures > 0)); then
  printf '\n%s check(s) failed\n' "$failures" >&2
  exit 1
fi
printf '\nall checks passed\n'
