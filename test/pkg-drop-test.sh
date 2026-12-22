#!/bin/bash
# hyprsimple-pkg-drop.sh removes packages hyprsimple stopped shipping, for a
# migration to call. This checks it skips what is not installed, keeps what an
# installed package still needs and says why, removes the rest in one pacman -Rs
# call and never with -n, and fails when pacman does, so the migration is tried
# again.
#
# pacman and sudo are stubs over a package list in a temp directory. Nothing
# here asks the real pacman or removes anything from the machine.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DROP="$REPO/.local/bin/hyprsimple-pkg-drop.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP:?}"' EXIT

failures=0
pass() { printf 'ok - %s\n' "$1"; }
fail() { printf 'not ok - %s\n' "$1" >&2; failures=$((failures + 1)); }
check() {
  if [[ $2 == "$3" ]]; then pass "$1"
  else printf 'not ok - %s (want %s, got %s)\n' "$1" "$3" "$2" >&2; failures=$((failures + 1)); fi
}

STUB="$TMP/stub"
mkdir -p "$STUB"
# The package database: one line per installed package, "name: needed-by...".
cat >"$STUB/pacman" <<STUBEOF
#!/bin/bash
DB="$TMP/db"
echo "pacman \$*" >>"$TMP/calls"
case \$1 in
  -Qq) [[ -e $TMP/broken ]] && exit 1; cut -d: -f1 "\$DB" ;;
  -Qi)
    line=\$(grep "^\$3:" "\$DB") || exit 1
    by=\$(cut -d: -f2- <<<"\$line" | xargs)
    echo "Name            : \$3"
    echo "Required By     : \${by:-None}" ;;
  -Rs)
    [[ -e $TMP/refuse ]] && exit 1
    shift 3
    for p in "\$@"; do sed -i "/^\$p:/d" "\$DB"; done ;;
  *) exit 2 ;;
esac
STUBEOF
printf '#!/bin/bash\necho "sudo $*" >>"%s/calls"\nexec "$@"\n' "$TMP" >"$STUB/sudo"
chmod +x "$STUB/pacman" "$STUB/sudo"

run() { : >"$TMP/calls"; PATH="$STUB:$PATH" bash "$DROP" "$@" >"$TMP/out" 2>&1; }
installed() { cut -d: -f1 "$TMP/db" | sort | tr '\n' ' '; }

# --- the plain case --------------------------------------------------------------

printf 'old-tool:\nkeep-me:\n' >"$TMP/db"
run old-tool not-here
check "it succeeds" "$?" "0"
check "the installed package is removed and the rest left" "$(installed)" "keep-me "
check "one that is not installed is named and skipped" "$(grep -c 'not-here is not installed' "$TMP/out")" "1"
check "through sudo, with -Rs and no prompt" "$(grep -c '^sudo pacman -Rs --noconfirm -- old-tool$' "$TMP/calls")" "1"
check "and never with -n, which would delete edited configs" "$(grep -c -- '-Rns\|-Rn' "$TMP/calls")" "0"

run not-here
check "nothing installed means nothing removed" "$(grep -c -- '-Rs' "$TMP/calls")" "0"
check "and it still succeeds" "$(PATH="$STUB:$PATH" bash "$DROP" not-here >/dev/null 2>&1; echo $?)" "0"

# --- something still needs it -----------------------------------------------------

printf 'lib-a: app-x\napp-x:\nlib-b: lib-a\n' >"$TMP/db"
run lib-a lib-b
check "it succeeds when a package is kept" "$?" "0"
check "a package another one needs is kept" "$(installed)" "app-x lib-a lib-b "
check "with the reason" "$(grep -c 'Kept lib-a, which app-x still needs.' "$TMP/out")" "1"
check "and so is one only that kept package needs" "$(grep -c 'Kept lib-b, which lib-a still needs.' "$TMP/out")" "1"

printf 'lib-a: app-x\napp-x:\n' >"$TMP/db"
run lib-a app-x
check "packages that need only each other go together" "$(installed)" ""
check "in one call" "$(grep -c '^sudo pacman -Rs' "$TMP/calls")" "1"

# --- failures ---------------------------------------------------------------------

printf 'old-tool:\n' >"$TMP/db"
touch "$TMP/refuse"
run old-tool
check "a removal pacman refuses fails, so the migration runs again" "$?" "1"
check "and says so" "$(grep -c 'pacman could not remove old-tool' "$TMP/out")" "1"
rm "$TMP/refuse"

touch "$TMP/broken"
run old-tool
check "a pacman that cannot list packages fails" "$?" "1"
check "before removing anything" "$(grep -c -- '-Rs' "$TMP/calls")" "0"
rm "$TMP/broken"

run
check "no package named is a usage error" "$?" "1"

# --- where migrations learn about it -------------------------------------------------

check "AGENTS.md tells a migration to use it" "$(grep -c 'hyprsimple-pkg-drop.sh' "$REPO/AGENTS.md")" "1"

if ((failures)); then
  printf '\n%s check(s) failed\n' "$failures" >&2
  exit 1
fi
printf '\nall checks passed\n'
