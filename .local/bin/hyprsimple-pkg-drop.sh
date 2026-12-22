#!/bin/bash

# Remove packages hyprsimple no longer ships, for a migration to call:
#
#   bash "$HYPRSIMPLE_PATH/.local/bin/hyprsimple-pkg-drop.sh" <package>...
#
# Taking a package out of packages.txt or aur-packages.txt stops new installs
# getting it, but leaves it on every machine that has it. A migration calling
# this removes it there too.
#
# A package that is not installed is skipped. One that another installed
# package still needs is kept, and the reason printed, since removing it would
# break that package. Every other one is removed with pacman -Rs, which also
# takes the dependencies nothing else needs. -Rs and not -Rns: pacman keeps a
# config file the user edited as a .pacsave rather than deleting it.
#
# Which ones stay is settled first, then the rest go in one pacman call, which
# handles the ones that need each other.
#
# Exits 0 when every named package is gone or kept on purpose. Exits 1 when
# pacman could not be asked or a removal failed, so the migration stops and the
# next update tries again.

set -u

(($# > 0)) || { echo "Usage: hyprsimple-pkg-drop.sh <package>..." >&2; exit 1; }

if ((EUID == 0)); then SUDO=(); else SUDO=(sudo); fi

if ! installed=$(pacman -Qq 2>/dev/null); then
  echo "  pacman could not list installed packages, so nothing was removed." >&2
  exit 1
fi

pending=()
for pkg in "$@"; do
  if grep -qxF -- "$pkg" <<<"$installed"; then
    pending+=("$pkg")
  else
    echo "  $pkg is not installed."
  fi
done

# Installed packages that need $1, other than the ones going with it.
needed_by() {
  local by going=" ${drop[*]} "
  for by in $(pacman -Qi -- "$1" 2>/dev/null | sed -n 's/^Required By *: *//p'); do
    [[ $by == None || $going == *" $by "* ]] && continue
    echo "$by"
  done
}

# Keeping one package can keep another that it needs, so this repeats until
# nothing more is kept.
drop=("${pending[@]}")
while :; do
  next=()
  for pkg in "${drop[@]}"; do
    users=$(needed_by "$pkg" | tr '\n' ' ')
    if [[ -n $users ]]; then
      echo "  Kept $pkg, which ${users% } still needs."
    else
      next+=("$pkg")
    fi
  done
  ((${#next[@]} == ${#drop[@]})) && break
  drop=("${next[@]}")
done

((${#drop[@]} > 0)) || exit 0
if ! "${SUDO[@]}" pacman -Rs --noconfirm -- "${drop[@]}"; then
  echo "  pacman could not remove ${drop[*]}." >&2
  exit 1
fi
echo "  Removed ${drop[*]}."
