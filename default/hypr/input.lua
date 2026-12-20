-- The keyboard layout comes from /etc/vconsole.conf, where localectl and the
-- distro installers record it, and is us where that file names none.
--
-- Hyprland resolves shortcuts against the first layout, so SUPER + Q needs one
-- that can type Q. A Latin layout from the file is moved to the front, and us
-- is put there when the file has none.

local function read_file(path)
  local f = io.open(path, "r")
  if not f then
    return ""
  end
  local text = f:read("a") or ""
  f:close()
  return text
end

local function words(text)
  local set = {}
  for word in text:gmatch("%S+") do
    set[word] = true
  end
  return set
end

local function split(list)
  local items = {}
  for item in ((list or "") .. ","):gmatch("%s*([^,]-)%s*,") do
    items[#items + 1] = item
  end
  return items
end

-- Layouts whose letter keys type no Latin letters, from xkeyboard-config 2.49.
local non_latin = words([[
  af am ara bd bg brai bt by eg et ge gn gr il in iq ir kg kh kz la lk ma mk
  mm mn mv my np pk rs ru sy th tj tz ua uz
]])

-- Variants that differ from their layout on that.
local flipped = words([[
  by:latin in:eng in:mara iq:ku iq:ku_alt iq:ku_f ir:ku ir:ku_alt ir:ku_f
  kz:latin lk:us ma:french ma:rif mm:mara rs:latin rs:latinalternatequotes
  rs:latinunicode rs:latinunicodeyz rs:latinyz ru:cv_latin ru:ruchey_en
  sy:ku sy:ku_alt sy:ku_f ua:crh ua:crh_alt ua:crh_f uz:latin

  al:veqilharxhi az:cyrillic br:rus ca:ike cn:mon_manchu_galik
  cn:mon_todo_galik cn:mon_trad cn:mon_trad_galik cn:mon_trad_manchu
  cn:mon_trad_todo cn:mon_trad_xibe cn:tib cn:tib_asciinum cn:ug cz:rus
  cz:ucw de:ru dz:ar dz:ber fr:geo id:javanese id:melayu-phonetic
  id:melayu-phoneticx id:pegon-phonetic ie:ogam it:geo jp:kana jp:mac
  lv:modern-cyr me:cyrillic me:cyrillicalternatequotes me:cyrillicyz
  ph:capewell-dvorak-bay ph:capewell-qwerf2k6-bay ph:colemak-bay
  ph:dvorak-bay ph:qwerty-bay pl:ru_phonetic_dvorak se:rus se:swl us:chr
  us:rus
]])

local function keyboard()
  local us = { layout = "us", variant = "", options = "" }

  -- A layout set in the user's input.lua would be combined with the variant
  -- from here, and a pair such as de with intl does not exist, so the user's
  -- layout would not load. A user who sets either starts from us.
  -- vibekit: only input.lua is searched, search the other overrides too if
  -- someone sets a layout there.
  local home = os.getenv("HOME") or ""
  local user = read_file(home .. "/.config/hypr/input.lua"):gsub("%-%-[^\n]*", "")
  if user:find("kb_layout") or user:find("kb_variant") then
    return us
  end

  local conf = {}
  for line in read_file("/etc/vconsole.conf"):gmatch("[^\n]+") do
    local key, value = line:match("^%s*(XKB%u+)%s*=%s*(.-)%s*$")
    if key then
      conf[key] = value:gsub("[\"']", "")
    end
  end

  local layouts, variants = split(conf.XKBLAYOUT), split(conf.XKBVARIANT)
  local latin
  for i, layout in ipairs(layouts) do
    local variant = variants[i] or ""
    variants[i] = variant
    if not (layout:find("^[%w_-]+$") and variant:find("^[%w_-]*$")) then
      return us
    end
    local is_latin = not non_latin[layout]
    if flipped[layout .. ":" .. variant] then
      is_latin = not is_latin
    end
    if is_latin and not latin then
      latin = i
    end
  end
  table.insert(layouts, 1, latin and table.remove(layouts, latin) or "us")
  table.insert(variants, 1, latin and table.remove(variants, latin) or "")

  -- A second layout is out of reach without a key that switches to it.
  local options = ""
  if #layouts > 1 then
    options = (conf.XKBOPTIONS or ""):match("grp:[%w_]+") or "grp:alts_toggle"
  end

  return {
    layout = table.concat(layouts, ","),
    variant = table.concat(variants, ",", 1, #layouts),
    options = options,
  }
end

local kb = keyboard()

-- https://wiki.hypr.land/Configuring/Basics/Variables/#input
hl.config({
  input = {
    kb_layout = kb.layout,
    kb_variant = kb.variant,
    kb_model = "",
    kb_options = kb.options,
    kb_rules = "",

    follow_mouse = 1,
    -- force_no_accel = 1,

    sensitivity = 0, -- -1.0 to 1.0, 0 = no modification.

    touchpad = {
      natural_scroll = true,
    },
  },
})

-- Gestures (currently disabled; uncomment to enable workspace swipe)
-- hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })

-- Per-device tweak (preserved from input.conf)
hl.device({
  name = "epic-mouse-v1",
  sensitivity = -0.5,
})
