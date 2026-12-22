echo "Add the hyprsimple-light theme, the light side of Hypri's colours"

# ~/.config/hypr/themes is copied once at install and never touched again, so a
# theme added later reaches nobody until a migration carries it. This copies the
# hyprsimple-light theme in when it is missing. It does not switch to it: the theme
# you are using is your choice, and SUPER + SHIFT + T offers the new one.
#
# New installs get it from install.sh, which copies every shipped theme.

THEMES="$HOME/.config/hypr/themes"
SHIPPED="$HYPRSIMPLE_PATH/.config/hypr/themes/hyprsimple-light"

if [[ ! -d $THEMES ]]; then
  echo "  No themes directory here, so there is nothing to add to."
  exit 0
fi

if [[ ! -f $SHIPPED/colors.toml ]]; then
  echo "  This install does not ship the hyprsimple-light theme, so nothing was added."
  exit 0
fi

if [[ -e $THEMES/hyprsimple-light ]]; then
  echo "  You already have a theme named hyprsimple-light, so it was left as it is."
  exit 0
fi

# Copied under a temporary name and moved into place, so a copy cut short leaves
# no half theme behind for the picker to list. A leftover from an interrupted
# run is cleared first, which keeps this safe to run again.
rm -rf "$THEMES/.hyprsimple-light.partial"
cp -R "$SHIPPED" "$THEMES/.hyprsimple-light.partial" || exit 1
mv "$THEMES/.hyprsimple-light.partial" "$THEMES/hyprsimple-light" || exit 1

if [[ ! -f $THEMES/hyprsimple-light/colors.toml ]] || ! compgen -G "$THEMES/hyprsimple-light/backgrounds/*" >/dev/null; then
  echo "  The hyprsimple-light theme did not copy completely." >&2
  exit 1
fi

echo "  Added it. Press SUPER + SHIFT + T to try it."
