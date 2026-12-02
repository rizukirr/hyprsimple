#!/bin/bash
# Checks the migration that removes the vendored hotspot.sh from an install,
# and that nothing shipped still depends on it. Throwaway homes only.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MIGRATION="$(grep -l "Remove hotspot.sh, replaced by NetworkManager" "$REPO"/migrations/*.sh | head -1)"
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

[[ -n $MIGRATION ]] || { printf 'not ok - the hotspot migration is not in migrations/\n' >&2; exit 1; }

home="$TMP/home"
must_be_fixture "$home"
mkdir -p "$home/.local/bin"
printf '#!/bin/bash\n' >"$home/.local/bin/hotspot.sh"
printf '#!/bin/bash\n' >"$home/.local/bin/wifi.sh"

HOME="$home" HYPRSIMPLE_PATH="$REPO" bash "$MIGRATION" >"$TMP/out1" 2>&1
check "migration exits 0" "$?" "0"
check "hotspot.sh is removed" "$([[ -e $home/.local/bin/hotspot.sh ]] && echo present || echo gone)" gone
check "other scripts are left alone" "$([[ -e $home/.local/bin/wifi.sh ]] && echo present || echo gone)" present
check "the output names the replacement" "$(grep -c 'nmcli device wifi hotspot' "$TMP/out1")" "1"

HOME="$home" HYPRSIMPLE_PATH="$REPO" bash "$MIGRATION" >"$TMP/out2" 2>&1
check "a second run exits 0" "$?" "0"
check "a second run prints only its first line" "$(wc -l <"$TMP/out2")" "1"

empty="$TMP/empty"
must_be_fixture "$empty"
mkdir -p "$empty"
HOME="$empty" HYPRSIMPLE_PATH="$REPO" bash "$MIGRATION" >/dev/null 2>&1
check "an empty home exits 0" "$?" "0"
check "an empty home is left empty" "$(find "$empty" -mindepth 1 | wc -l)" "0"

check "the repo no longer ships hotspot.sh" "$([[ -e $REPO/.local/bin/hotspot.sh ]] && echo present || echo gone)" gone
check "no shipped file mentions hotspot.sh" \
  "$(grep -rl 'hotspot\.sh' "$REPO/.local" "$REPO/default" "$REPO/install.sh" "$REPO/.github" "$REPO/packages.txt" 2>/dev/null | wc -l)" "0"
check "packages.txt lists neither hostapd nor haveged" "$(grep -cxE 'hostapd|haveged' "$REPO/packages.txt")" "0"
check "packages.txt keeps dnsmasq for NetworkManager's shared mode" "$(grep -cx dnsmasq "$REPO/packages.txt")" "1"

if ((failures > 0)); then
  printf '\n%s check(s) failed\n' "$failures" >&2
  exit 1
fi
printf '\nall checks passed\n'
