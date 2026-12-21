# Make a plugin

A plugin is a git repository that adds a widget to the bar, a panel, a background service, or several of these. Read the guide before you write one. It has the full API and a complete example in five files:

https://raw.githubusercontent.com/rizukirr/hyprsimple-web/main/docs/plugins.md

Start from that example, not from memory. The components a plugin can import are listed in `~/.local/share/hyprsimple/default/quickshell/Hyprsimple/qmldir`, and the built-in widgets in `default/quickshell/bar` and `default/quickshell/panels` show how they are used. Never use a property you have not seen in one of these files.

## Design

- Put everything that runs or polls in the service. A widget and a panel exist once per monitor, so a timer in a widget runs twice on two monitors.
- Prefer events to polling: a file watcher, a D-Bus signal, or a command that streams. If you must poll, pick the slowest interval that still works.
- Use `Theme` for every color, size and font. A literal color breaks on the next theme.
- Wrap the widget in `Capsule` and use `StatusButton` for what sits in it. They are what the built-in bar items use, so the widget follows when hyprsimple changes how the bar looks, such as a group's background or the gaps between groups. Never draw a background, border, padding or fixed height of your own around the widget: it keeps that look after the bar changes and stands out.
- Pass commands as argument arrays, `["cmd", "arg"]`, never as a shell string built from a value.
- Start a program that may be missing through `env`, `["env", "cmd", "arg"]`. A `Process` whose program does not exist never calls `onExited`. `env` exits with 127 instead.
- Decide what the widget shows when the program is missing, the network is down or there is no data yet. Hiding is often right.
- Leave out `lifecycle` when nothing runs outside the bar, and leave out every manifest field you do not use. Unknown fields are rejected.
- A plugin binds no keys. Put the line the user can add in the README.

Create the repository in the user's project directory, not under `~/.local/share/hyprsimple-plugins`, which the manager owns.

## Test

The manager installs what is committed, so commit before each try:

```sh
~/.local/bin/hyprsimple-plugin install --local "$PWD"
~/.local/bin/hyprsimple-plugin update <id>
```

Both check the manifest and restart the bar. Once the repository has a tag, add `--branch main`, or you test the tag. Then:

1. Read the bar's log, `qs log -p ~/.local/share/hyprsimple/default/quickshell -t 100`. No line may name your plugin. A manifest that installs and QML that passes `qmllint` can still fail to load, and only this log shows it.
2. Open the panel: `qs -p ~/.local/share/hyprsimple/default/quickshell ipc call bar toggle <alias>`. Take a screenshot with `grim` and look at it if you can read images, otherwise ask the user how it looks.
3. Take away what it depends on, such as the program or the network, and confirm that it behaves as you decided.
4. Run `disable`, `enable` and `remove`, and confirm that nothing is left running.

The README needs the install command, the keybinding line, the settings keys and the dependencies. Publishing the repository is the user's decision.
