-- Checks the defaults-and-overrides config layout.
-- Run with: lua test/config-split-test.lua

local failures = 0

local function pass(name)
	print("ok - " .. name)
end
local function fail(name, want, got)
	io.stderr:write(("not ok - %s (want %s, got %s)\n"):format(name, tostring(want), tostring(got)))
	failures = failures + 1
end
local function check(name, got, want)
	if got == want then
		pass(name)
	else
		fail(name, want, got)
	end
end

-- Hyprland provides these at runtime. Under a plain interpreter they must be
-- stubbed or every config file raises on its first call.
local function stub_hl()
	local noop = function() end
	hl = {
		animation = noop,
		bind = noop,
		config = noop,
		curve = noop,
		device = noop,
		env = noop,
		exec_cmd = noop,
		gesture = noop,
		layer_rule = noop,
		monitor = noop,
		on = noop,
		window_rule = noop,

		-- dsp is a namespace, not a function. Indexing a function raises, so every
		-- path the config actually calls has to exist here. Derived with
		-- `grep -rhoE 'hl(\.[a-z_]+)+'` over .config/hypr, which reads full paths
		-- rather than stopping at the first segment.
		dsp = {
			exec_cmd = noop,
			focus = noop,
			layout = noop,
			window = {
				alter_zorder = noop, bring_to_top = noop, center = noop, close = noop, cycle_next = noop,
				drag = noop, float = noop, fullscreen = noop, move = noop, pin = noop, resize = noop, swap = noop,
			},
			workspace = { move = noop, toggle_special = noop },
			group = { next = noop, prev = noop, toggle = noop },
		},
	}
end

local repo = os.getenv("REPO") or "."

-- ---- the install is reachable as a module root --------------------------

stub_hl()
package.path = repo .. "/?.lua;" .. package.path
local ok, probe = pcall(require, "default.hypr.probe")
check("a module loads from the install root", ok and probe.loaded_from_install, true)

-- ---- vars merges a user table over the defaults --------------------------

local function fresh_vars(user_table)
	for k in pairs(package.loaded) do
		if k == "hypr.vars" or k == "default.hypr.vars" then
			package.loaded[k] = nil
		end
	end
	package.preload["hypr.vars"] = user_table and function()
		return user_table
	end or nil
	return require("default.hypr.vars")
end

local v = fresh_vars({ terminal = "kitty" })
check("user value wins", v.terminal, "kitty")
check("unset key keeps the default", v.browser, (os.getenv("HOME") or "") .. "/.local/bin/hyprsimple-launch-default.sh x-scheme-handler/https firefox")

local v2 = fresh_vars(nil)
check("absent user vars yields defaults", v2.terminal, "xdg-terminal-exec")

-- A user file that raises must degrade to the defaults, not kill the session.
for k in pairs(package.loaded) do
	if k == "hypr.vars" or k == "default.hypr.vars" then
		package.loaded[k] = nil
	end
end
package.preload["hypr.vars"] = function()
	error("deliberate syntax error")
end
local ok3, v3 = pcall(require, "default.hypr.vars")
check("broken user vars does not raise", ok3, true)
check("broken user vars yields defaults", ok3 and v3.terminal, "xdg-terminal-exec")
package.preload["hypr.vars"] = nil

-- ---- every default module loads under a stubbed hl ----------------------

local modules = {
	"default.hypr.env",
	"default.hypr.input",
	"default.hypr.looknfeel",
	"default.hypr.windows",
	"default.hypr.bindings",
	"default.hypr.autostart",
	"default.hypr.bindings.media",
	"default.hypr.bindings.recording",
	"default.hypr.bindings.screenshot",
	"default.hypr.bindings.system",
	"default.hypr.bindings.window-management",
	"default.hypr.bindings.workspaces",
}
for _, name in ipairs(modules) do
	stub_hl()
	package.loaded[name] = nil
	local loaded = pcall(require, name)
	check("loads: " .. name, loaded, true)
end

-- ---- the xdg check is off for the Hyprsimple login entry only ------------
-- The suite runs under whatever XDG_CURRENT_DESKTOP the caller has, so the
-- two cases are driven through a wrapper that replaces os.getenv for one load.
local function misc_under(desktop)
	stub_hl()
	local captured
	hl.config = function(t)
		captured = t
	end
	local real_getenv = os.getenv
	os.getenv = function(name)
		if name == "XDG_CURRENT_DESKTOP" then
			return desktop
		end
		return real_getenv(name)
	end
	package.loaded["default.hypr.looknfeel"] = nil
	local loaded = pcall(require, "default.hypr.looknfeel")
	os.getenv = real_getenv
	check("looknfeel loads under XDG_CURRENT_DESKTOP=" .. tostring(desktop), loaded, true)
	return captured and captured.misc or {}
end
check("xdg check off for the Hyprsimple entry", misc_under("Hyprland:Hyprsimple").disable_xdg_env_checks, true)
check("xdg check on for the stock entry", misc_under("Hyprland").disable_xdg_env_checks, false)
check("xdg check on with no desktop set", misc_under(nil).disable_xdg_env_checks, false)

-- ---- media keys work on the lock screen, and only levels repeat ----------
-- A repeating mute or play key would flip back and forth while held.
local repeats = {
	XF86AudioRaiseVolume = true,
	XF86AudioLowerVolume = true,
	XF86MonBrightnessUp = true,
	XF86MonBrightnessDown = true,
}
stub_hl()
local media = {}
local media_commands = {}
hl.dsp.exec_cmd = function(command)
	return command
end
hl.bind = function(key, command, options)
	media[key] = options or {}
	media_commands[key] = command
end
package.loaded["default.hypr.bindings.media"] = nil
require("default.hypr.bindings.media")
for _, key in ipairs({
	"XF86AudioRaiseVolume",
	"XF86AudioLowerVolume",
	"XF86AudioMicMute",
	"XF86AudioMute",
	"XF86AudioPlay",
	"XF86AudioPause",
	"XF86AudioNext",
	"XF86AudioPrev",
	"XF86MonBrightnessUp",
	"XF86MonBrightnessDown",
	"XF86KbdBrightnessUp",
	"XF86KbdBrightnessDown",
}) do
	local options = media[key] or {}
	check(key .. " works on the lock screen", options.locked, true)
	check(key .. (repeats[key] and " repeats" or " does not repeat") .. " while held", options.repeating, repeats[key])
end

-- Run through sh as Hyprland does, with a brightnessctl that prints how it was
-- called. The notification script after it is cut off.
local function brightness_call(max)
	local command = media_commands["XF86MonBrightnessDown"]:gsub(" && .*", "'")
	local stub = "brightnessctl() { if [ \"$1\" = m ]; then echo " .. max .. "; else echo \"$*\"; fi; }; "
	local pipe = io.popen((command:gsub("^sh %-c '", function()
		return "sh -c '" .. stub
	end)))
	local out = pipe:read("l")
	pipe:close()
	return out
end
check("brightness down stops just above 1%", brightness_call(48000), "-n481 s 5%-")
check("and at one step on a coarse backlight", brightness_call(15), "-n1 s 5%-")

-- ---- the keyboard layout comes from /etc/vconsole.conf -------------------
-- Both files the module reads are replaced, so neither the machine's own
-- layout nor its user config reaches the result.
local function keyboard_for(vconsole, user_input)
	local files = {
		["/etc/vconsole.conf"] = vconsole,
		[(os.getenv("HOME") or "") .. "/.config/hypr/input.lua"] = user_input,
	}
	stub_hl()
	local input = {}
	hl.config = function(t)
		input = t.input or input
	end
	local real_open = io.open
	io.open = function(path)
		if not files[path] then
			return nil, path .. ": No such file or directory"
		end
		local f = assert(io.tmpfile())
		f:write(files[path])
		f:seek("set")
		return f
	end
	package.loaded["default.hypr.input"] = nil
	local loaded, err = pcall(require, "default.hypr.input")
	io.open = real_open
	if not loaded then
		return tostring(err)
	end
	return ("%s|%s|%s"):format(input.kb_layout, input.kb_variant, input.kb_options)
end

for _, case in ipairs({
	-- name, /etc/vconsole.conf, layout|variant|options
	{ "no vconsole.conf", nil, "us||" },
	{ "a console keymap alone", "KEYMAP=de-latin1\n", "us||" },
	{ "an empty layout", "XKBLAYOUT=\n", "us||" },
	{ "a commented layout", "#XKBLAYOUT=de\n", "us||" },
	{ "a layout that is not a layout name", 'XKBLAYOUT=de"})os.exit()\n', "us||" },
	{ "a layout", "KEYMAP=de\nXKBLAYOUT=de\nXKBMODEL=pc105\n", "de||" },
	{ "a layout and variant", "XKBLAYOUT=us\nXKBVARIANT=intl", "us|intl|" },
	{ "quoted values", "XKBLAYOUT=\"ch\"\nXKBVARIANT='fr'\n", "ch|fr|" },
	{ "a non-Latin layout", "XKBLAYOUT=ru\nXKBVARIANT=phonetic\n", "us,ru|,phonetic|grp:alts_toggle" },
	{ "a Latin layout second", "XKBLAYOUT=ua,pl\nXKBVARIANT=,dvorak\n", "pl,ua|dvorak,|grp:alts_toggle" },
	{ "a Latin layout first", "XKBLAYOUT=us,gr\n", "us,gr|,|grp:alts_toggle" },
	{ "a Latin variant of a non-Latin layout", "XKBLAYOUT=rs\nXKBVARIANT=latin\n", "rs|latin|" },
	{ "a non-Latin variant of a Latin layout", "XKBLAYOUT=me\nXKBVARIANT=cyrillic\n", "us,me|,cyrillic|grp:alts_toggle" },
	{
		"a switch key already chosen",
		"XKBLAYOUT=us,il\nXKBOPTIONS=terminate:ctrl_alt_bksp,grp:win_space_toggle\n",
		"us,il|,|grp:win_space_toggle",
	},
	{ "more variants than layouts", "XKBLAYOUT=de\nXKBVARIANT=neo,,\n", "de|neo|" },
}) do
	check("keyboard from " .. case[1], keyboard_for(case[2]), case[3])
end

-- A variant from the system file does not exist for every layout a user picks,
-- and a pair that does not exist does not load.
local intl = "XKBLAYOUT=us\nXKBVARIANT=intl\n"
check("a user layout gets no system variant", keyboard_for(intl, 'hl.config({ input = { kb_layout = "de" } })\n'), "us||")
check("a user variant gets no system layout", keyboard_for("XKBLAYOUT=de\n", 'hl.config({ input = { kb_variant = "intl" } })\n'), "us||")
check("a commented user layout is not one", keyboard_for(intl, '--     kb_layout = "us",\n'), "us|intl|")

-- ---- a new install scales each monitor by its size and resolution --------
stub_hl()
local rules = {}
hl.monitor = function(rule)
	rules[#rules + 1] = rule
end
dofile(repo .. "/.config/hypr/monitors.lua")
check("the shipped monitors.lua sets one rule", #rules, 1)
check("for every output", rules[1].output, "")
check("at an automatic scale", rules[1].scale, "auto")

-- ---- the lid switch, and which displays are mirrored when they appear ----
stub_hl()
local binds, commands = {}, {}
hl.dsp.exec_cmd = function(command)
	return command
end
hl.bind = function(key, command, options)
	binds[key] = options or {}
	commands[key] = command
end
package.loaded["default.hypr.bindings.system"] = nil
require("default.hypr.bindings.system")
local lid = binds["switch:Lid Switch"] or {}
check("the lid switch works on the lock screen", lid.locked, true)
check("and while a window inhibits shortcuts", lid.dont_inhibit, true)

-- The same command as SUPER + ESCAPE, but only while hyprsimple holds the key.
local power = binds["XF86PowerOff"] or {}
check(
	"the power key opens the power menu while hyprsimple holds it",
	commands["XF86PowerOff"],
	(os.getenv("HOME") or "") .. "/.local/bin/power-key.sh held && " .. commands["SUPER + ESCAPE"]
)
check("not on the lock screen, which would hide the menu", power.locked, nil)
check("and while a window inhibits shortcuts", power.dont_inhibit, true)

stub_hl()
local handlers, ran = {}, {}
hl.on = function(event, handler)
	handlers[event] = handler
end
hl.exec_cmd = function(command)
	ran[#ran + 1] = command
end
package.loaded["default.hypr.autostart"] = nil
require("default.hypr.autostart")
handlers["monitor.added"]({ name = "eDP-1" })
check("the laptop screen coming on mirrors nothing", #ran, 0)
handlers["monitor.added"]({ name = "HDMI-A-1" })
check("an external display is mirrored", (ran[1] or ""):match("toggle%-monitor%-mirror%.sh (.*)"), "on quiet")

for _, event in ipairs({ "hyprland.start", "config.reloaded" }) do
	ran = {}
	handlers[event]()
	local holds = 0
	for _, command in ipairs(ran) do
		if command:match("/power%-key%.sh hold$") then
			holds = holds + 1
		end
	end
	check("the power key is held on " .. event, holds, 1)
end

-- A default module must never depend on a user file.
local f = assert(io.open(repo .. "/default/hypr/bindings.lua"))
local body = f:read("a")
f:close()
check("default bindings does not require a user module", body:match('require%("hypr%.') == nil, true)

if failures > 0 then
	io.stderr:write(("\n%d check(s) failed\n"):format(failures))
	os.exit(1)
end
print("\nall checks passed")
