hl.config({
  general = {
    col = {
      active_border = "rgb({{ accent_strip }})",
      inactive_border = "rgb({{ color8_strip }})",
    },
  },
})

-- A light theme makes terminals opaque. Behind a see-through terminal a light
-- wallpaper shows its own pale shapes, at the same lightness as pale text, and
-- that text becomes hard to read. A dark wallpaper only darkens the background.
-- This file loads after windows.lua, so this rule wins over its opacity.
if {{ light }} then
  hl.window_rule({ match = { tag = "terminal" }, opacity = "1 1" })
end
