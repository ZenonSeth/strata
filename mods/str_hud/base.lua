local BORDER = 2
local BG_COLOR = "#202020"
local TEXT_COLOR = 0xFFFFFF
local Z_BG, Z_FILL, Z_TICK, Z_TEXT = 0, 1, 2, 3
local TICK, TICK_CENTER = "str_utils_bar_tick.png", 1

-- id -> {kind = "bar" or "text", def = ...}
local elements = {}
-- player name -> id -> latest pushed data, kept whatever the mode is
local model = {}
-- player name -> id -> {ids = {hud ids}, fill/text = hud id, px = filled width, label = s}
local shown = {}

-- def: {color = ColorString, width, height (px), offset = {x, y} from bottom center,
-- mode = only shown in this mode (default: always),
-- decimal = show one decimal in the label while max is 100 or less, size = label font multiplier}
function str_hud.register_bar(id, def)
	elements[id] = {kind = "bar", def = def}
end

-- def: {position = {x, y} screen anchor, offset = {x, y} px, size = font multiplier,
-- color = 0xRRGGBB, mode = only shown in this mode (default: always),
-- align = "right" keeps the right edge fixed at the anchor (default: centered),
-- background = {color = ColorString, padding = {x, y} px} for a rectangle behind the text,
-- mono = true for a monospace font}; labels may have several lines and core.colorize escapes
function str_hud.register_text(id, def)
	elements[id] = {kind = "text", def = def}
end

-- def: {height = px, color = ColorString, mode = optional}; a full-width bar along the top of the screen
function str_hud.register_strip(id, def)
	elements[id] = {kind = "strip", def = def}
end

local function visible(player, element)
	local mode = element.def.mode
	return mode == nil or mode == str_mode.get(player)
end

local function create_bar(player, def)
	local anchor = {x = 0.5, y = 1}
	local w, h, off = def.width, def.height, def.offset
	local bg = player:hud_add({
		type = "image", position = anchor, offset = off, z_index = Z_BG,
		text = "[fill:" .. (w + 2 * BORDER) .. "x" .. (h + 2 * BORDER) .. ":" .. BG_COLOR,
		scale = {x = 1, y = 1}, alignment = {x = 0, y = 0},
	})
	local fill = player:hud_add({
		type = "image", position = anchor, z_index = Z_FILL,
		offset = {x = off.x - w / 2, y = off.y},
		text = "", scale = {x = 0, y = 1}, alignment = {x = 1, y = 0},
	})
	local text = player:hud_add({
		type = "text", position = anchor, offset = off, z_index = Z_TEXT,
		text = "", number = TEXT_COLOR, alignment = {x = 0, y = 0},
		size = def.size and {x = def.size, y = 0} or nil,
	})
	return {ids = {bg, fill, text}, fill = fill, text = text}
end

-- The engine cannot measure text, so the background size is estimated from the label length
local CHAR_WIDTH = 9
local LINE_HEIGHT = 20
local DEFAULT_BACKGROUND = "#00000099"
local DEFAULT_PADDING = {x = 10, y = 6}

local function background_scale(def, label)
	if label == "" then
		return {x = 0, y = 0}
	end
	local size = def.size or 1
	local padding = def.background.padding or DEFAULT_PADDING
	local longest, lines = 0, 0
	for line in (core.strip_colors(label) .. "\n"):gmatch("(.-)\n") do
		longest, lines = math.max(longest, #line), lines + 1
	end
	return {
		x = longest * CHAR_WIDTH * size + 2 * padding.x,
		y = lines * LINE_HEIGHT * size + 2 * padding.y,
	}
end

local function create_text(player, def, label)
	local ids = {}
	local background
	local halign = def.align
	local halign_x
	if halign == "right" then
		halign_x = -1
	elseif halign == "left" then
		halign_x = 1
	else
		halign_x = 0 -- centre
	end

	local valign = def.valign
	local valign_y
	if valign == "top" then
		valign_y = 1
	elseif valign == "bottom" then
		valign_y = -1
	else
		valign_y = 0 -- centre
	end

	local alignment = {x = halign_x, y = valign_y}
	local text_offset = def.offset
	if halign == "right" and def.background then
		local padding = def.background.padding or DEFAULT_PADDING
		text_offset = {x = def.offset.x - padding.x, y = def.offset.y}
	end
	if def.background then
		background = player:hud_add({
			type = "image", position = def.position, offset = def.offset, z_index = Z_BG,
			text = "[fill:1x1:" .. (def.background.color or DEFAULT_BACKGROUND),
			scale = background_scale(def, label), alignment = alignment,
		})
		ids[1] = background
	end
	local hud = player:hud_add({
		type = "text", position = def.position, offset = text_offset,
		size = {x = def.size or 1, y = 0}, number = def.color or TEXT_COLOR,
		alignment = alignment, text = label, z_index = Z_TEXT, style = def.mono and 4 or 0,
	})
	ids[#ids + 1] = hud
	return {ids = ids, text = hud, background = background, label = label}
end

-- Rounds up, so the label only reads 0 when empty
local function bar_label(value, max, decimal)
	if not decimal or max > 100 then
		return math.ceil(value) .. "/" .. math.ceil(max)
	end
	local tenths = math.ceil(value * 10 - 1e-6)
	if tenths <= 0 then
		tenths = 0 -- plain 0, not -0, which formats as "-0.0"
	end
	return string.format("%.1f/%d", tenths / 10, math.ceil(max))
end

-- Groove marks splitting the bar into this many segments (0 or 1 for none)
local function set_ticks(player, view, def, segments)
	for _, hud_id in ipairs(view.tick_ids or {}) do
		player:hud_remove(hud_id)
		for i, other in ipairs(view.ids) do
			if other == hud_id then
				table.remove(view.ids, i)
				break
			end
		end
	end
	view.tick_ids = {}
	local left = def.offset.x - def.width / 2
	for i = 1, segments - 1 do
		local hud_id = player:hud_add({
			type = "image", position = {x = 0.5, y = 1}, z_index = Z_TICK, text = TICK,
			offset = {x = left + math.floor(def.width * i / segments + 0.5) - TICK_CENTER, y = def.offset.y},
			scale = {x = 1, y = def.height / 20}, alignment = {x = 1, y = 0},
		})
		view.tick_ids[i] = hud_id
		view.ids[#view.ids + 1] = hud_id
	end
end

local function hide(player, id)
	local name = player:get_player_name()
	local view = shown[name] and shown[name][id]
	if not view then
		return
	end
	for _, hud_id in ipairs(view.ids) do
		player:hud_remove(hud_id)
	end
	shown[name][id] = nil
end

-- Brings the player's screen in line with the stored data
local function render(player, id)
	local element = elements[id]
	local name = player:get_player_name()
	if element.kind == "strip" then
		shown[name] = shown[name] or {}
		if visible(player, element) and not shown[name][id] then
			local def = element.def
			shown[name][id] = {ids = {player:hud_add({
				type = "image", position = {x = 0, y = 0}, z_index = Z_BG - 1,
				text = "[fill:1x1:" .. def.color,
				scale = {x = -100, y = def.height}, alignment = {x = 1, y = 1},
			})}}
		end
		return
	end
	local data = model[name] and model[name][id]
	if not data or not visible(player, element) then
		return
	end
	shown[name] = shown[name] or {}
	local view = shown[name][id]
	if element.kind == "text" then
		if not view then
			shown[name][id] = create_text(player, element.def, data.label)
		elseif data.label ~= view.label then
			view.label = data.label
			player:hud_change(view.text, "text", data.label)
			if view.background then
				player:hud_change(view.background, "scale", background_scale(element.def, data.label))
			end
		end
		return
	end
	if data.hidden then
		hide(player, id)
		return
	end
	if not view then
		view = create_bar(player, element.def)
		shown[name][id] = view
	end
	-- The bar length is value / max; max only changes the label
	local fraction = data.max > 0 and math.max(0, math.min(data.value / data.max, 1)) or 0
	local label = data.label or bar_label(data.value, data.max, element.def.decimal)
	local text_color = data.text_color or TEXT_COLOR
	if text_color ~= (view.text_color or TEXT_COLOR) then
		view.text_color = text_color
		player:hud_change(view.text, "number", text_color)
	end
	local style = data.bold and 1 or 0
	if style ~= (view.style or 0) then
		view.style = style
		player:hud_change(view.text, "style", style)
	end
	-- Crop the texture to whole pixels instead of scaling, so the stripes do not squash
	local def = element.def
	local px = math.floor(def.width * fraction + 0.5)
	if px ~= view.px then
		view.px = px
		if px > 0 then
			player:hud_change(view.fill, "text", str_utils.bar_fill(def.color, px, def.height))
		end
		player:hud_change(view.fill, "scale", {x = px > 0 and 1 or 0, y = 1})
	end
	if label ~= view.label then
		view.label = label
		player:hud_change(view.text, "text", label)
	end
	local ticks = data.ticks or 0
	if ticks ~= (view.ticks or 0) then
		view.ticks = ticks
		set_ticks(player, view, def, ticks)
	end
end

local function store(player, id, kind, data)
	local element = elements[id]
	if not element or element.kind ~= kind then
		return
	end
	local name = player:get_player_name()
	model[name] = model[name] or {}
	model[name][id] = data
	render(player, id)
end

-- opts: label replaces the default "value/max" text; text_color = 0xRRGGBB and bold for the label;
-- hidden removes the bar until it is set again without it; ticks = n splits it into n segments with groove marks
function str_hud.set_bar(player, id, value, max, opts)
	opts = opts or {}
	store(player, id, "bar", {value = value, max = max, label = opts.label, text_color = opts.text_color,
		bold = opts.bold, hidden = opts.hidden, ticks = opts.ticks})
end

function str_hud.set_text(player, id, label)
	store(player, id, "text", {label = label})
end

str_mode.register_on_change(function(player)
	for id, element in pairs(elements) do
		if visible(player, element) then
			render(player, id)
		else
			hide(player, id)
		end
	end
end)

core.register_on_joinplayer(function(player)
	player:hud_set_flags({basic_debug = false})
	player:hud_set_hotbar_image("str_hud_hotbar.png")
	player:hud_set_hotbar_selected_image("str_hud_hotbar_selected.png")
	for id, element in pairs(elements) do
		if element.kind == "strip" then
			render(player, id)
		end
	end
end)

core.register_on_leaveplayer(function(player)
	local name = player:get_player_name()
	model[name] = nil
	shown[name] = nil
end)
