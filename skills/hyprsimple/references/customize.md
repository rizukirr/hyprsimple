# Change the user's setup

## Hyprland

Hyprland's config is Lua here. Most examples online use the old `bind = ...` syntax, which does not work in these files. Copy the style of `~/.local/share/hyprsimple/default/hypr`.

`~/.config/hypr/hyprland.lua` loads the defaults, then the user's files, then the theme, so the user's value wins over a default and the theme's border colors win over both.

| To change | File in `~/.config/hypr` |
|---|---|
| Which terminal, browser or file manager the keys open | `vars.lua` |
| Keys | `bindings/applications.lua` |
| Monitors and scale | `monitors.lua` |
| Keyboard layout, mouse, touchpad | `input.lua` |
| Gaps, borders, blur, animations | `looknfeel.lua` |
| Window rules | `windows.lua` |
| Programs started at login | `autostart.lua` |

### Keys

Check whether the key is taken with `hyprctl binds`. A second bind on the same key does not replace the first, the key does both. Where the first one lives decides what to do:

- In the user's `bindings/applications.lua`: change or move that line.
- In the install's `default/hypr/bindings`: remove it from the user's file, before the new bind.

```lua
hl.unbind("SUPER + W")
hl.bind("SUPER + W", hl.dsp.exec_cmd("spotify"), { description = "Music" })
```

Do not drop what the key did before. Move it to a free key, or ask, and tell the user either way.

Always give a `description`. The viewer on `SUPER + /` shows it.

## Themes

Guide: https://raw.githubusercontent.com/rizukirr/hyprsimple-web/main/docs/theming.md

Copy an existing theme directory, edit its `colors.toml`, and apply it with `theme-switcher.sh <name>`. Never edit `generated/`. To change how a program uses the colors, copy its template from the install to `~/.config/hypr/themes/templates.user/` and edit the copy.

## Hooks

`~/.config/hyprsimple/hooks/<name>`, or several files in `~/.config/hyprsimple/hooks/<name>.d/`, run with bash on these events:

| Name | Argument |
|---|---|
| `theme-set` | The theme's name |
| `wallpaper-set` | The wallpaper's path |
| `post-update` | None |

Test one without causing the event: `~/.local/bin/hyprsimple-hook.sh theme-set <theme>`.
