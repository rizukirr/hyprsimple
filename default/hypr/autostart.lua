local vars = require("default.hypr.vars")

-- hyprsunset is not started here. It applies the profiles in
-- ~/.config/hypr/hyprsunset.conf and used to run as `uwsm app -- hyprsunset`,
-- a scope with no restart policy, and it does not survive a suspend: measured
-- across two cycles on one machine, started at login with hypridle and the
-- bar, and the only one of them gone afterwards, both times. Nothing
-- brought it back, so the profiles stopped applying for the rest of the
-- session.
--
-- It runs as hyprsunset.service now, the unit its own package ships, with a
-- hyprsimple drop-in raising Restart to always. install.sh enables it.

-- Keeps logind from shutting the machine down on the power key, so the binding
-- in bindings/system.lua can open the power menu. Run on a reload as well, which
-- is how an update reaches a session that is already running. It does nothing
-- when the key is held already.
local power_key_hold = os.getenv("HOME") .. "/.local/bin/power-key.sh hold"

hl.on("hyprland.start", function()
  hl.exec_cmd(power_key_hold)
  local function quote(value) return "'" .. value:gsub("'", "'\\''") .. "'" end
  local imports = vars.bar .. (os.getenv("QML_IMPORT_PATH") and (":" .. os.getenv("QML_IMPORT_PATH")) or "")
  hl.exec_cmd("env " .. quote("QML_IMPORT_PATH=" .. imports) .. " uwsm app -- qs -p " .. quote(vars.bar))
  hl.exec_cmd("uwsm app -- wl-paste --type text --watch cliphist store")
  hl.exec_cmd("uwsm app -- wl-paste --type image --watch cliphist store")
  hl.exec_cmd("uwsm app -- hypridle")
  hl.exec_cmd("uwsm app -- " .. os.getenv("HOME") .. "/.local/bin/capslock-notify.sh")
  hl.exec_cmd("uwsm app -- " .. vars.terminal)
  -- apply, not on: the flag records what you chose, and login restores it
  -- rather than overriding it.
  hl.exec_cmd(os.getenv("HOME") .. "/.local/bin/toggle-live-wallpaper.sh apply")

  -- Slow-app-launch fix: import env into systemd + dbus
  hl.exec_cmd([[sh -c 'systemctl --user import-environment $(env | cut -d= -f1)']])
  hl.exec_cmd("dbus-update-activation-environment --systemd --all")
end)

-- Mirror the laptop screen onto an external display as soon as one appears,
-- so plugging into a projector shows the same picture without a keypress.
-- SUPER + SHIFT + M switches to extended afterwards.
--
-- toggle-monitor-mirror.sh has documented this handler as its caller since the
-- day its on|off|quiet modes were added, and the handler was never written, so
-- those modes had no caller at all and a hotplug did nothing.
--
-- Only the name is read from the event. The script asks hyprctl which monitors
-- are there, which is one source of truth rather than two.
local mirror_script = os.getenv("HOME") .. "/.local/bin/toggle-monitor-mirror.sh"

--
-- The laptop screen itself is skipped. It also comes back when the lid opens,
-- and that must not mirror a display you had set to extended.
hl.on("monitor.added", function(monitor)
  if not monitor.name:match("^eDP") then
    hl.exec_cmd(mirror_script .. " on quiet")
  end
end)

-- A mirror set through hyprctl eval is a runtime setting, and a reload re-runs
-- monitors.lua, whose hl.monitor call covers every output, so the mirror was
-- lost. theme-switcher.sh reloads on every theme switch, which meant changing
-- theme un-mirrored a projector in the middle of a presentation and said
-- nothing about it.
--
-- restore re-applies it only when it was asked for, so this is a no-op on the
-- ordinary reload. It runs here rather than from a require in the config,
-- because the config applies monitors.lua after hyprsimple's own modules and
-- would overwrite anything set earlier.
hl.on("config.reloaded", function()
  hl.exec_cmd(mirror_script .. " restore")
  hl.exec_cmd(power_key_hold)
end)

-- And when the external display goes, the request to mirror it goes with it,
-- and a laptop screen the closed lid had turned off comes back on.
-- Otherwise the next reload would try to mirror onto a monitor that is not
-- there. This is the one hotplug case omarchy handles, in its
-- omarchy-hyprland-monitor-watch.
hl.on("monitor.removed", function()
  hl.exec_cmd(mirror_script .. " recover")
end)
