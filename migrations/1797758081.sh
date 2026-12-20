echo "Switch fastfetch logo to Hypri-light on light themes"

# Existing installs already on a light theme will not run theme-switcher.sh
# during an update. If the active theme has light.mode and the user still has
# the untouched shipped dark Hypri.png, point it at Hypri-light.png.

DIR="$HOME/.config/fastfetch"
SHIPPED="$HYPRSIMPLE_PATH/.config/fastfetch"
USER_LOGO="$DIR/Hypri.png"
DARK_LOGO="$SHIPPED/Hypri.png"
LIGHT_LOGO="$SHIPPED/Hypri-light.png"
ACTIVE_LINK="$HOME/.config/hypr/theme-active.lua"

if [[ ! -f $DARK_LOGO || ! -f $LIGHT_LOGO ]]; then
  echo "  Light fastfetch mascot not shipped here, nothing to do."
  exit 0
fi

if [[ ! -e $USER_LOGO && ! -L $USER_LOGO ]]; then
  echo "  No fastfetch logo here, nothing to do."
  exit 0
fi

if [[ ! -L $ACTIVE_LINK ]]; then
  echo "  No active theme link found, nothing to do."
  exit 0
fi

active_target=$(readlink "$ACTIVE_LINK" 2>/dev/null || true)
theme_dir=$(dirname "$(dirname "$active_target")")

if [[ ! -f "$theme_dir/light.mode" ]]; then
  echo "  Active theme is dark, keeping dark Hypri."
  exit 0
fi

managed=false
if [[ -L $USER_LOGO ]]; then
  link_target=$(readlink "$USER_LOGO" 2>/dev/null || true)
  if [[ $link_target == "$LIGHT_LOGO" ]]; then
    echo "  fastfetch already uses Hypri-light."
    exit 0
  fi
  [[ $link_target == "$DARK_LOGO" ]] && managed=true
elif [[ -f $USER_LOGO ]]; then
  cmp -s "$USER_LOGO" "$DARK_LOGO" && managed=true
fi

if [[ $managed != true ]]; then
  echo "  Your fastfetch logo has your own changes, so it was left as it is."
  exit 0
fi

ln -sfn "$LIGHT_LOGO" "$USER_LOGO" || exit 1

if [[ $(readlink "$USER_LOGO" 2>/dev/null || true) != "$LIGHT_LOGO" ]]; then
  echo "  Failed to link fastfetch logo to Hypri-light.png." >&2
  exit 1
fi

echo "  fastfetch now uses Hypri-light.png for the active light theme."
