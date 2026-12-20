#!/bin/bash
# The agent skill in skills/hyprsimple tells an agent which files to read and
# which scripts to run. An agent does not notice that a name is out of date, it
# works around it, so every name the skill cites is checked against the repo.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SKILL="$REPO/skills/hyprsimple"

failures=0
pass() { printf 'ok - %s\n' "$1"; }
fail() { printf 'not ok - %s\n' "$1" >&2; failures=$((failures + 1)); }
check() {
  if [[ $2 == "$3" ]]; then pass "$1"
  else fail "$1 (want '$3', got '$2')"; fi
}

check "the front matter names the skill after its directory" \
  "$(sed -n '2p' "$SKILL/SKILL.md")" "name: hyprsimple"
# Agents cut a longer one off, or refuse the skill.
description="$(sed -n 's/^description: //p' "$SKILL/SKILL.md")"
if (( ${#description} > 50 && ${#description} <= 1024 )); then
  pass "the description is one line of at most 1024 characters"
else
  fail "the description is ${#description} characters"
fi

text="$(cat "$SKILL/SKILL.md" "$SKILL"/references/*.md)"

# missing <what> <pattern> <directory>: every match of the pattern, less the
# part before \K, has to exist under the directory.
missing() {
  local found absent=() name
  mapfile -t found < <(grep -oP "$2" <<<"$text" | sed 's/[.]$//' | LC_ALL=C sort -u)
  if (( ${#found[@]} < 2 )); then
    fail "found ${#found[@]} $1, so this check is not reading the skill"
    return
  fi
  for name in "${found[@]}"; do
    [[ -e $3/$name ]] || absent+=("$name")
  done
  check "all ${#found[@]} $1 exist" "${absent[*]-}" ""
}

missing "guides it links" '\breferences/[a-z-]+\.md' "$SKILL"
missing "install paths it cites" '[~]/\.local/share/hyprsimple/\K[A-Za-z0-9._/-]+' "$REPO"
missing "repository paths it cites" '(?<![\w/>])(default|test|\.github)/[A-Za-z0-9._/-]+' "$REPO"
missing "scripts it runs" '(~/\.local/bin/|(?<![\w/.-]))\K(hypr|theme)[a-z-]*(\.sh|-plugin\b(?=`| |$))' "$REPO/.local/bin"

mapfile -t guides < <(find "$SKILL/references" -name '*.md' -printf 'references/%f\n' | sort)
for guide in "${guides[@]}"; do
  check "SKILL.md points at $guide" "$(grep -cF "$guide" "$SKILL/SKILL.md" | sed 's/^[1-9].*/yes/')" yes
done

hooks_run="$(grep -rhoE 'hyprsimple-hook\.sh"? [a-z-]+' "$REPO/.local/bin" | awk '{print $2}' | LC_ALL=C sort -u | xargs)"
hooks_told="$(sed -n '/^## Hooks/,$p' "$SKILL/references/customize.md" | grep -oP '^\| `\K[a-z-]+' | LC_ALL=C sort -u | xargs)"
check "the hooks it lists are the ones hyprsimple runs" "$hooks_told" "$hooks_run"

if (( failures > 0 )); then
  printf '\n%s check(s) failed\n' "$failures" >&2
  exit 1
fi
printf '\nall checks passed\n'
