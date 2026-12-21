local vars = require("default.hypr.vars")
local home = os.getenv("HOME")

hl.bind("SUPER + X",         hl.dsp.exec_cmd(home .. "/.local/bin/hypr-logout.sh"),             { description = "Logout" })
hl.bind("SUPER + SHIFT + L", hl.dsp.exec_cmd(home .. "/.local/bin/hyprsimple-lock.sh"),                                       { description = "Lock Screen" })
hl.bind("SUPER + ESCAPE",    hl.dsp.exec_cmd(vars.powermenu),                                   { description = "Power Menu" })
-- Only while power-key.sh holds the key. Where it does not, logind or another
-- program acts on the key, and a menu on top of that would be wrong. It works
-- while a virtual machine has the keyboard, and not on the lock screen, which
-- would hide the menu.
hl.bind("XF86PowerOff",      hl.dsp.exec_cmd(home .. "/.local/bin/power-key.sh held && " .. vars.powermenu), { description = "Power Menu", dont_inhibit = true })
hl.bind("CTRL + ESCAPE",     hl.dsp.exec_cmd(home .. "/.local/bin/hyprsimple-restart-bar.sh --toggle"), { description = "Toggle Bar" })
hl.bind("SUPER + SHIFT + M", hl.dsp.exec_cmd(home .. "/.local/bin/toggle-monitor-mirror.sh"),   { description = "Toggle Monitor Mirror" })
-- Fires on closing and on opening, and the script reads which one it was. It has
-- to work on the lock screen and while a virtual machine has the keyboard.
hl.bind("switch:Lid Switch", hl.dsp.exec_cmd(home .. "/.local/bin/toggle-monitor-mirror.sh lid"), { description = "Laptop Screen Off When Docked", locked = true, dont_inhibit = true })
hl.bind("SUPER + CTRL + V",  hl.dsp.exec_cmd(home .. "/.local/bin/toggle-virtual-mirror.sh"),   { description = "Toggle Virtual Mirror" })
hl.bind("SUPER + N",         hl.dsp.exec_cmd(home .. "/.local/bin/toggle-nightlight.sh"),       { description = "Toggle Nightlight" })
hl.bind("SUPER + SHIFT + I", hl.dsp.exec_cmd(home .. "/.local/bin/toggle-idle.sh"),             { description = "Toggle Idle Prevention" })
hl.bind("SUPER + D",         hl.dsp.exec_cmd(home .. "/.local/bin/notification-dismiss.sh"),    { description = "Dismiss Notifications" })
hl.bind("SUPER + S",         hl.dsp.exec_cmd(vars.barPanel .. "volume"),                        { description = "Sound (panel: volume and output device)" })
-- The panels that only had a button on the bar. A SHIFT or ALT one sits beside
-- the key it is related to: N is the nightlight, B the browser, D dismisses
-- notifications and S is the speaker.
hl.bind("SUPER + ALT + S",   hl.dsp.exec_cmd(vars.barPanel .. "mic"),                           { description = "Microphone (panel: level and input device)" })
hl.bind("SUPER + SHIFT + N", hl.dsp.exec_cmd(vars.barPanel .. "network"),                       { description = "Network (panel)" })
hl.bind("SUPER + SHIFT + B", hl.dsp.exec_cmd(vars.barPanel .. "bluetooth"),                     { description = "Bluetooth (panel)" })
hl.bind("SUPER + SHIFT + D", hl.dsp.exec_cmd(vars.barPanel .. "notifications"),                 { description = "Notifications (panel)" })
hl.bind("SUPER + C",         hl.dsp.exec_cmd(vars.barPanel .. "calendar"),                      { description = "Calendar (panel)" })
hl.bind("SUPER + I",         hl.dsp.exec_cmd(vars.barPanel .. "system"),                        { description = "System (panel)" })
hl.bind("SUPER + slash",    hl.dsp.exec_cmd(home .. "/.local/bin/show-keybindings.sh"),        { description = "Show Keybindings" })
