---
name: hyprsimple
description: Fix, customize and extend a hyprsimple desktop, the Hyprland and Quickshell setup for Arch Linux. Use when something on a hyprsimple machine is broken (the bar, a keybinding, monitors, audio, Wi-Fi, idle, the lock screen, a theme, an update), when editing its config in ~/.config/hypr or ~/.config/hyprsimple, when making a theme or a hyprsimple plugin, or when changing hyprsimple itself and opening a pull request.
---

# hyprsimple

Read the installed files before you answer. They match the user's version, and this skill may be older or newer. If the two disagree, the installed files win.

| Path | What it is | Edit it? |
|---|---|---|
| `~/.local/share/hyprsimple` | The install, a git checkout | Never. `hyprsimple-update` refuses to run when it has local changes. |
| `~/.local/share/hyprsimple/default/hypr` | Hyprland defaults, loaded first | Read only |
| `~/.local/share/hyprsimple/default/quickshell` | The bar, its panels and the notifications | Read only |
| `~/.local/bin` | Copies of the shipped scripts | Never. An update overwrites them. |
| `~/.config/hypr/*.lua`, `~/.config/hypr/bindings/applications.lua` | The user's overrides, loaded after the defaults | Yes |
| `~/.config/hypr/themes` | Themes, one directory each | Yes, except `generated/` |
| `~/.config/hyprsimple/hooks` | The user's scripts, run on events | Yes |
| `~/.config/hyprsimple/plugins.json` | Plugin placement and settings | Yes |

If `~/.local/share/hyprsimple` does not exist, this is not a hyprsimple install. Say so before going further.

## Choose where the change goes

Take the first row that can do the job. A change further down costs more to write and reaches more people.

| The user wants | Where it goes | Read |
|---|---|---|
| Something broken to work again | Depends on the cause | `references/fix.md` |
| Other keys, programs, monitors, gaps, window rules, colors | Their `~/.config` | `references/customize.md` |
| Something to run when the theme or wallpaper changes, or after an update | A hook | `references/customize.md` |
| A new item or panel in the bar | A plugin | `references/plugin.md` |
| A fix or feature every hyprsimple user should get | The hyprsimple repository | `references/contribute.md` |

Check first that hyprsimple does not do it already: search `~/.local/bin`, `default/hypr/bindings` and `default/quickshell` in the install. If the request fits two rows and the user would notice the difference, ask which they want.

## Rules

- Call scripts by full path with the extension, such as `~/.local/bin/hyprsimple-debug.sh`. The short names, such as `hyprsimple-debug`, are aliases of the user's shell and do not exist in yours. `hyprsimple-plugin` has no extension.
- Ask before anything that ends or interrupts the session: logging out, rebooting, running `hyprsimple-update.sh`, or restarting the network or audio. Restarting the bar is fine, say that you do it.
- Ask before `sudo`, before installing a package, and before anything leaves the machine. `hyprsimple-debug.sh --upload` puts the hostname, hardware and package list on a public link.
- Never run `install.sh` on a working install. It moves the user's config aside and starts over.
- Change only what was asked. Match the file you are in. No new options, helpers or files for needs nobody has named.

## Before you say it is done

Run the check and read its output. Report what you ran and what it printed, and name whatever you could not check.

| You changed | Run |
|---|---|
| Any Hyprland `.lua` | `Hyprland --verify-config`, which must end with `config ok`. It does not touch the running session. Then `hyprctl reload`, and confirm the effect with `hyprctl binds`, `hyprctl getoption <option>` or `hyprctl monitors`. |
| The bar or a plugin | `~/.local/bin/hyprsimple-restart-bar.sh`, then `qs log -p ~/.local/share/hyprsimple/default/quickshell -t 50`, with no error that names your files |
| A shell script | `shellcheck` on it, then run it, including the case that should fail |
| The hyprsimple repository | The steps in `references/contribute.md` |

A check that fails means the work is not done. Find the cause. Do not loosen the check, and do not hide the error with `|| true` or a longer `sleep`.
