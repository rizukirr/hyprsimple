---
title: light-theme fastfetch mascot logo
date: 2026-12-20
status: approved
---

# light-theme fastfetch mascot logo: Design

## Problem

hyprsimple ships `.config/fastfetch/Hypri.png`, a transparent RGBA mascot drawn for dark terminals. On light themes (`light.mode`), its pale lavender outlines wash out against pale terminal backgrounds. A light-theme variant (`Hypri-light.png`) now exists and should be shown by fastfetch whenever a light theme is active, while dark themes continue showing the original `Hypri.png` and user-customized fastfetch logos are never overwritten.

## Goals

1. `.config/fastfetch/Hypri-light.png` ships in the repository (300x300 RGBA PNG matching the light-theme mascot exported to `/home/rizukirr/Projects/Designs/hyprsimple-brand-exports/Hypri-light.png`).
2. Running `.local/bin/theme-switcher.sh` with a light theme (`$THEME_PATH/light.mode` present) switches `~/.config/fastfetch/Hypri.png` to point at `$HYPRSIMPLE_PATH/.config/fastfetch/Hypri-light.png`, and running it with a dark theme (`light.mode` absent) switches it back to `$HYPRSIMPLE_PATH/.config/fastfetch/Hypri.png`, only when `~/.config/fastfetch/Hypri.png` is still hyprsimple's shipped Hypri (either byte-identical to one of the two shipped images or a symlink to one of them).
3. If `~/.config/fastfetch/Hypri.png` is missing or holds a user's own custom image or custom symlink, `theme-switcher.sh` leaves it untouched.
4. A migration created with `.local/bin/hyprsimple-dev-add-migration.sh` switches `~/.config/fastfetch/Hypri.png` to `Hypri-light.png` on existing installs that are currently using a light theme (detected via `~/.config/hypr/theme-active.lua`) and still have an untouched `Hypri.png`, while doing nothing and exiting 0 on dark themes, bare homes, or customized logos.
5. `.config/fastfetch/config.jsonc` remains unchanged and `test/config-ownership-test.sh`, `test/fastfetch-logo-test.sh`, `test/migration-naming-test.sh`, `test/suite-hygiene-test.sh`, `shellcheck`, and a new `test/fastfetch-light-logo-test.sh` all pass.

## Non-goals

- Changing `.config/fastfetch/config.jsonc` or converting fastfetch into a templated config.
- Replacing or modifying the existing dark `.config/fastfetch/Hypri.png`.
- Overwriting a user's custom fastfetch logo or adding a fastfetch logo to a home that removed `~/.config/fastfetch`.

## Constraints

- Follow `AGENTS.md`: create the migration with `.local/bin/hyprsimple-dev-add-migration.sh`, omit any shebang in the migration, open with an `echo` line, and pass `shellcheck` with `-s bash`.
- Never overwrite a user's customized `~/.config/fastfetch/Hypri.png` or `config.jsonc`.
- Keep all test fixtures and runs isolated with throwaway `HOME` and `HYPRSIMPLE_PATH` so the host machine is never modified.
- Run limits: at most 3 verify rounds, at most $0 on paid runs.

## Approach

Ship `.config/fastfetch/Hypri-light.png` beside `.config/fastfetch/Hypri.png` and manage polarity in `.local/bin/theme-switcher.sh` using a guarded symlink on `~/.config/fastfetch/Hypri.png`.

Pushback outcome: accepted the smaller framing of a guarded symlink swap in `theme-switcher.sh` plus a lightweight migration for installs currently on a light theme, instead of rewriting `config.jsonc` to point at a `~/.cache/` path or templating fastfetch. Because `hyprsimple-update.sh` explicitly treats symlinks under `~/.config/` as managed (never reporting drift) and `config.jsonc` stays untouched, this keeps the diff minimal and preserves `test/fastfetch-logo-test.sh` unchanged.

In `theme-switcher.sh`, right alongside the existing `[[ -f "$THEME_PATH/light.mode" ]]` block, check whether `~/.config/fastfetch/Hypri.png` exists and is hyprsimple-managed: either a symlink pointing to `$HYPRSIMPLE_PATH/.config/fastfetch/Hypri.png` or `$HYPRSIMPLE_PATH/.config/fastfetch/Hypri-light.png`, or a regular file whose bytes match (`cmp -s`) one of those two shipped PNGs. When managed, run `ln -sfn "$target" "$HOME/.config/fastfetch/Hypri.png"` where `$target` is `Hypri-light.png` on light themes and `Hypri.png` on dark themes.

For existing installs already on a light theme when they run `hyprsimple-update`, the migration resolves the active theme directory from `~/.config/hypr/theme-active.lua` (two parent levels up from `generated/hyprland-colors.lua`), checks `[[ -f "$theme_dir/light.mode" ]]`, verifies `~/.config/fastfetch/Hypri.png` is still untouched dark `Hypri.png`, and replaces it with a symlink to `$HYPRSIMPLE_PATH/.config/fastfetch/Hypri-light.png`.

Update `test/config-ownership-test.sh` to exclude `*/fastfetch/Hypri*.png` instead of only `*/fastfetch/Hypri.png`, and add `test/fastfetch-light-logo-test.sh` testing both `theme-switcher.sh` and the migration against throwaway fixtures.

## Alternatives considered

1. Point `config.jsonc` at `~/.cache/current_fastfetch_logo.png` and migrate `config.jsonc`: rejected because it edits a user-owned config file and forces changes to `test/fastfetch-logo-test.sh` and `migrations/1794398395.sh`.
2. Render a `fastfetch/config.jsonc.tpl` on every theme switch: rejected because `config.jsonc` promises hyprsimple copies it once and never touches it again.

## Testing

1. Run `bash test/fastfetch-light-logo-test.sh` to verify dark-to-light switch, light-to-dark switch, custom `Hypri.png` preservation, absent fastfetch directory, and migration behavior on light theme, dark theme, custom logo, idempotent re-run, and bare home.
2. Run `bash test/fastfetch-logo-test.sh`, `bash test/config-ownership-test.sh`, `bash test/migration-naming-test.sh`, and `bash test/suite-hygiene-test.sh`.
3. Run `shellcheck .local/bin/theme-switcher.sh` and `shellcheck -s bash` on the new migration and test script.

## Open questions

N/A: all behavior is settled by `AGENTS.md`, `theme-switcher.sh`, and existing fastfetch tests.
