echo "Replace the hyprsimple theme's wallpapers with the new rainy night set"

# ~/.config/hypr/themes is copied once at install, so the new wallpapers reach an
# existing install only through here. Each shipped wallpaper you do not have is
# copied in. Each of the three old ones is removed only while it is byte for byte
# the file hyprsimple shipped, so a picture you replaced under the same name stays.
#
# The wallpaper on screen is a copy in ~/.cache, so removing its source does not
# blank the desktop. The picker finds the theme from the folder, which remains.

BG="$HOME/.config/hypr/themes/hyprsimple/backgrounds"
SHIPPED="$HYPRSIMPLE_PATH/.config/hypr/themes/hyprsimple/backgrounds"

if [[ ! -d $BG ]]; then
  echo "  You do not have the hyprsimple theme, so there is nothing to change."
  exit 0
fi

if ! compgen -G "$SHIPPED/*.jpg" >/dev/null; then
  echo "  This install ships no hyprsimple wallpapers, so nothing was changed."
  exit 0
fi

for f in "$SHIPPED"/*.jpg; do
  [[ -e $BG/$(basename "$f") ]] || cp "$f" "$BG/" || exit 1
done

declare -A OLD=(
  [1-rainy-workspace.jpg]=50bd4c5fb7a1b7623e917efc7848c94df3488cab5d2d8d5c16b2f9cc1110a221
  [2-neon-cafe-street.jpg]=3a9de534ff82830ecfe8f46d5d8d8956207c14139f7c7e260557367f17cd5143
  [3-hyprsimple-cafe.jpg]=b649825d624fe78b8d3bf60a3abee4c5153bd5efae2ead61f4a8960382bb3aa3
)
for name in "${!OLD[@]}"; do
  [[ -f $BG/$name ]] || continue
  if [[ $(sha256sum "$BG/$name" | cut -d' ' -f1) == "${OLD[$name]}" ]]; then
    rm -f "$BG/$name" || exit 1
  else
    echo "  Kept $name, since it is not the file hyprsimple shipped."
  fi
done

for f in "$SHIPPED"/*.jpg; do
  if [[ ! -f $BG/$(basename "$f") ]]; then
    echo "  $(basename "$f") did not copy." >&2
    exit 1
  fi
done

echo "  Done. Press SUPER + W to pick one."
