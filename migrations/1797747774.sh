echo "Restart hypridle, so this update's idle settings apply now"

# The updater does this by itself from the next update on. The updater that
# brings the script here is the old one, which does not know about it yet.
#
# Never a failed migration: the script says what went wrong, and a desktop that
# cannot start hypridle should still finish its update.
bash "$HYPRSIMPLE_PATH/.local/bin/hyprsimple-restart-idle.sh" || true
