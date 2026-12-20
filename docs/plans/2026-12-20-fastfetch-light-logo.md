# light-theme fastfetch mascot logo: Implementation Plan

**Spec:** docs/specs/2026-12-20-fastfetch-light-logo-design.md
**Goal:** Ship `.config/fastfetch/Hypri-light.png` and switch `~/.config/fastfetch/Hypri.png` to it automatically on light themes (and back to dark `Hypri.png` on dark themes) via a guarded symlink in `theme-switcher.sh` plus an update migration and test suite.
**Architecture:** `.config/fastfetch/Hypri-light.png` ships beside `.config/fastfetch/Hypri.png` while `.config/fastfetch/config.jsonc` stays unchanged. `.local/bin/theme-switcher.sh` checks whether `~/.config/fastfetch/Hypri.png` is still hyprsimple-managed (byte-identical to or symlinked to one of the two shipped PNGs) and updates it to symlink to `Hypri-light.png` when `$THEME_PATH/light.mode` exists and `Hypri.png` otherwise. A one-time migration handles existing installs already on a light theme, and `test/fastfetch-light-logo-test.sh` exercises both paths against throwaway homes.

## Global constraints
- Follow `AGENTS.md`: create the migration with `.local/bin/hyprsimple-dev-add-migration.sh`, omit any shebang in the migration, open with an `echo` line, and pass `shellcheck` with `-s bash`.
- Never overwrite a user's customized `~/.config/fastfetch/Hypri.png` or `config.jsonc`.
- Keep all test fixtures and runs isolated with throwaway `HOME` and `HYPRSIMPLE_PATH` so the host machine is never modified.
- Run limits: at most 3 verify rounds, at most $0 on paid runs.

### Task 1: Ship `.config/fastfetch/Hypri-light.png` and update config ownership check → verify: `.config/fastfetch/Hypri-light.png` exists and is non-empty, and `bash test/config-ownership-test.sh` and `bash test/fastfetch-logo-test.sh` exit 0

**Blocked by:** none

**Files:**
- Create: `.config/fastfetch/Hypri-light.png`
- Modify: `test/config-ownership-test.sh:40-48`

- [x] Step 1: Copy `/home/rizukirr/Projects/Designs/hyprsimple-brand-exports/Hypri-light.png` to `.config/fastfetch/Hypri-light.png`.
- [x] Step 2: Update `test/config-ownership-test.sh` line 46 to replace `! -path '*/fastfetch/Hypri.png'` with `! -path '*/fastfetch/Hypri*.png'` so both shipped fastfetch mascot PNGs are excluded from the config-header scan.
- [x] Step 3: Run `bash test/config-ownership-test.sh && bash test/fastfetch-logo-test.sh`.
- [x] Step 4: Commit `.config/fastfetch/Hypri-light.png` and `test/config-ownership-test.sh` with message `fastfetch: ship light-theme Hypri mascot`.

### Task 2: Switch fastfetch logo on light and dark themes in `theme-switcher.sh` → verify: `shellcheck .local/bin/theme-switcher.sh` exits 0

**Blocked by:** Task 1

**Files:**
- Modify: `.local/bin/theme-switcher.sh:114-130`

- [x] Step 1: In `.local/bin/theme-switcher.sh`, right after the `light.mode` GTK block (lines 114-121), add a guarded `sync_fastfetch_logo` helper and call it:
```bash
# Fastfetch mascot polarity: switch ~/.config/fastfetch/Hypri.png between the
# dark and light shipped variants only when the user has not replaced it with
# their own image or custom symlink.
sync_fastfetch_logo() {
  local repo="${HYPRSIMPLE_PATH:-$HOME/.local/share/hyprsimple}"
  local dark_logo="$repo/.config/fastfetch/Hypri.png"
  local light_logo="$repo/.config/fastfetch/Hypri-light.png"
  local user_logo="$HOME/.config/fastfetch/Hypri.png"
  local target managed=false link_target

  [[ -f $dark_logo && -f $light_logo ]] || return 0
  [[ -e $user_logo || -L $user_logo ]] || return 0

  if [[ -L $user_logo ]]; then
    link_target=$(readlink "$user_logo" 2>/dev/null || true)
    [[ $link_target == "$dark_logo" || $link_target == "$light_logo" ]] && managed=true
  elif [[ -f $user_logo ]]; then
    if cmp -s "$user_logo" "$dark_logo" || cmp -s "$user_logo" "$light_logo"; then
      managed=true
    fi
  fi

  [[ $managed == true ]] || return 0

  if [[ -f "$THEME_PATH/light.mode" ]]; then
    target="$light_logo"
  else
    target="$dark_logo"
  fi
  ln -sfn "$target" "$user_logo"
}
sync_fastfetch_logo
```
- [x] Step 2: Run `shellcheck .local/bin/theme-switcher.sh`.
- [x] Step 3: Commit `.local/bin/theme-switcher.sh` with message `theme-switcher: use Hypri-light for fastfetch on light themes`.

### Task 3: Add update migration, test suite, and CI entry → verify: `bash test/fastfetch-light-logo-test.sh`, `bash test/migration-naming-test.sh`, `bash test/suite-hygiene-test.sh`, `shellcheck test/fastfetch-light-logo-test.sh`, and `shellcheck -s bash` on the new migration all exit 0

**Blocked by:** Task 2

**Files:**
- Create: `migrations/<timestamp>.sh` (path created by `.local/bin/hyprsimple-dev-add-migration.sh`)
- Create: `test/fastfetch-light-logo-test.sh`
- Modify: `.github/workflows/tests.yml:263-266`

- [ ] Step 1: Run `bash .local/bin/hyprsimple-dev-add-migration.sh` from the worktree root to create the timestamped migration file, and observe the created path.
- [ ] Step 2: Populate the new migration file (no shebang) with:
```bash
echo "Switch fastfetch logo to Hypri-light on light themes"

# Existing installs already on a light theme will not run theme-switcher.sh
# during an update. If the active theme has light.mode and the user still has
# the untouched shipped dark Hypri.png, point it at Hypri-light.png.

DIR="$HOME/.config/fastfetch"
SHIPPED="$HYPRSIMPLE_PATH/.config/fastfetch"
USER_LOGO="$DIR/Hypri.png"
DARK_LOGO="$SHIPPED/Hypri.png"
LIGHT_LOGO="$SHIPPED/Hypri-light.png"
ACTIVE_LINK="$HOME/.config/hypr/theme-active.lua"

if [[ ! -f $DARK_LOGO || ! -f $LIGHT_LOGO ]]; then
  echo "  Light fastfetch mascot not shipped here, nothing to do."
  exit 0
fi

if [[ ! -e $USER_LOGO && ! -L $USER_LOGO ]]; then
  echo "  No fastfetch logo here, nothing to do."
  exit 0
fi

if [[ ! -L $ACTIVE_LINK ]]; then
  echo "  No active theme link found, nothing to do."
  exit 0
fi

active_target=$(readlink "$ACTIVE_LINK" 2>/dev/null || true)
theme_dir=$(dirname "$(dirname "$active_target")")

if [[ ! -f "$theme_dir/light.mode" ]]; then
  echo "  Active theme is dark, keeping dark Hypri."
  exit 0
fi

managed=false
if [[ -L $USER_LOGO ]]; then
  link_target=$(readlink "$USER_LOGO" 2>/dev/null || true)
  if [[ $link_target == "$LIGHT_LOGO" ]]; then
    echo "  fastfetch already uses Hypri-light."
    exit 0
  fi
  [[ $link_target == "$DARK_LOGO" ]] && managed=true
elif [[ -f $USER_LOGO ]]; then
  cmp -s "$USER_LOGO" "$DARK_LOGO" && managed=true
fi

if [[ $managed != true ]]; then
  echo "  Your fastfetch logo has your own changes, so it was left as it is."
  exit 0
fi

ln -sfn "$LIGHT_LOGO" "$USER_LOGO" || exit 1

if [[ $(readlink "$USER_LOGO" 2>/dev/null || true) != "$LIGHT_LOGO" ]]; then
  echo "  Failed to link fastfetch logo to Hypri-light.png." >&2
  exit 1
fi

echo "  fastfetch now uses Hypri-light.png for the active light theme."
```
- [ ] Step 3: Write `test/fastfetch-light-logo-test.sh` (chmod +x) testing against throwaway `HOME` and stubbed `gsettings`/`hyprctl`/`notify-send`/`busctl`/`qs`:
  - `theme-switcher.sh` switching from dark to light converts untouched regular `Hypri.png` into a symlink to `Hypri-light.png`
  - switching from light back to dark switches the symlink to `Hypri.png`
  - switching with a user-customized `Hypri.png` leaves the custom bytes untouched
  - switching with a user-customized symlink leaves the custom target untouched
  - switching in a home without `~/.config/fastfetch` does not create it
  - the migration switches an untouched `Hypri.png` when `theme-active.lua` points into a theme with `light.mode`, is idempotent on re-run, leaves dark themes alone, leaves custom `Hypri.png` alone on light themes, and succeeds on a bare home
- [ ] Step 4: Add a `fastfetch-light-logo-test` step right after `fastfetch-logo-test` in `.github/workflows/tests.yml`.
- [ ] Step 5: Run `bash test/fastfetch-light-logo-test.sh && bash test/migration-naming-test.sh && bash test/suite-hygiene-test.sh && shellcheck test/fastfetch-light-logo-test.sh` and `shellcheck -s bash` on the new migration file.
- [ ] Step 6: Commit the migration, `test/fastfetch-light-logo-test.sh`, and `.github/workflows/tests.yml` with message `fastfetch: add light-theme logo migration and tests`.
