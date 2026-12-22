hl.bind("SUPER + Q", hl.dsp.window.close(),                       { description = "Close Window" })
hl.bind("SUPER + W", hl.dsp.window.float({ action = "toggle" }),  { description = "Toggle Floating" })
hl.bind("SUPER + SHIFT + J", hl.dsp.layout("togglesplit"),       { description = "Toggle Split" })
hl.bind("SUPER + SHIFT + F", hl.dsp.window.fullscreen({ mode = "fullscreen" }), { description = "Fullscreen" })
hl.bind("SUPER + ALT + F", hl.dsp.window.fullscreen({ mode = "maximized" }),    { description = "Maximize" })

-- Move focus (vim-style)
hl.bind("SUPER + H", hl.dsp.focus({ direction = "l" }), { description = "Focus Left" })
hl.bind("SUPER + L", hl.dsp.focus({ direction = "r" }), { description = "Focus Right" })
hl.bind("SUPER + K", hl.dsp.focus({ direction = "u" }), { description = "Focus Up" })
hl.bind("SUPER + J", hl.dsp.focus({ direction = "d" }), { description = "Focus Down" })

-- Swap the active window with its neighbour (vim-style, like focus)
hl.bind("SUPER + ALT + H", hl.dsp.window.swap({ direction = "l" }), { description = "Swap Left" })
hl.bind("SUPER + ALT + L", hl.dsp.window.swap({ direction = "r" }), { description = "Swap Right" })
hl.bind("SUPER + ALT + K", hl.dsp.window.swap({ direction = "u" }), { description = "Swap Up" })
hl.bind("SUPER + ALT + J", hl.dsp.window.swap({ direction = "d" }), { description = "Swap Down" })

-- Cycle windows on the workspace. Forward raises the window it lands on.
-- Backward lowers the one it leaves instead: raising would move the landed
-- window to the end of the list cycle_next walks, so it would ping-pong.
hl.bind("ALT + TAB", function()
	hl.dispatch(hl.dsp.window.cycle_next())
	hl.dispatch(hl.dsp.window.bring_to_top())
end, { description = "Next Window" })
hl.bind("ALT + SHIFT + TAB", function()
	hl.dispatch(hl.dsp.window.alter_zorder({ mode = "bottom" }))
	hl.dispatch(hl.dsp.window.cycle_next({ next = false }))
end, { description = "Previous Window" })

-- Pop a window out: floating, centred and pinned on every workspace. Again to
-- put it back.
hl.bind("SUPER + ALT + W", function()
	local w = hl.get_active_window()
	if not w then return end
	if w.pinned then
		hl.dispatch(hl.dsp.window.pin())
		if w.floating then hl.dispatch(hl.dsp.window.float({ action = "toggle" })) end
		return
	end
	if not w.floating then hl.dispatch(hl.dsp.window.float({ action = "toggle" })) end
	hl.dispatch(hl.dsp.window.center())
	hl.dispatch(hl.dsp.window.pin())
end, { description = "Pop Out Window" })

-- Tabbed groups
hl.bind("SUPER + G", hl.dsp.group.toggle(),                           { description = "Toggle Group" })
hl.bind("SUPER + ALT + G", hl.dsp.window.move({ out_of_group = true }), { description = "Move Out of Group" })
hl.bind("SUPER + ALT + TAB", hl.dsp.group.next(),                     { description = "Next in Group" })
hl.bind("SUPER + ALT + SHIFT + TAB", hl.dsp.group.prev(),             { description = "Previous in Group" })

-- Resize active window (repeating)
hl.bind("SUPER + SHIFT + RIGHT", hl.dsp.window.resize({ x =  30, y = 0,   relative = true }), { description = "Resize Right", repeating = true })
hl.bind("SUPER + SHIFT + LEFT",  hl.dsp.window.resize({ x = -30, y = 0,   relative = true }), { description = "Resize Left",  repeating = true })
hl.bind("SUPER + SHIFT + UP",    hl.dsp.window.resize({ x =   0, y = -30, relative = true }), { description = "Resize Up",    repeating = true })
hl.bind("SUPER + SHIFT + DOWN",  hl.dsp.window.resize({ x =   0, y =  30, relative = true }), { description = "Resize Down",  repeating = true })

-- Move/resize with mouse drag
hl.bind("SUPER + mouse:272", hl.dsp.window.drag(),   { mouse = true, description = "Move Window" })
hl.bind("SUPER + mouse:273", hl.dsp.window.resize(), { mouse = true, description = "Resize Window" })
