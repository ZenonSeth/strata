-- Custom chat display: hides the engine's top-left chat and shows recent
-- messages in a HUD text element at bottom-left.
-- Per-player settings (bg color, text color, user color, max messages,
-- wrap width) live in mod storage and are editable with /config.
local storage = core.get_mod_storage()

local MAX_HISTORY = 100
local CHAT_TIMEOUT = 30
local CHAT_PREFIX = "chat:"

local CHAR_WIDTH = 9
local LINE_HEIGHT = 20
local PADDING = {x = 8, y = 6}

local DEFAULT_SETTINGS = {
	bg_color = "#000000aa",
	text_color = "#ffffff",
	user_color = "#a9c9a4",
	max_messages = 12,
	wrap_width = 45,
	font_scale = 1.0,
}

-- Number settings: {min, max, whole}; a fractional or tiny wrap width would make wrapping loop for ages
local LIMITS = {
	max_messages = {1, 50, true},
	wrap_width = {25, 200, true},
	font_scale = {0.5, 3, false},
}

-- The value if it is a valid number for key, else nil and the reason
local function check_number(key, label, n)
	local limit = LIMITS[key]
	if type(n) ~= "number" or n ~= n or n < limit[1] or n > limit[2] or (limit[3] and n % 1 ~= 0) then
		return nil, ("%s must be a %s from %s to %s."):format(label, limit[3] and "whole number" or "number",
			limit[1], limit[2])
	end
	return n
end

local cache = {} -- player_name -> settings table
local messages = {} -- global history, newest last; entries with `to` are private to that player
local text_huds = {} -- player_name -> hud id
local bg_huds = {} -- player_name -> hud id
local visible = {} -- player_name -> true while recent messages show
local hide_gen = {} -- player_name -> counter, so only the latest timeout hides

local function hex_to_int(hex)
	return tonumber(hex:sub(2), 16) or 0xFFFFFF
end

local function load_settings(player_name)
	if not cache[player_name] then
		local raw = storage:get_string(CHAT_PREFIX .. player_name)
		local s = raw ~= "" and core.parse_json(raw) or {}
		for k, v in pairs(DEFAULT_SETTINGS) do
			if s[k] == nil or type(s[k]) ~= type(v) then
				s[k] = v
			elseif LIMITS[k] then
				local limit = LIMITS[k]
				local n = math.max(limit[1], math.min(limit[2], s[k]))
				s[k] = (n ~= n or limit[3] and n % 1 ~= 0) and v or n
			end
		end
		cache[player_name] = s
	end
	return cache[player_name]
end

local function save_settings(player_name)
	storage:set_string(CHAT_PREFIX .. player_name, core.write_json(cache[player_name]))
end

local function forget_settings(player_name)
	cache[player_name] = nil
end

-- Split one line of text at word boundaries into lines of at most width chars;
-- long words are forced to break.
local function wrap_paragraph(text, width)
	local lines = {}
	local line = ""
	for word in text:gmatch("%S+") do
		if #word > width then
			if line ~= "" then
				lines[#lines + 1] = line
				line = ""
			end
			for i = 1, #word, width do
				lines[#lines + 1] = word:sub(i, i + width - 1)
			end
		elseif line == "" then
			line = word
		elseif #line + 1 + #word <= width then
			line = line .. " " .. word
		else
			lines[#lines + 1] = line
			line = word
		end
	end
	if line ~= "" then
		lines[#lines + 1] = line
	end
	if #lines == 0 then
		lines[1] = ""
	end
	return lines
end

-- Like wrap_paragraph, but keeps the text's own line breaks
local function wrap_text(text, width)
	width = width or DEFAULT_SETTINGS.wrap_width
	local lines = {}
	for paragraph in (text .. "\n"):gmatch("(.-)\n") do
		for _, line in ipairs(wrap_paragraph(paragraph, width)) do
			lines[#lines + 1] = line
		end
	end
	return lines
end

-- Wrapped lines of one message; colors go in after wrapping so their escape bytes do not count as width
local function format_message(entry, settings)
	local text = entry.text or ""
	if not entry.name or entry.name == "" then
		return wrap_text(text, settings.wrap_width)
	end
	local lines = wrap_text(entry.name .. ": " .. text, settings.wrap_width)
	if lines[1]:sub(1, #entry.name) == entry.name then
		lines[1] = core.get_color_escape_sequence(settings.user_color) .. entry.name
			.. core.get_color_escape_sequence(settings.text_color) .. lines[1]:sub(#entry.name + 1)
	end
	return lines
end

-- Build the wrapped, colorized label for one player using their own settings
local function build_label(player)
	local name = player:get_player_name()
	local settings = load_settings(name)
	local shown = {}
	for i = #messages, 1, -1 do
		if #shown >= settings.max_messages then
			break
		end
		local to = messages[i].to
		if not to or to == name then
			table.insert(shown, 1, messages[i])
		end
	end
	local parts = {}
	for _, entry in ipairs(shown) do
		for _, line in ipairs(format_message(entry, settings)) do
			parts[#parts + 1] = line
		end
	end
	return table.concat(parts, "\n")
end

-- Estimate background size from the label (matches str_hud's CHAR_WIDTH/LINE_HEIGHT)
local function bg_size(settings, label)
	local scale = settings.font_scale or DEFAULT_SETTINGS.font_scale
	local longest, lines = 0, 0
	for line in (core.strip_colors(label) .. "\n"):gmatch("(.-)\n") do
		longest = math.max(longest, #line)
		lines = lines + 1
	end
	return {
		w = math.max(math.ceil(longest * CHAR_WIDTH * scale) + 2 * PADDING.x, 40),
		h = math.ceil(lines * LINE_HEIGHT * scale) + 2 * PADDING.y,
	}
end

local function hide_player(player)
	local name = player:get_player_name()
	local tid = text_huds[name]
	if tid then
		player:hud_remove(tid)
		text_huds[name] = nil
	end
	local bid = bg_huds[name]
	if bid then
		player:hud_remove(bid)
		bg_huds[name] = nil
	end
end

-- (Re)create the text + background HUD for a player
local function refresh_player(player)
	if not visible[player:get_player_name()] then
		hide_player(player)
		return
	end
	local name = player:get_player_name()
	local settings = load_settings(name)
	local scale = settings.font_scale or DEFAULT_SETTINGS.font_scale
	local label = build_label(player)
	local s = bg_size(settings, label)

	local tid = text_huds[name]
	if not tid then
		tid = player:hud_add({
			type = "text", position = {x = 0, y = 1}, z_index = 3,
			offset = {x = 10 + PADDING.x, y = -10 - PADDING.y},
			alignment = {x = 1, y = -1}, text = label,
			number = hex_to_int(settings.text_color), size = {x = scale, y = 0}, style = 0,
		})
		text_huds[name] = tid
	else
		player:hud_change(tid, "text", label)
		player:hud_change(tid, "number", hex_to_int(settings.text_color))
		player:hud_change(tid, "size", {x = scale, y = 0})
	end

	local bid = bg_huds[name]
	if not bid then
		bid = player:hud_add({
			type = "image", position = {x = 0, y = 1}, z_index = 0,
			offset = {x = 10, y = -10}, alignment = {x = 1, y = -1},
			text = "[fill:" .. s.w .. "x" .. s.h .. ":" .. settings.bg_color, scale = {x = 1, y = 1},
		})
		bg_huds[name] = bid
	else
		player:hud_change(bid, "text", "[fill:" .. s.w .. "x" .. s.h .. ":" .. settings.bg_color)
		player:hud_change(bid, "offset", {x = 10, y = -10})
	end
end

-- Shows the chat box for a player and hides it CHAT_TIMEOUT after their latest message
local function show_recent(player)
	local name = player:get_player_name()
	visible[name] = true
	hide_gen[name] = (hide_gen[name] or 0) + 1
	local gen = hide_gen[name]
	refresh_player(player)
	core.after(CHAT_TIMEOUT, function()
		local p = core.get_player_by_name(name)
		if p and hide_gen[name] == gen then
			visible[name] = nil
			refresh_player(p)
		end
	end)
end

-- to: a player name for a private message, nil for everyone
local function add_message(name, message, to)
	messages[#messages + 1] = {name = name or "", text = message or "", to = to}
	while #messages > MAX_HISTORY do
		table.remove(messages, 1)
	end
	if to then
		local player = core.get_player_by_name(to)
		if player then
			show_recent(player)
		end
	else
		for _, player in ipairs(core.get_connected_players()) do
			show_recent(player)
		end
	end
end

-- Server-side English, so translation escapes are not split by the word wrap
local function plain(text)
	return core.get_translated_string("en", tostring(text or ""))
end

-- System messages (join/leave, command replies, mods) also go to the engine chat and its log
local engine_send_all, engine_send_player = core.chat_send_all, core.chat_send_player

function core.chat_send_all(text, ...)
	engine_send_all(text, ...)
	add_message("", plain(text))
end

function core.chat_send_player(name, text, ...)
	engine_send_player(name, text, ...)
	add_message("", plain(text), name)
end

-- Player said something: echo it into our display. Do not return true, so the
-- engine still relays the message to other players; only the display moves.
core.register_on_chat_message(function(name, message)
	add_message(name, message)
end)

core.register_on_joinplayer(function(player)
	player:hud_set_flags({chat = false})
	refresh_player(player)
end)

core.register_on_leaveplayer(function(player)
	local name = player:get_player_name()
	local tid = text_huds[name]
	if tid then
		player:hud_remove(tid)
		text_huds[name] = nil
	end
	local bid = bg_huds[name]
	if bid then
		player:hud_remove(bid)
		bg_huds[name] = nil
	end
	visible[name], hide_gen[name] = nil, nil
	forget_settings(name)
end)

local FORMNAME = "str_chat:config"
local FORM_W, FORM_H = 9.4, 9.35
local FIELD_H = 0.75
local ROW_H = 1.0

local CONFIG_FIELDS = {
	{key = "bg_color", label = "Background color", color = true},
	{key = "text_color", label = "Text color", color = true},
	{key = "user_color", label = "Username color", color = true},
	{key = "max_messages", label = "Max messages"},
	{key = "wrap_width", label = "Wrap width"},
	{key = "font_scale", label = "Font scale"},
}

local function build_config_formspec(settings, status_text, status_color)
	local esc = core.formspec_escape
	local fs = {str_gui.header(FORM_W, FORM_H, "Chat Settings")}
	fs[#fs + 1] = "style_type[label;valign=center]"
	for i, spec in ipairs(CONFIG_FIELDS) do
		local y = str_gui.CONTENT_Y + 0.1 + (i - 1) * ROW_H
		local val = tostring(settings[spec.key])
		fs[#fs + 1] = ("label[0.5,%g;3.6,%g;%s]"):format(y, FIELD_H, esc(spec.label))
		fs[#fs + 1] = str_gui.input_bg(4.3, y, 3.6, FIELD_H)
		fs[#fs + 1] = ("field[4.3,%g;3.6,%g;%s;;%s]"):format(y, FIELD_H, spec.key, esc(val))
		fs[#fs + 1] = ("field_close_on_enter[%s;false]"):format(spec.key)
		if spec.color then
			fs[#fs + 1] = ("box[8.1,%g;0.8,%g;%s]"):format(y, FIELD_H, esc(val))
		end
	end
	if status_text then
		fs[#fs + 1] = ("label[0.5,7.35;8.4,0.55;%s]"):format(esc(core.colorize(status_color, status_text)))
	end
	fs[#fs + 1] = "style_type[label;valign=top]"
	fs[#fs + 1] = "button[0.5,8.0;2.6,0.85;save;Save]"
	fs[#fs + 1] = "button[3.4,8.0;2.6,0.85;reset;Reset]"
	fs[#fs + 1] = "button_exit[6.3,8.0;2.6,0.85;close;Close]"
	return table.concat(fs)
end

local function show_config_gui(name, status_text, status_color)
	core.show_formspec(name, FORMNAME, build_config_formspec(load_settings(name), status_text, status_color))
end

core.register_on_player_receive_fields(function(player, formname, fields)
	if formname ~= FORMNAME then
		return
	end
	local name = player:get_player_name()
	if fields.reset then
		local settings = load_settings(name)
		for k, v in pairs(DEFAULT_SETTINGS) do
			settings[k] = v
		end
		save_settings(name)
		refresh_player(player)
		show_config_gui(name, "Reset to defaults.", str_gui.theme.equipped)
		return true
	end
	if fields.save or fields.key_enter then
		local settings = load_settings(name)
		local updated = {}
		for _, spec in ipairs(CONFIG_FIELDS) do
			local raw = (fields[spec.key] or ""):trim()
			if type(DEFAULT_SETTINGS[spec.key]) == "number" then
				local n, problem = check_number(spec.key, spec.label, tonumber(raw))
				if not n then
					show_config_gui(name, problem, str_gui.theme.danger)
					return true
				end
				updated[spec.key] = n
			else
				if raw == "" then
					show_config_gui(name, spec.label .. " cannot be empty.", str_gui.theme.danger)
					return true
				end
				updated[spec.key] = raw
			end
		end
		for k, v in pairs(updated) do
			settings[k] = v
		end
		save_settings(name)
		refresh_player(player)
		show_config_gui(name, "Saved.", str_gui.theme.equipped)
		return true
	end
	return true
end)

core.register_chatcommand("config", {
	params = "[<key> <value> | list]",
	description = "Open chat settings GUI, or view/change settings from chat",
	func = function(name, param)
		local settings = load_settings(name)
		param = param:trim()
		if param == "" then
			show_config_gui(name)
			return true
		end
		if param == "list" then
			local lines = {"Chat settings:"}
			for k, v in pairs(settings) do
				lines[#lines + 1] = "  " .. k .. " = " .. tostring(v)
			end
			lines[#lines + 1] = "Use /config to open the GUI, or /config <key> <value> to change one."
			return true, table.concat(lines, "\n")
		end
		local key, value = param:match("^(%S+)%s*(.*)$")
		key = key:lower()
		value = value:trim()
		if not DEFAULT_SETTINGS[key] then
			return false, "Unknown setting '" .. key .. "'. Try: bg_color, text_color, user_color, max_messages, wrap_width, font_scale"
		end
		local default = DEFAULT_SETTINGS[key]
		if type(default) == "number" then
			local n, problem = check_number(key, key, tonumber(value))
			if not n then
				return false, problem
			end
			settings[key] = n
		else
			if value == "" then
				return false, "Usage: /config " .. key .. " <value>"
			end
			settings[key] = value
		end
		save_settings(name)
		local player = core.get_player_by_name(name)
		if player then
			refresh_player(player)
		end
		return true, "Chat setting " .. key .. " set to " .. tostring(settings[key])
	end,
})

-- System messages from other mods (or the game itself)
function str_chat.send(name, text)
	add_message(name, text)
end

function str_chat.send_all(text)
	add_message("", text)
end
