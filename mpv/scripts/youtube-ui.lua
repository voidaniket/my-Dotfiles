local mp = require("mp")
local assdraw = require("mp.assdraw")

local overlay = mp.create_osd_overlay("ass-events")
local visible = true
local hide_timer = nil
local hovering_bar = false

-- Colors in ASS BGR hex format (&HBBGGRR&)
local C_ACCENT_RGB = "F6823B" -- Electric blue (#3B82F6); use "2929F5" for red
local C_TRACK = "3A3A3A" -- Neutral dark gray track
local C_BLACK = "000000" -- Pure black (no brown/slate tint)
local C_TEXT = "FFFFFF"
local C_MUTED = "D4D4D8"
local C_WHITE = "FFFFFF"

local function format_time(sec)
	if not sec or sec < 0 then
		return "0:00"
	end
	local h = math.floor(sec / 3600)
	local m = math.floor((sec % 3600) / 60)
	local s = math.floor(sec % 60)
	if h > 0 then
		return string.format("%d:%02d:%02d", h, m, s)
	end
	return string.format("%d:%02d", m, s)
end

local function truncate(str, max_len)
	if not str then
		return ""
	end
	if #str > max_len then
		return str:sub(1, max_len - 3) .. "..."
	end
	return str
end

local function get_volume_symbol(vol, muted)
	if muted or vol <= 0 then
		return "🔇"
	elseif vol < 50 then
		return "🔉"
	else
		return "🔊"
	end
end

local function get_layout(w, h)
	local pill_w = math.min(w - 48, 1100)
	local pill_h = 74
	local pill_x = math.floor((w - pill_w) / 2)
	local pill_y = h - pill_h - 24
	local pad_x = 22
	local bar_x = pill_x + pad_x
	local bar_w = pill_w - (pad_x * 2)
	local bar_h = 5
	local bar_y = pill_y + 20
	return {
		pill_x = pill_x,
		pill_y = pill_y,
		pill_w = pill_w,
		pill_h = pill_h,
		pad_x = pad_x,
		bar_x = bar_x,
		bar_y = bar_y,
		bar_w = bar_w,
		bar_h = bar_h,
	}
end

local function render()
	if not visible then
		overlay:remove()
		return
	end

	local w, h = mp.get_osd_size()
	if not w or not h or w == 0 or h == 0 then
		return
	end

	overlay.res_x = w
	overlay.res_y = h

	local L = get_layout(w, h)
	local pos = mp.get_property_number("time-pos", 0)
	local dur = mp.get_property_number("duration", 0)
	local paused = mp.get_property_bool("pause", false)
	local vol = math.floor(mp.get_property_number("volume", 80))
	local muted = mp.get_property_bool("mute", false)
	local spd = mp.get_property_number("speed", 1.0)
	local title = truncate(mp.get_property("media-title", ""), 48)
	local mx, my = mp.get_mouse_pos()

	local progress = (dur > 0) and (pos / dur) or 0
	progress = math.max(0, math.min(1, progress))
	local filled_w = math.floor(L.bar_w * progress)

	hovering_bar = (
		mx >= L.bar_x - 8
		and mx <= L.bar_x + L.bar_w + 8
		and my >= L.bar_y - 16
		and my <= L.bar_y + L.bar_h + 16
	)

	local active_bar_h = hovering_bar and 7 or L.bar_h
	local bar_y = hovering_bar and (L.bar_y - 1) or L.bar_y
	local dot_r = hovering_bar and 8 or 6

	local a = assdraw.ass_new()

	-- 1. Pure black transparent pill (no colored border tint)
	a:new_event()
	a:append(string.format("{\\an7\\pos(%d,%d)\\1c&H%s&\\1a&H68&\\bord0\\shad0}", L.pill_x, L.pill_y, C_BLACK))
	a:draw_start()
	a:round_rect_cw(0, 0, L.pill_w, L.pill_h, 16)
	a:draw_stop()

	-- 2. Seekbar background track
	a:new_event()
	a:append(string.format("{\\an7\\pos(%d,%d)\\1c&H%s&\\1a&H55&\\bord0\\shad0}", L.bar_x, bar_y, C_TRACK))
	a:draw_start()
	a:round_rect_cw(0, 0, L.bar_w, active_bar_h, 3)
	a:draw_stop()

	-- 3. Seekbar filled progress
	if filled_w > 0 then
		a:new_event()
		a:append(string.format("{\\an7\\pos(%d,%d)\\1c&H%s&\\1a&H00&\\bord0\\shad0}", L.bar_x, bar_y, C_ACCENT_RGB))
		a:draw_start()
		a:round_rect_cw(0, 0, math.max(filled_w, 6), active_bar_h, 3)
		a:draw_stop()
	end

	-- 4. Scrubber handle dot
	local dot_cx = L.bar_x + filled_w
	local dot_cy = bar_y + (active_bar_h / 2)
	a:new_event()
	a:append(
		string.format(
			"{\\an5\\pos(%d,%d)\\1c&H%s&\\1a&H00&\\3c&H%s&\\3a&H60&\\bord3\\shad0}",
			dot_cx,
			dot_cy,
			C_WHITE,
			C_ACCENT_RGB
		)
	)
	a:draw_start()
	a:round_rect_cw(-dot_r, -dot_r, dot_r, dot_r, dot_r)
	a:draw_stop()

	-- 5. Hover time preview tooltip above seekbar (pure black outline)
	if hovering_bar and dur > 0 then
		local ratio = math.max(0, math.min(1, (mx - L.bar_x) / L.bar_w))
		local preview_text = format_time(dur * ratio)
		local tip_x = math.max(L.pill_x + 36, math.min(L.pill_x + L.pill_w - 36, mx))
		local tip_y = L.pill_y - 12

		a:new_event()
		a:append(
			string.format(
				"{\\an2\\pos(%d,%d)\\fnSans\\fs16\\b1\\1c&H%s&\\3c&H%s&\\3a&H40&\\bord4\\shad0}%s",
				tip_x,
				tip_y,
				C_TEXT,
				C_BLACK,
				preview_text
			)
		)
	end

	-- 6. Left controls: Play/Pause symbol + Volume symbol & % + Time
	local play_icon = paused and "▶" or "❚❚"
	local vol_icon = get_volume_symbol(vol, muted)
	local vol_label = muted and "0%" or (vol .. "%")
	local time_label = format_time(pos) .. "  /  " .. format_time(dur)

	local row_y = L.pill_y + L.pill_h - 17

	a:new_event()
	a:append(
		string.format(
			"{\\an1\\pos(%d,%d)\\fnSans\\fs20\\b1\\1c&H%s&\\bord0\\shad0}%s",
			L.bar_x,
			row_y,
			C_TEXT,
			play_icon
		)
	)

	a:new_event()
	a:append(
		string.format(
			"{\\an1\\pos(%d,%d)\\fnSans\\fs18\\b0\\1c&H%s&\\bord0\\shad0}%s  %s",
			L.bar_x + 38,
			row_y,
			C_MUTED,
			vol_icon,
			vol_label
		)
	)

	a:new_event()
	a:append(
		string.format(
			"{\\an1\\pos(%d,%d)\\fnSans\\fs17\\b0\\1c&H%s&\\bord0\\shad0}%s",
			L.bar_x + 122,
			row_y,
			C_TEXT,
			time_label
		)
	)

	if math.abs(spd - 1.0) > 0.01 then
		a:new_event()
		a:append(
			string.format(
				"{\\an1\\pos(%d,%d)\\fnSans\\fs15\\b1\\1c&H%s&\\bord0\\shad0}%.2fx",
				L.bar_x + 265,
				row_y,
				C_ACCENT_RGB,
				spd
			)
		)
	end

	-- 7. Right side: Clean truncated title
	a:new_event()
	a:append(
		string.format(
			"{\\an3\\pos(%d,%d)\\fnSans\\fs17\\b0\\1c&H%s&\\bord0\\shad0}%s",
			L.bar_x + L.bar_w,
			row_y,
			C_MUTED,
			title
		)
	)

	overlay.data = a.text
	overlay:update()
end

local function show_ui()
	visible = true
	render()
	if hide_timer then
		hide_timer:kill()
	end
	local paused = mp.get_property_bool("pause", false)
	if not paused and not hovering_bar then
		hide_timer = mp.add_timeout(2.5, function()
			visible = false
			overlay:remove()
		end)
	end
end

-- Left click: seek if on bar, toggle play/pause otherwise
mp.add_forced_key_binding("MBTN_LEFT", "ui_click", function()
	local mx, my = mp.get_mouse_pos()
	local w, h = mp.get_osd_size()
	local L = get_layout(w, h)

	if mx >= L.bar_x - 8 and mx <= L.bar_x + L.bar_w + 8 and my >= L.bar_y - 16 and my <= L.bar_y + L.bar_h + 16 then
		local ratio = math.max(0, math.min(1, (mx - L.bar_x) / L.bar_w))
		local dur = mp.get_property_number("duration", 0)
		if dur > 0 then
			mp.set_property_number("time-pos", dur * ratio)
		end
		show_ui()
	else
		mp.command("cycle pause")
		show_ui()
	end
end)

-- Live updates
mp.observe_property("time-pos", "number", function()
	if visible then
		render()
	end
end)
mp.observe_property("pause", "bool", show_ui)
mp.observe_property("volume", "number", show_ui)
mp.observe_property("mute", "bool", show_ui)
mp.observe_property("speed", "number", show_ui)
mp.observe_property("media-title", "string", show_ui)
mp.observe_property("mouse-pos", "native", show_ui)

-- Core shortcuts (pairs cleanly with your input.conf)
mp.add_key_binding("SPACE", "ui_pause", function()
	mp.command("cycle pause")
end)
mp.add_key_binding("k", "ui_pause_k", function()
	mp.command("cycle pause")
end)
mp.add_key_binding("m", "ui_mute", function()
	mp.command("cycle mute")
end)
mp.add_key_binding("f", "ui_fs", function()
	mp.command("cycle fullscreen")
end)

show_ui()
