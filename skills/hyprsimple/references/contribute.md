# Change hyprsimple itself

Work in a clone of https://github.com/rizukirr/hyprsimple, on a branch from `main`, in the user's project directory. Never work in `~/.local/share/hyprsimple`.

Read `AGENTS.md` in the clone first, all of it. It says how scripts are named and how a change reaches existing installs, which is the part most often missed. Find the row for each file you change in its delivery table before you write it, because some changes need a migration and others must not have one.

## Is it worth having?

hyprsimple ships the essentials and no more. If only some users want it, it is a plugin. For a new feature, suggest that the user opens an issue first, so nobody writes something that will not be merged. Search open and closed issues and pull requests for the same thing.

## Write it

- Find the file that already does the nearest thing, and do it the same way. Reuse `hypr-helpers.sh`, the `hw-` scripts and the components in `default/quickshell/components`.
- Fix the cause in the shared place, not in each caller.
- Handle the machines you do not have: no battery, two monitors, no Wi-Fi, NVIDIA. Use the `hw-` scripts, and do nothing quietly where the hardware is missing.
- A migration has to be safe to run twice and must exit early on machines that do not need it.
- Comments say why, not what.

## Prove it

1. Extend the suite in `test/` that covers the file, or add one. A new suite runs in CI only if `.github/workflows/tests.yml` lists it, and `test/suite-hygiene-test.sh` fails if it does not.
2. Break your change on purpose and watch the test fail. Then restore it. A test that cannot fail proves nothing.
3. Suites set `HOME` to a temporary directory and stub `sudo`, `pacman`, `hyprctl` and `qs`. Do the same, so a test never touches the user's desktop.
4. Run the suites that cover what you changed, `bash test/suite-hygiene-test.sh`, and the linter exactly as the `shellcheck` step in `.github/workflows/tests.yml` runs it.
5. Try it on a real session, if it is visible there. `qs -p <clone>/default/quickshell` runs the clone's bar once the user agrees to stop theirs.

## Hand it over

Show the user the diff, what you ran and what it printed, and what you could not test. Ask before you push, open an issue or open a pull request, and show the text first. The text says what was wrong or missing, what changed and how it was tested.

Keys, scripts and features are documented in https://github.com/rizukirr/hyprsimple-web. Say in the pull request if a page there has to change.
