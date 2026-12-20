#!/bin/bash
# Apps save passwords through the D-Bus name org.freedesktop.secrets, and plain
# Arch installs nothing that answers it. install.sh and a migration install
# gnome-keyring, only where no installed package provides that name already, so
# a machine with kwallet or KeePassXC does not get a second keyring.
#
# Both are driven here against stubs. pacman and sudo are never the real ones.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP:?}"' EXIT

failures=0
pass() { printf 'ok - %s\n' "$1"; }
fail() { printf 'not ok - %s\n' "$1" >&2; failures=$((failures + 1)); }
check() {
  if [[ $2 == "$3" ]]; then pass "$1"
  else printf 'not ok - %s (want %s, got %s)\n' "$1" "$3" "$2" >&2; failures=$((failures + 1)); fi
}

BLOCK="$TMP/block.sh"
sed -n '/^install_packages() {/,/^}/p' "$REPO/install.sh" >"$BLOCK"
sed -n '/^# Apps save passwords through/,/^fi$/p' "$REPO/install.sh" >>"$BLOCK"
for marker in 'install_packages() {' 'pacman -T org.freedesktop.secrets' 'gnome-keyring'; do
  if grep -qF -- "$marker" "$BLOCK"; then
    pass "lifted source contains $marker"
  else
    fail "lifted source is missing $marker, so nothing below is testing install.sh"
  fi
done

# A provider either package list brings in has to count, so the question comes
# after both lists.
aur_line="$(grep -nF '/aur-packages.txt" "$AUR_HELPER"' "$REPO/install.sh" | head -1 | cut -d: -f1)"
ask_line="$(grep -nF 'pacman -T org.freedesktop.secrets' "$REPO/install.sh" | head -1 | cut -d: -f1)"
if ((${aur_line:-0} > 0 && ${ask_line:-0} > ${aur_line:-0})); then
  pass "install.sh asks after both package lists are installed"
else
  fail "install.sh asks before both package lists are installed"
fi

MIGRATION="$(grep -lF 'Install a keyring' "$REPO"/migrations/*.sh | head -1)"
if [[ -n $MIGRATION ]]; then
  pass "the migration exists"
else
  fail "no migration installs a keyring, so nothing below is testing one"
  MIGRATION="$TMP/missing-migration.sh"
fi

STUB="$TMP/bin"; mkdir -p "$STUB" "$TMP/home"
LOG="$TMP/calls"

# PROVIDED says whether an installed package provides the name. As with the real
# pacman, -T prints what is missing and exits 127. PACMAN_RC is how an install
# ends.
cat >"$STUB/pacman" <<'STUBEOF'
#!/bin/bash
if [[ ${1:-} == -T ]]; then
  [[ ${2:-} == org.freedesktop.secrets && ${PROVIDED:-no} == yes ]] && exit 0
  printf '%s\n' "${2:-}"
  exit 127
fi
printf 'pacman %s\n' "$*" >>"$CALL_LOG"
exit "${PACMAN_RC:-0}"
STUBEOF
cat >"$STUB/sudo" <<'STUBEOF'
#!/bin/bash
printf 'sudo\n' >>"$CALL_LOG"
"$@"
STUBEOF
chmod +x "$STUB"/*

rc=0
run_block() {
  : >"$LOG"
  PROVIDED="$1" PACMAN_RC="${2:-0}" CALL_LOG="$LOG" HOME="$TMP/home" \
    PATH="$STUB:/usr/bin:/bin" \
    bash -c '
      set -eEo pipefail
      RED=""; GREEN=""; YELLOW=""; NC=""
      FAILED_PACKAGES=()
      source "'"$BLOCK"'"
      printf "FAILED=%s\n" "${FAILED_PACKAGES[*]}"
    ' >"$TMP/out" 2>&1
  rc=$?
}
run_migration() {
  : >"$LOG"
  PROVIDED="$1" PACMAN_RC="${2:-0}" CALL_LOG="$LOG" HOME="$TMP/home" \
    HYPRSIMPLE_PATH="$REPO" PATH="$STUB:/usr/bin:/bin" \
    bash "$MIGRATION" >"$TMP/out" 2>&1
  rc=$?
}

for run in run_block run_migration; do
  "$run" no
  check "[$run] with no provider gnome-keyring is installed once, unattended" \
    "$(grep -cE '^pacman -S .*--noconfirm.* gnome-keyring$' "$LOG")" "1"
  check "[$run] and nothing else is" "$(grep -c '^pacman' "$LOG")" "1"
  check "[$run] and it succeeds" "$rc" "0"

  "$run" yes
  check "[$run] with a provider nothing is installed and sudo is not asked for" \
    "$(wc -l <"$LOG")" "0"
  check "[$run] and it succeeds too" "$rc" "0"
done

run_block no 1
check "a failed install does not stop install.sh" "$rc" "0"
check "and is recorded" "$(grep '^FAILED=' "$TMP/out")" "FAILED=gnome-keyring"

run_migration no 1
check "a failed install fails the migration, so the next update tries again" "$rc" "1"

if (( failures > 0 )); then
  printf '\n%s check(s) failed\n' "$failures" >&2
  exit 1
fi
printf '\nall checks passed\n'
