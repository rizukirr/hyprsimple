echo "Set Ghostty as the terminal the terminal key opens, where none is chosen"

# The terminal key now runs xdg-terminal-exec, which picks the first terminal in
# ~/.config/xdg-terminals.list. With no list it takes any installed terminal, so
# this writes Ghostty there, keeping the terminal the key opened before. The
# script leaves an existing list alone, and install.sh runs it on a new install.
# It fails only when a file could not be written, so the next update tries again.
bash "$HYPRSIMPLE_PATH/.local/bin/hyprsimple-default-apps.sh" || exit 1
