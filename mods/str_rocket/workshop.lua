-- The launch workshop: a placed site takes one set of materials at its window, then becomes the two-node building
local theme = str_gui.theme
local esc = core.formspec_escape
local FORM = "str_rocket:workshop"
local BUILT_FORM = "str_rocket:workshop_craft"
local SITE_INTERACT, BUILT_INTERACT = "rocket_workshop_site", "rocket_workshop"
local STRIKE_GAP = 0.25

-- Built workshop crafting window (laid out like the ore refinery)
local WIDTH, HEIGHT = 15, 11.85
local MARGIN = 0.4
local TOP = str_gui.CONTENT_Y
local BATCH = 10
local EPS = 1e-6
local MADE_COLOR = "#b4e8a8"
local GRID_NAME = "workshop"
local GRID_Y, GRID_W, GRID_COLUMNS, NAME_LINES = TOP, 8.2, 4, 2
local GRID_H = HEIGHT - 1 - GRID_Y
local INFO_X = MARGIN + GRID_W + 0.25
local INFO_W = WIDTH - MARGIN - INFO_X
local INFO_PAD = 0.25
local MESSAGE_H = 0.8

local GROUPS = {
	{kind = "workshop", title = "Materials", subtitle = "Workshop material"},
	{kind = "rocket_part", title = "Rocket parts", subtitle = "Rocket part"},
}

local CRAFTS, crafts_by_name = {}, {}
for _, group in ipairs(GROUPS) do
	for _, mat in ipairs(str_materials.list) do
		if mat.kind == group.kind then
			CRAFTS[#CRAFTS + 1] = mat
			crafts_by_name[mat.name] = mat
		end
	end
end

local selected_craft, craft_messages, craft_scroll = {}, {}, {}
-- Players the server opened the crafting window for at their own built workshop; fields from anyone else are ignored
local open_for = {}

-- Taken from shop storage, then the cargo hold
local BUILD_FROM = {
	pine_planks = 24, steel = 20, nickel_steel = 8, bronze = 6, copper_wire = 20, gold_wire = 6,
	platinum_alloy = 4, lens_glass = 2,
}
str_rocket.workshop_from = BUILD_FROM
str_rocket.SITE_INTERACT = SITE_INTERACT
-- Taller than the machine's surface step height (1.1), so it cannot drive onto a site or the workshop
str_rocket.SITE_COLLISION = {type = "fixed", fixed = {{-0.5, -0.5, -0.5, 0.5, 1, 0.5}}}

local NEAR_BOXES = {
	{-15/32, 5/32, -15/32, 15/32, 8/32, 15/32},
	{-13/32, -14/32, -13/32, 15/32, 5/32, 13/32},
	{-1/32, 8/32, -9/32, 6/32, 12/32, -2/32},
	{15/32, -8/32, -8/32, 16/32, -3/32, -3/32},
	{-16/32, -16/32, -16/32, 16/32, -14/32, 16/32},
}
local FAR_BOXES = {
	{-14/32, -8/32, -7/32, 14/32, 8/32, 7/32},
	{-14/32, -6/32, -9/32, 14/32, 6/32, 9/32},
	{-14/32, -4/32, -10/32, 14/32, 4/32, 10/32},
	{-15/32, -5/32, -6/32, 15/32, 5/32, 6/32},
	{-2/32, 8/32, -2/32, 2/32, 11/32, 2/32},
	{-11/32, -14/32, -10/32, -7/32, -8/32, 10/32},
	{7/32, -14/32, -10/32, 11/32, -8/32, 10/32},
	{-16/32, -8/32, -8/32, -14/32, -3/32, -3/32},
	{-16/32, -16/32, -16/32, 16/32, -14/32, 16/32},
}

-- One node per footprint cell, in the same order as the site's cells (-X, then +X)
str_rocket.workshop_nodes = {}
for i, part in ipairs({{"near", NEAR_BOXES}, {"far", FAR_BOXES}}) do
	local name = "str_rocket:support_" .. part[1]
	local prefix = "str_rocket_support_" .. part[1] .. "_"
	core.register_node(name, {
		description = "Launch workshop",
		drawtype = "nodebox",
		node_box = {type = "fixed", fixed = part[2]},
		collision_box = str_rocket.SITE_COLLISION,
		tiles = {prefix .. "top.png", prefix .. "bottom.png", prefix .. "left.png", prefix .. "right.png",
			prefix .. "back.png", prefix .. "front.png"},
		paramtype = "light",
		sunlight_propagates = true,
		pointable = false,
		diggable = false,
		buildable_to = false,
		is_ground_content = false,
		drop = "",
		groups = {not_in_creative_inventory = 1, str_rocket = 1},
		str_interact = BUILT_INTERACT,
	})
	str_rocket.workshop_nodes[i] = name
end

local function held_materials(player)
	local held = str_storage.get(player)
	for material, count in pairs(str_machine.cargo.get(player)) do
		held[material] = (held[material] or 0) + count
	end
	return held
end

local function has_materials(player)
	local held = held_materials(player)
	for material, need in pairs(BUILD_FROM) do
		if (held[material] or 0) < need then
			return false
		end
	end
	return true
end

local function take_materials(player)
	for material, amount in pairs(BUILD_FROM) do
		amount = amount - str_storage.remove(player, material, amount)
		if amount > 0 then
			str_machine.cargo.remove(player, material, amount)
		end
	end
end

-- Whether pos is a cell of the player's own placed launch workshop
local function owns(player, pos)
	local anchor = str_rocket.data(player:get_player_name()).support
	return anchor ~= nil and pos.y == anchor.y and pos.z == anchor.z and (pos.x == anchor.x or pos.x == anchor.x + 1)
end

local function sorted_materials()
	local names = {}
	for material in pairs(BUILD_FROM) do
		names[#names + 1] = material
	end
	table.sort(names)
	return names
end

local function site_form(player)
	local w, x, pad = 8, 0.4, 0.4
	local y = str_gui.CONTENT_Y + 0.2
	local inner_w = w - 2 * x
	local held = held_materials(player)
	local rows = {}
	for i, material in ipairs(sorted_materials()) do
		local need, have = BUILD_FROM[material], held[material] or 0
		local def, short = str_materials.get(material), have < need
		rows[i] = {icon = def.icon, text = ("%d %s"):format(need, def.description), color = short and theme.muted or nil,
			right = tostring(have), right_color = short and theme.danger or nil}
	end
	local rows_y = y + str_gui.INFO_IMAGE + 0.3
	local bottom = rows_y + (#rows + 1) * str_gui.ICON_ROW_H + 0.3 + str_gui.ACTION_H
	local ready = has_materials(player)
	return table.concat({
		str_gui.header(w, bottom + pad, "Launch workshop site"),
		str_gui.info_title(x, y, inner_w, {item = str_rocket.blueprint_items.support},
			"<b><style size=18>Launch workshop</style></b>\nMakes rocket fuel and launch parts once built"),
		str_gui.icon_rows(x, rows_y, inner_w, {"Needs", "Have"}, rows),
		str_gui.action_row(x, bottom, inner_w, ready and "Ready to build" or "Missing materials",
			ready and theme.text or theme.muted, ready and {{"build", "Build"}} or nil),
	})
end

local function desc(material)
	return str_materials.get(material).description
end

local function total(hold, store, material)
	return (hold[material] or 0) + (store[material] or 0)
end

local function can_make_count(mat, hold, store)
	local count = math.huge
	for input, amount in pairs(mat.from) do
		count = math.min(count, math.floor(total(hold, store, input) / amount + EPS))
	end
	return count == math.huge and 0 or count
end

-- Hold first, then storage; returns how many came from each
local function take_craft_input(player, material, count)
	local from_hold = str_machine.cargo.remove(player, material, count)
	local from_storage = 0
	if from_hold < count then
		from_storage = str_storage.remove(player, material, count - from_hold)
	end
	return from_hold, from_storage
end

-- Makes one unit; returns true, or false and the reason. Nothing is used up unless it succeeds.
local function craft_once(player, mat)
	local hold, store = str_machine.cargo.get(player), str_storage.get(player)
	for input, amount in pairs(mat.from) do
		if total(hold, store, input) < amount then
			return false, "Not enough " .. desc(input) .. "."
		end
	end
	-- Inputs first, so storage they leave makes room for the result
	local taken = {}
	for input, amount in pairs(mat.from) do
		local from_hold, from_storage = take_craft_input(player, input, amount)
		taken[input] = {from_hold, from_storage}
	end
	if str_storage.add(player, mat.name, 1) < 1 then
		for input, counts in pairs(taken) do
			str_machine.cargo.add(player, input, counts[1])
			str_storage.add(player, input, counts[2])
		end
		return false, "No room in storage for the result."
	end
	return true
end

-- Makes up to count units; returns the result line
local function craft(player, mat, count)
	local made, reason = 0, nil
	while made < count do
		local ok
		ok, reason = craft_once(player, mat)
		if not ok then
			break
		end
		made = made + 1
	end
	if made == 0 then
		return reason
	end
	str_audio.sfx.play("upgrade_strike", {player = player})
	return ("Made %d %s.%s"):format(made, mat.description, reason and (" Stopped: " .. reason) or "")
end

local function current_craft(player)
	local name = player:get_player_name()
	local mat = crafts_by_name[selected_craft[name] or ""] or CRAFTS[1]
	selected_craft[name] = mat and mat.name
	return mat
end

local function craft_entries(hold, store)
	local entries = {}
	for _, group in ipairs(GROUPS) do
		local header = false
		for _, mat in ipairs(CRAFTS) do
			if mat.kind == group.kind then
				if not header then
					entries[#entries + 1] = {header = group.title}
					header = true
				end
				local have, can_make = total(hold, store, mat.name), can_make_count(mat, hold, store)
				entries[#entries + 1] = {
					id = mat.name, image = mat.icon, label = mat.description,
					tooltip = mat.description, badge = tostring(have), dim = can_make == 0,
					status = "Can make " .. can_make, status_color = can_make == 0 and theme.muted or nil,
				}
			end
		end
	end
	return entries
end

local function info_line(x, y, w, label, value)
	return str_gui.info_text(x, y, w, str_gui.ICON_ROW_H,
		("<style color=%s>%s:</style> %s"):format(theme.muted, esc(label), esc(value)))
end

local function ingredient_rows(x, y, w, mat, hold, store)
	local names = {}
	for input in pairs(mat.from) do
		names[#names + 1] = input
	end
	table.sort(names, function(a, b) return desc(a) < desc(b) end)
	local rows, tips = {}, {}
	local row_h = str_gui.ICON_ROW_H
	for i, input in ipairs(names) do
		local need, have = mat.from[input], total(hold, store, input)
		rows[i] = {icon = str_materials.get(input).icon, text = ("%d %s"):format(need, desc(input)),
			right = tostring(have), right_color = have < need and theme.danger or nil}
		tips[i] = ("tooltip[%g,%g;%g,%g;%s]"):format(x, y + i * row_h, w, row_h,
			esc(("Hold: %d, Storage: %d"):format(hold[input] or 0, store[input] or 0)))
	end
	return str_gui.icon_rows(x, y, w, {"Needs", "Have"}, rows) .. table.concat(tips)
end

local function group_subtitle(kind)
	for _, group in ipairs(GROUPS) do
		if group.kind == kind then
			return group.subtitle
		end
	end
	return "Workshop item"
end

local function craft_info(player, mat, hold, store)
	local name = player:get_player_name()
	local x, y, w = INFO_X + INFO_PAD, GRID_Y + INFO_PAD, INFO_W - 2 * INFO_PAD
	local bottom = GRID_Y + GRID_H - INFO_PAD
	local row_h = str_gui.ICON_ROW_H
	local fs = {
		str_gui.info_title(x, y, w, {image = mat.icon},
			("<b><style size=18>%s</style></b>\n<style color=%s>%s</style>"):format(
			esc(mat.description), theme.muted, esc(group_subtitle(mat.kind)))),
	}
	local top = y + str_gui.INFO_IMAGE + 0.25
	local line = 0
	fs[#fs + 1] = info_line(x, top + line * row_h, w, "Have", tostring(total(hold, store, mat.name)))
	line = line + 1
	fs[#fs + 1] = info_line(x, top + line * row_h, w, "Can make", tostring(can_make_count(mat, hold, store)))
	line = line + 1
	local required = str_rocket.rocket_from[mat.name]
	if required then
		fs[#fs + 1] = info_line(x, top + line * row_h, w, "Required for rocket", tostring(required))
		line = line + 1
	end
	fs[#fs + 1] = ingredient_rows(x, top + line * row_h + 0.3, w, mat, hold, store)

	local buttons_y = bottom - str_gui.ACTION_H
	local message_y = buttons_y - 0.1 - MESSAGE_H
	local message = craft_messages[name]
	if message then
		local made = message:sub(1, 5) == "Made "
		fs[#fs + 1] = str_gui.info_text(x, message_y, w, MESSAGE_H, esc(message), made and MADE_COLOR or theme.danger)
	end
	local button_w = (w - 0.1) / 2
	fs[#fs + 1] = str_gui.action_row(x, bottom, w, nil, nil,
		{{"craft_one", "Craft 1", button_w}, {"craft_ten", ("Craft %d"):format(BATCH), button_w}})
	return table.concat(fs)
end

local function built_form(player)
	local name = player:get_player_name()
	local fs = {str_gui.header(WIDTH, HEIGHT, "Launch workshop")}
	local mat = current_craft(player)
	if not mat then
		fs[#fs + 1] = str_gui.info_text(MARGIN, TOP, WIDTH - 2 * MARGIN, 1.2, esc("Nothing to make here yet."))
		return table.concat(fs)
	end
	local hold, store = str_machine.cargo.get(player), str_storage.get(player)
	fs[#fs + 1] = str_gui.tile_grid({
		x = MARGIN, y = GRID_Y, w = GRID_W, h = GRID_H, name = GRID_NAME, columns = GRID_COLUMNS,
		name_lines = NAME_LINES, scroll = craft_scroll[name], entries = craft_entries(hold, store),
		selected = mat.name,
	})
	fs[#fs + 1] = str_gui.input_bg(INFO_X, GRID_Y, INFO_W, GRID_H)
	fs[#fs + 1] = craft_info(player, mat, hold, store)
	fs[#fs + 1] = ("label[%g,%g;%s]"):format(MARGIN, HEIGHT - 0.45,
		esc("Crafted items go straight to your mechanic shop storage."))
	return table.concat(fs)
end

local function play_build_strikes(player)
	local name = player:get_player_name()
	str_audio.sfx.play("upgrade_strike", {player = player})
	core.after(STRIKE_GAP, function()
		local p = core.get_player_by_name(name)
		if p then
			str_audio.sfx.play("upgrade_strike", {player = p})
		end
	end)
end

-- A soft burst of dust pushed out from each cell
function str_rocket.build_burst(list)
	for _, pos in ipairs(list) do
		core.add_particlespawner({
			amount = 40,
			time = 0.25,
			pos = {min = vector.offset(pos, -0.5, -0.5, -0.5), max = vector.offset(pos, 0.5, 0.4, 0.5)},
			vel = {min = vector.new(-1.5, 0.5, -1.5), max = vector.new(1.5, 2.5, 1.5)},
			attract = {kind = "point", strength = {min = -2, max = -3}, origin = vector.offset(pos, 0, -0.5, 0)},
			drag = vector.new(1.5, 1.5, 1.5),
			acc = vector.new(0, -0.8, 0),
			exptime = {min = 1, max = 1.8},
			size = {min = 3, max = 6},
			texture = {name = "str_machine_puff.png^[multiply:#b5a68a", blend = "alpha",
				alpha_tween = {0.9, 0}, scale_tween = {0.6, 1.6}},
		})
	end
end

local function build(player)
	local name = player:get_player_name()
	local d = str_rocket.data(name)
	if not d.support or d.support_built or not has_materials(player) then
		return
	end
	take_materials(player)
	d.support_built = true
	str_rocket.save(name)
	str_rocket.restore("support", d.support, str_rocket.workshop_nodes)
	str_rocket.build_burst({d.support, vector.offset(d.support, 1, 0, 0)})
	play_build_strikes(player)
	str_utils.show_popup(name, "Launch workshop built", 3)
end

local function open(formname, form)
	return function(player, pos)
		local name = player:get_player_name()
		if not owns(player, pos) then
			str_utils.show_popup(name, "This launch workshop belongs to someone else", 2, true)
			return
		end
		open_for[name] = formname
		core.show_formspec(name, formname, form(player))
	end
end

str_interact.register(SITE_INTERACT, {label = "Launch workshop site", on_use = open(FORM, site_form)})
str_interact.register(BUILT_INTERACT, {label = "Launch workshop", on_use = open(BUILT_FORM, built_form)})

core.register_on_player_receive_fields(function(player, formname, fields)
	local name = player:get_player_name()
	if formname == FORM then
		if open_for[name] ~= FORM then
			return true
		end
		if fields.quit then
			open_for[name] = nil
		end
		if fields.build then
			open_for[name] = nil
			core.close_formspec(player:get_player_name(), FORM)
			build(player)
		end
		return true
	end
	if formname ~= BUILT_FORM then
		return
	end
	if open_for[name] ~= BUILT_FORM or not str_rocket.data(name).support_built then
		return true
	end
	local scroll = str_gui.tile_scroll(fields, GRID_NAME)
	if scroll then
		craft_scroll[name] = scroll
	end
	if fields.quit then
		open_for[name] = nil
		return true
	end
	local mat = current_craft(player)
	local hold, store = str_machine.cargo.get(player), str_storage.get(player)
	local clicked = str_gui.tile_clicked(fields, GRID_NAME, craft_entries(hold, store))
	if clicked and clicked ~= selected_craft[name] then
		selected_craft[name], craft_messages[name] = clicked, nil
	elseif mat and (fields.craft_one or fields.craft_ten) then
		craft_messages[name] = craft(player, mat, fields.craft_ten and BATCH or 1)
	end
	core.show_formspec(name, BUILT_FORM, built_form(player))
	return true
end)

core.register_on_leaveplayer(function(player)
	local name = player:get_player_name()
	selected_craft[name], craft_messages[name], craft_scroll[name], open_for[name] = nil, nil, nil, nil
end)
