# Fix a problem

Find the cause before you change anything. A change that makes the symptom go away without a known cause is a guess, so say so if that is all you have.

## 1. See it fail

Ask what the user did, what they expected and what happened, unless they already said. Then collect the state of the machine:

```sh
~/.local/bin/hyprsimple-debug.sh --print --no-sudo
```

It prints the version, migrations, monitors, failed services, the journal and the install log. Without `--no-sudo` it can stop to ask for a password.

Then look where the symptom lives:

| Symptom | Look at |
|---|---|
| A key does nothing, or does two things | `hyprctl binds`, then the command the key runs. Run that command yourself and read its error. |
| A setting has no effect | `Hyprland --verify-config`. One error in an override file stops the rest of that file. |
| The bar, a panel or notifications | `qs log -p ~/.local/share/hyprsimple/default/quickshell -t 100` |
| A plugin | The same log, lines starting `plugin <id>:`. Disable it with `~/.local/bin/hyprsimple-plugin disable <id>` to see whether it is the cause. |
| Colors did not change | `~/.config/hypr/themes/<theme>/generated/`, then `theme-switcher.sh <theme>` |
| Screen off, lock, idle | `~/.config/hypr/hypridle.conf`, and the journal of hypridle |
| Started after an update | The migrations section of the report, and `git -C ~/.local/share/hyprsimple log` |

The FAQ covers many known problems: https://raw.githubusercontent.com/rizukirr/hyprsimple-web/main/docs/faq.md

## 2. Say whose problem it is

Read the code that runs, from the key or the click to the failure. The cause is in one of four places:

- The user's own file. Compare it with the shipped one: `diff ~/.config/hypr/input.lua ~/.local/share/hyprsimple/.config/hypr/input.lua`.
- An old install. Run `git -C ~/.local/share/hyprsimple fetch --tags`, then read the log from the installed commit to the newest tag. If the fix is there, the answer is an update.
- hyprsimple itself.
- Another program, such as Hyprland, Quickshell or a driver. hyprsimple only configures it.

Test the cause before you act on it: predict what one small change would show, try it, and look.

## 3. Fix it there

- The user's file: edit it, as `customize.md` describes.
- Their file is beyond repair: `~/.local/bin/hyprsimple-refresh-config.sh hypr/input.lua` restores the shipped one, keeps a backup and prints the difference. Ask first.
- hyprsimple itself: never patch `~/.local/share/hyprsimple` or `~/.local/bin`. Work around it in the user's config if you can, tell them it is a workaround, and offer to fix it for everyone with `contribute.md`.
- Another program: name it, and offer a workaround.

Then repeat what failed in step 1 and show that it works. Tell the user the cause in one or two sentences.
