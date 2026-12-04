-- Rocket site stage-build window: pay materials stage by stage, each on a timer.
local FORM = "str_rocket:site_build"
local WIDTH, HEIGHT = 11, 11.5
local MARGIN = 0.4
local TOP = str_gui.CONTENT_Y
local theme = str_gui.theme
local esc = core.formspec_escape

local stages = str_rocket.stages
local stage_count = #stages

-- Player meta: which stage the player is viewing in the window
local VIEW_STAGE_META = "str_rocket:site_view_stage"

-- Players the server opened the window for at their own site; fields from anyone else are ignored
local open_for = {}

-- Whether every stage is complete and none is building, so the rocket can launch
local function ready_to_launch(player)
	local name = player:get_player_name()
	return str_rocket.data(name).site ~= nil and str_rocket.current_stage_index(name) > stage_count
		and not str_rocket.building_get(player)
end

local function max_unlocked_stage(name)
	return math.min(str_rocket.current_stage_index(name), stage_count)
end

local function get_view_stage(player)
	local max_stage = max_unlocked_stage(player:get_player_name())
	local raw = player:get_meta():get_string(VIEW_STAGE_META)
	local v = raw ~= "" and tonumber(raw) or nil
	if not v or v < 1 or v > max_stage then
		v = max_stage
	end
	return v
end

local function set_view_stage(player, v)
	player:get_meta():set_string(VIEW_STAGE_META, tostring(v))
end

-- Have amount for a material (storage + cargo, like held_materials in workshop.lua)
local function have_material(player, material)
	local store = str_storage.get(player)
	local hold = str_machine.cargo.get(player)
	return (store[material] or 0) + (hold[material] or 0)
end

-- Have amount for a part (storage only; parts are crafted items kept in storage)
local function have_part(player, part)
	return (str_storage.get(player)[part] or 0)
end

-- Take all build costs: materials from storage then cargo, parts from storage
local function take_build_costs(player, stage)
	for material, amount in pairs(stage.materials) do
		local removed = str_storage.remove(player, material, amount)
		if removed < amount then
			str_machine.cargo.remove(player, material, amount - removed)
		end
	end
	for part, amount in pairs(stage.parts) do
		str_storage.remove(player, part, amount)
	end
end

-- Whether all costs for this stage are met
local function costs_met(player, stage)
	for material, amount in pairs(stage.materials) do
		if have_material(player, material) < amount then
			return false
		end
	end
	for part, amount in pairs(stage.parts) do
		if have_part(player, part) < amount then
			return false
		end
	end
	return true
end

local CARD_COLS = 4
local CARD_GAP = 0.15
local CARD_H = 1.8
local CARD_ICON = 0.78

local function stage_items(player, stage)
	local store = str_storage.get(player)
	local hold = str_machine.cargo.get(player)
	local items = {}

	local mat_names = {}
	for material in pairs(stage.materials) do
		mat_names[#mat_names + 1] = material
	end
	table.sort(mat_names)
	for _, material in ipairs(mat_names) do
		local def = str_materials.get(material)
		local in_store = store[material] or 0
		local in_hold = hold[material] or 0
		items[#items + 1] = {
			icon = def.icon,
			description = def.description,
			need = stage.materials[material],
			have = in_store + in_hold,
			tooltip = ("%s\nHold: %d, Storage: %d"):format(def.description, in_hold, in_store),
		}
	end

	local part_names = {}
	for part in pairs(stage.parts) do
		part_names[#part_names + 1] = part
	end
	table.sort(part_names)
	for _, part in ipairs(part_names) do
		local def = str_materials.get(part)
		local in_store = store[part] or 0
		items[#items + 1] = {
			icon = def.icon,
			description = def.description,
			need = stage.parts[part],
			have = in_store,
			tooltip = ("%s\nStorage: %d"):format(def.description, in_store),
		}
	end

	return items
end

local function site_build_form(player)
	local name = player:get_player_name()
	local max_stage = max_unlocked_stage(name)
	local view = get_view_stage(player)
	local stage = stages[view]
	local d = str_rocket.data(name)
	local completed = d.stages or {}
	local building = str_rocket.building_get(player)
	local is_current = view == str_rocket.current_stage_index(name)
	local is_building = building and building.stage_index == view
	local is_done = completed[stage.name] ~= nil

	local fs = {str_gui.header(WIDTH, HEIGHT, "Rocket site")}

	-- Stage title
	local title_y = TOP
	local title_h = 0.7
	fs[#fs + 1] = str_gui.info_text(MARGIN, title_y, WIDTH - 2 * MARGIN, title_h,
		("<b><style size=18>%s</style></b>"):format(esc(stage.description)), theme.text, "center")

	-- Stage image
	local img_size = 3.6
	local img_x = (WIDTH - img_size) / 2
	local img_y = title_y + title_h + 0.25
	local tex = ("str_rocket_stage_%s.png"):format(stage.name)
	fs[#fs + 1] = ("image[%g,%g;%g,%g;%s]"):format(img_x, img_y, img_size, img_size, esc(tex))

	-- Material & part cards
	local items = stage_items(player, stage)
	local cards_y = img_y + img_size + 0.25
	local row_w = WIDTH - 2 * MARGIN
	local card_w = (row_w - (CARD_COLS - 1) * CARD_GAP) / CARD_COLS
	local rows = math.ceil(#items / CARD_COLS)

	for row = 0, rows - 1 do
		local first = row * CARD_COLS + 1
		local count = math.min(CARD_COLS, #items - first + 1)
		local used_w = count * card_w + (count - 1) * CARD_GAP
		local start_x = MARGIN + (row_w - used_w) / 2
		local cy = cards_y + row * (CARD_H + CARD_GAP)
		for col = 0, count - 1 do
			local item = items[first + col]
			local cx = start_x + col * (card_w + CARD_GAP)
			local short = item.have < item.need
			local ix = cx + (card_w - CARD_ICON) / 2
			local iy = cy + 0.1
			fs[#fs + 1] = ("image[%g,%g;%g,%g;str_gui_slot.png;1]"):format(cx, cy, card_w, CARD_H)
			fs[#fs + 1] = ("image[%g,%g;%g,%g;%s]"):format(ix, iy, CARD_ICON, CARD_ICON, esc(item.icon))
			fs[#fs + 1] = ("hypertext[%g,%g;%g,0.52;;<global margin=0 halign=center valign=middle color=%s size=12>%s]"):format(
				cx + 0.06, iy + CARD_ICON + 0.02, card_w - 0.12, short and theme.muted or theme.text, esc(item.description))
			fs[#fs + 1] = ("hypertext[%g,%g;%g,0.36;;<global margin=0 halign=center valign=middle color=%s size=13><b>%d / %d</b>]"):format(
				cx + 0.06, cy + CARD_H - 0.42, card_w - 0.12, short and theme.danger or theme.text, item.have, item.need)
			fs[#fs + 1] = ("tooltip[%g,%g;%g,%g;%s]"):format(cx, cy, card_w, CARD_H, esc(item.tooltip))
		end
	end

	local bottom = HEIGHT - MARGIN - str_gui.ACTION_H
	local nav_w = 1.5
	local center_x = MARGIN + nav_w + 0.2
	local center_w = WIDTH - 2 * MARGIN - 2 * nav_w - 0.4

	if view > 1 then
		fs[#fs + 1] = ("button[%g,%g;%g,%g;prev_stage;< Prev]"):format(MARGIN, bottom, nav_w, str_gui.ACTION_H)
	end
	if view < max_stage then
		fs[#fs + 1] = ("button[%g,%g;%g,%g;next_stage;Next >]"):format(WIDTH - MARGIN - nav_w, bottom, nav_w, str_gui.ACTION_H)
	end

	-- Build button / timer / status
	if is_building then
		local build_stage = stages[building.stage_index]
		local remaining = math.max(0, building.started + build_stage.duration - os.time())
		local mins = math.floor(remaining / 60)
		local secs = remaining % 60
		fs[#fs + 1] = str_gui.info_text(center_x, bottom, center_w, str_gui.ACTION_H,
			("Building... %02d:%02d remaining"):format(mins, secs), theme.muted, "center")
	elseif ready_to_launch(player) then
		fs[#fs + 1] = ("button[%g,%g;2.5,%g;launch;Launch!]"):format((WIDTH - 2.5) / 2, bottom, str_gui.ACTION_H)
	elseif is_done then
		fs[#fs + 1] = str_gui.info_text(center_x, bottom, center_w, str_gui.ACTION_H, "<b>Completed</b>", "#b4e8a8", "center")
	elseif is_current and costs_met(player, stage) then
		fs[#fs + 1] = ("button[%g,%g;2.5,%g;build_stage;Build]"):format((WIDTH - 2.5) / 2, bottom, str_gui.ACTION_H)
	else
		fs[#fs + 1] = str_gui.info_text(center_x, bottom, center_w, str_gui.ACTION_H,
			"Gather materials to build.", theme.muted, "center")
	end

	return table.concat(fs)
end

function str_rocket.show_site_build(player)
	local name = player:get_player_name()
	open_for[name] = true
	core.show_formspec(name, FORM, site_build_form(player))
end

core.register_on_player_receive_fields(function(player, formname, fields)
	if formname ~= FORM then
		return
	end
	local name = player:get_player_name()
	if not open_for[name] then
		return true
	end
	if fields.quit then
		open_for[name] = nil
		return true
	end

	if fields.prev_stage then
		local view = get_view_stage(player)
		if view > 1 then
			set_view_stage(player, view - 1)
		end
		core.show_formspec(name, FORM, site_build_form(player))
		return true
	end
	if fields.next_stage then
		local view = get_view_stage(player)
		if view < max_unlocked_stage(name) then
			set_view_stage(player, view + 1)
		end
		core.show_formspec(name, FORM, site_build_form(player))
		return true
	end

	if fields.build_stage then
		local view = get_view_stage(player)
		local stage = stages[view]
		if view ~= str_rocket.current_stage_index(name) or str_rocket.building_get(player)
				or not costs_met(player, stage) then
			return true
		end
		take_build_costs(player, stage)
		str_rocket.building_set(player, view, os.time())
		str_rocket.apply_site(player)
		open_for[name] = nil
		core.close_formspec(name, FORM)
		str_utils.show_popup(name, ("Build started: %s"):format(stage.description), 3)
		return true
	end

	if fields.launch then
		if not ready_to_launch(player) then
			return true
		end
		open_for[name] = nil
		core.close_formspec(name, FORM)
		local site = str_rocket.data(name).site
		local ok, err = str_rocket.play_launch(player, vector.offset(site, 0, 1, 0), {
			on_end = str_rocket.apply_site,
		})
		if not ok then
			str_utils.show_popup(name, err, 3, true)
		end
		return true
	end

	return true
end)

-- Globalstep: complete builds whose timer has elapsed
local tick = 0
core.register_globalstep(function(dtime)
	tick = tick + dtime
	if tick < 1 then
		return
	end
	tick = 0
	local now = os.time()
	for _, player in ipairs(core.get_connected_players()) do
		local name = player:get_player_name()
		local building = str_rocket.building_get(player)
		if building then
			local stage = stages[building.stage_index]
			if stage and now >= building.started + stage.duration then
				str_rocket.complete_stage(name, stage.name)
				str_rocket.building_clear(player)
				str_rocket.apply_site(player)
				str_utils.show_popup(name, ("Stage complete: %s"):format(stage.description), 3)
			end
		end
	end
end)

core.register_on_leaveplayer(function(player)
	open_for[player:get_player_name()] = nil
end)
