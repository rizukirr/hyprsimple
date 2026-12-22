echo "Set default apps for links, folders, images and PDFs, where none is chosen"

# install.sh runs the same script on a new install. It only fills in a type
# ~/.config/mimeapps.list does not already name, so an app you picked stays,
# and skips an app that is not installed. It fails only when the list could not
# be written, so the next update tries again.
bash "$HYPRSIMPLE_PATH/.local/bin/hyprsimple-default-apps.sh" || exit 1
