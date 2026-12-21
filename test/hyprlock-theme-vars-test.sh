#!/bin/bash
# Checks that every theme defines every colour the lock screen uses. A theme
# that leaves one undefined gives hyprlock an empty colour, which is easy to miss
# on one theme and not another. Renders copies of the themes, never the repo's.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

failures=0
pass() { printf 'ok - %s\n' "$1"; }
fail() { printf 'not ok - %s\n' "$1" >&2; failures=$((failures + 1)); }

CONF="$REPO/default/hypr/hyprlock.conf"

# Names the lock screen uses, without the leading $. hyprlock's own $TIME,
# $FAIL and $ATTEMPTS are filled in by hyprlock, not by a theme.
used_vars() {
  grep -o '\$[a-z_]\+' "$1" | sort -u | tr -d '$'
}

# Prints each name in $2 (a file of names) that the rendered file $1 does not
# define, and any {{ }} left unrendered.
missing_in() {
  local rendered=$1 names=$2 name
  while IFS= read -r name; do
    grep -q "^\\\$${name}[[:space:]]*=" "$rendered" || printf '%s\n' "$name"
  done <"$names"
  grep -o '{{[^}]*}}' "$rendered"
}

used_vars "$CONF" >"$TMP/used"
if [[ -s $TMP/used ]]; then pass "the lock screen uses theme colours"
else fail "found no \$ variables in $CONF, so this check reads nothing"; fi

# The check itself has to catch a missing colour, or every theme passes by default.
printf '$font_color = rgba(1, 2, 3, 1.0)\n' >"$TMP/partial.conf"
printf 'font_color\nnope_color\n' >"$TMP/names"
if [[ $(missing_in "$TMP/partial.conf" "$TMP/names") == nope_color ]]; then
  pass "a colour a theme leaves undefined is caught"
else
  fail "a colour a theme leaves undefined is not caught"
fi

mkdir -p "$TMP/home" "$TMP/themes"
themes=0
for dir in "$REPO"/.config/hypr/themes/*/; do
  name=$(basename "$dir")
  [[ $name == templates || ! -f $dir/colors.toml ]] && continue
  themes=$((themes + 1))
  copy="$TMP/themes/$name"
  mkdir -p "$copy"
  cp "$dir/colors.toml" "$copy/"
  HOME="$TMP/home" HYPRSIMPLE_PATH="$REPO" \
    bash "$REPO/.local/bin/theme-apply-templates.sh" "$copy" >/dev/null 2>&1
  rendered="$copy/generated/hyprlock.conf"
  if [[ ! -f $rendered ]]; then
    fail "$name: no hyprlock.conf was rendered"
    continue
  fi
  missing=$(missing_in "$rendered" "$TMP/used")
  if [[ -z $missing ]]; then pass "$name defines every lock screen colour"
  else fail "$name leaves these undefined: ${missing//$'\n'/ }"; fi
done

if [[ $themes -lt 5 ]]; then fail "found $themes themes, which is too few to be right"; fi

if [[ $failures -eq 0 ]]; then echo "all checks passed"; exit 0; fi
echo "$failures check(s) failed" >&2
exit 1
