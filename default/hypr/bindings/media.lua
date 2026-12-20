local home = os.getenv("HOME")

-- locked: the key also works on the lock screen. repeating: holding it keeps
-- stepping, for volume and screen brightness only.

-- Volume controls
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("sh -c 'wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+ && " .. home .. "/.local/bin/volume-notify.sh'"), { description = "Volume Up", locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("sh -c 'wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%- && " .. home .. "/.local/bin/volume-notify.sh'"),       { description = "Volume Down", locked = true, repeating = true })
hl.bind("XF86AudioMicMute",     hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),                                                          { description = "Toggle Mic Mute", locked = true })
hl.bind("XF86AudioMute",        hl.dsp.exec_cmd("sh -c 'wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle && " .. home .. "/.local/bin/volume-notify.sh muted'"),{ description = "Toggle Mute", locked = true })

-- Media player controls
hl.bind("XF86AudioPlay",  hl.dsp.exec_cmd("playerctl play-pause"), { description = "Play/Pause", locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { description = "Play/Pause", locked = true })
hl.bind("XF86AudioNext",  hl.dsp.exec_cmd("playerctl next"),       { description = "Next Track", locked = true })
hl.bind("XF86AudioPrev",  hl.dsp.exec_cmd("playerctl previous"),   { description = "Previous Track", locked = true })

-- Screen brightness. Down stops at 1%, because 0 turns some panels fully dark
-- and a held key gets there at once. brightnessctl takes the floor in raw steps.
hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd("sh -c 'brightnessctl s +5% && " .. home .. "/.local/bin/brightness-notify.sh'"), { description = "Brightness Up", locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("sh -c 'brightnessctl -n$(($(brightnessctl m) / 100 + 1)) s 5%- && " .. home .. "/.local/bin/brightness-notify.sh'"), { description = "Brightness Down", locked = true, repeating = true })

-- Keyboard backlight
hl.bind("XF86KbdBrightnessUp",   hl.dsp.exec_cmd(home .. "/.local/bin/keyboard-brightness.sh up"),   { description = "Keyboard Backlight Up", locked = true })
hl.bind("XF86KbdBrightnessDown", hl.dsp.exec_cmd(home .. "/.local/bin/keyboard-brightness.sh down"), { description = "Keyboard Backlight Down", locked = true })
