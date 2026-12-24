#!/bin/bash
# Checks hyprsimple-update.sh --check, which the bar runs to learn whether this
# install's channel has something newer. Throwaway file:// origins only, HOME
# redirected. It must answer without changing the checkout.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UPDATE="$REPO/.local/bin/hyprsimple-update.sh"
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

FAKE_HOME="$TMP/home"
must_be_fixture "$FAKE_HOME"
mkdir -p "$FAKE_HOME/.local/state/hyprsimple"

ORIGIN="$TMP/origin.git"
WORK="$TMP/work"
git init -q --bare "$ORIGIN"
git -C "$ORIGIN" symbolic-ref HEAD refs/heads/main
git clone -q "$ORIGIN" "$WORK" 2>/dev/null
git -C "$WORK" config user.email test@example.com
git -C "$WORK" config user.name test
commit_version() {
  printf '%s\n' "$1" >"$WORK/version"
  git -C "$WORK" add version
  git -C "$WORK" commit -qm "version $1"
}
commit_version 0.1.0
git -C "$WORK" tag -a v0.1.0 -m "release 0.1.0"
commit_version 0.2.0
git -C "$WORK" tag -a v0.2.0 -m "release 0.2.0"
git -C "$WORK" push -q origin main --tags

state() {
  printf '%s|%s|%s' "$(git -C "$1" rev-parse HEAD)" "$(git -C "$1" status --porcelain | wc -l)" \
    "$(git -C "$1" for-each-ref --format='%(refname) %(objectname)' | md5sum | cut -d' ' -f1)"
}
run_check() {
  local install="$1"
  HOME="$FAKE_HOME" HYPRSIMPLE_PATH="$install" HYPRSIMPLE_GIT_ATTEMPTS=1 \
    bash "$UPDATE" --check >"$TMP/out" 2>"$TMP/err"
  printf '%s' "$?" >"$TMP/rc"
}
rc() { cat "$TMP/rc"; }
out() { cat "$TMP/out"; }

# --- a release install behind the newest release --------------------------
OLD="$TMP/old"
git clone -q --depth 1 --branch v0.1.0 "file://$ORIGIN" "$OLD" 2>/dev/null
[[ -e $OLD/.git ]] || { printf 'not ok - fixture clone produced nothing\n' >&2; exit 1; }
before=$(state "$OLD")
run_check "$OLD"
check "an older release: exits 0" "$(rc)" 0
check "and names the newer release" "$(out)" "v0.2.0"
check "and leaves the checkout as it was" "$(state "$OLD")" "$before"

# --- a release install on the newest release ------------------------------
CUR="$TMP/current"
git clone -q --depth 1 --branch v0.2.0 "file://$ORIGIN" "$CUR" 2>/dev/null
before=$(state "$CUR")
run_check "$CUR"
check "the newest release: exits 1" "$(rc)" 1
check "and prints nothing" "$(out)" ""
check "and leaves the checkout as it was" "$(state "$CUR")" "$before"

# --- the check takes no lock -------------------------------------------------
exec 8>"$FAKE_HOME/.local/state/hyprsimple/update.lock"
flock -n 8 || { printf 'not ok - the test could not take the lock itself\n' >&2; exit 1; }
run_check "$OLD"
exec 8>&-
check "a check while an update holds the lock still answers" "$(rc)" 0

# --- a branch install ---------------------------------------------------------
BR="$TMP/branch"
git clone -q "file://$ORIGIN" "$BR" 2>/dev/null
run_check "$BR"
check "a branch at origin's tip: exits 1" "$(rc)" 1

commit_version 0.3.0-dev
git -C "$WORK" push -q origin main
before=$(state "$BR")
run_check "$BR"
check "a branch behind origin: exits 0" "$(rc)" 0
check "and says so" "$(out)" "new commits on main"
check "and does not fetch into the checkout" "$(state "$BR")" "$before"

# --- origin cannot be reached ---------------------------------------------------
git -C "$OLD" remote set-url origin "file://$TMP/no-such-origin.git"
run_check "$OLD"
check "an unreachable origin: exits 2" "$(rc)" 2
check "and prints nothing on stdout" "$(out)" ""

# --- the bar is wired to it -------------------------------------------------------
BAR="$REPO/default/quickshell/bar/Bar.qml"
check "the bar runs the check" "$(grep -c '"/.local/bin/hyprsimple-update.sh", "--check"' "$BAR")" "1"
check "the bar opens the default terminal to update" "$(grep -c 'execDetached(\["xdg-terminal-exec", "bash"' "$BAR")" "1"
check "the update script can make the bar check again" "$(grep -c "function checkUpdate()" "$BAR" "$REPO/default/quickshell/shell.qml" | grep -c ":1$")" "2"
check "the update icon exists" "$(grep -c 'update: "system_update_alt"' "$REPO/default/quickshell/theme/Theme.qml")" "1"

if ((failures > 0)); then
  printf '\n%s check(s) failed\n' "$failures" >&2
  exit 1
fi
printf '\nall checks passed\n'
