-- Detect mode: highlights nearby nodes of one found ore or gem in the machine's slice
local FORMNAME = "str_scanner:detect"
local META_TARGET, META_ON = "str_scanner:target", "str_scanner:detect"
local RADIUS = 30
local MAX_SHOWN = 40
local SCAN_INTERVAL = 1.5
-- Each pulse starts up to this late, well inside one scan
local JITTER = 0.4
local TEXTURE = "str_scanner_highlight.png^[multiply:#a8ecff"
-- The slice camera looks along +z, so particles leave the front face towards -z
local TOWARD_CAMERA = vector.new(0, 0, -1.6)
-- Far enough in front that the ore overlay cannot draw over the particle
local FACE_OFFSET = -0.8

local WIDTH, HEIGHT = 9, 8
local MARGIN = 0.4
local GRID_NAME = "minerals"
local GRID_Y = str_gui.CONTENT_Y
local GRID_H = HEIGHT - GRID_Y - str_gui.ACTION_H - 0.6
local esc = core.formspec_escape

local KINDS = {ore = true, gem = true}

-- material name -> node names holding it, built once all nodes are registered
local nodes_of = {}
core.register_on_mods_loaded(function()
	for name, def in pairs(core.registered_nodes) do
		local mat = def.str_material and def.liquidtype == "none" and str_materials.get(def.str_material)
		if mat and KINDS[mat.kind] then
			nodes_of[mat.name] = nodes_of[mat.name] or {}
			table.insert(nodes_of[mat.name], name)
		end
	end
end)

-- player name -> grid scroll
local scrolls = {}

local function target(player)
	local meta = player:get_meta()
	local name = meta:get_string(META_TARGET)
	return name ~= "" and nodes_of[name] and str_recipes.has_found(player, name) and name or nil
end

local function is_on(player)
	return player:get_meta():get_string(META_ON) == "1"
end

local function entries(player)
	local list = {}
	for _, def in ipairs(str_materials.list) do
		if KINDS[def.kind] and nodes_of[def.name] and str_recipes.has_found(player, def.name) then
			list[#list + 1] = {id = def.name, image = def.icon, label = def.description}
		end
	end
	return list
end

local function build(player)
	local name = player:get_player_name()
	local fs = {str_gui.header(WIDTH, HEIGHT, "Scanner")}
	local list = entries(player)
	local w = WIDTH - 2 * MARGIN
	if #list == 0 then
		fs[#fs + 1] = ("label[%g,%g;%s]"):format(MARGIN, GRID_Y + 0.4,
			esc("Collect an ore or gem first, then the scanner can detect it."))
		return table.concat(fs)
	end
	local chosen = target(player)
	fs[#fs + 1] = str_gui.tile_grid({
		x = MARGIN, y = GRID_Y, w = w, h = GRID_H, name = GRID_NAME, columns = 5, name_lines = 2,
		scroll = scrolls[name], entries = list, selected = chosen,
	})
	local on = is_on(player)
	local status = chosen and ("Shows %s within %d nodes. Needs fuel.")
		:format(str_materials.get(chosen).description, RADIUS) or "Pick an ore or gem to detect."
	fs[#fs + 1] = str_gui.action_row(MARGIN, HEIGHT - MARGIN, w, status, nil,
		{{"toggle", on and "Detect: On" or "Detect: Off", 2.4}})
	return table.concat(fs)
end

function str_scanner.show_detect(player)
	core.show_formspec(player:get_player_name(), FORMNAME, build(player))
end

core.register_on_player_receive_fields(function(player, formname, fields)
	if formname ~= FORMNAME then
		return
	end
	local name = player:get_player_name()
	local scroll = str_gui.tile_scroll(fields, GRID_NAME)
	if scroll then
		scrolls[name] = scroll
	end
	if fields.quit then
		return
	end
	local meta = player:get_meta()
	local clicked = str_gui.tile_clicked(fields, GRID_NAME, entries(player))
	if clicked then
		meta:set_string(META_TARGET, clicked)
	elseif fields.toggle then
		meta:set_string(META_ON, is_on(player) and "" or "1")
	else
		return
	end
	str_scanner.detect_scan(player)
	str_scanner.show_detect(player)
end)

-- Matching nodes in the machine's slice within RADIUS, nearest first
local function find(machine_pos, nodes)
	local c = vector.round(machine_pos)
	local found = core.find_nodes_in_area(vector.offset(c, -RADIUS, -RADIUS, 0),
		vector.offset(c, RADIUS, RADIUS, 0), nodes)
	local list = {}
	for _, pos in ipairs(found) do
		local d = (pos.x - c.x) ^ 2 + (pos.y - c.y) ^ 2
		if d <= RADIUS * RADIUS then
			list[#list + 1] = {pos = pos, d = d}
		end
	end
	table.sort(list, function(a, b) return a.d < b.d end)
	return list
end

-- One pulse per node; single particles, since a spawner deleted at the next scan can drop unspawned ones
function str_scanner.detect_scan(player)
	local material = is_on(player) and target(player)
	if not material or str_machine.fuel.is_empty(player) or not str_scanner.is_active(player) then
		return
	end
	local name = player:get_player_name()
	for i, hit in ipairs(find(str_machine.get_pos(player), nodes_of[material])) do
		if i > MAX_SHOWN then
			break
		end
		local def = {
			playername = name,
			pos = vector.offset(hit.pos, 0, 0, FACE_OFFSET), velocity = TOWARD_CAMERA,
			expirationtime = 1, size = 1.1, glow = 14,
			texture = {name = TEXTURE, alpha_tween = {0.9, 0}, scale_tween = {1, 1.6}},
		}
		core.after(math.random() * JITTER, function()
			local p = core.get_player_by_name(name)
			if p and is_on(p) and str_scanner.is_active(p) then
				core.add_particle(def)
			end
		end)
	end
end

local elapsed = 0
core.register_globalstep(function(dtime)
	elapsed = elapsed + dtime
	if elapsed < SCAN_INTERVAL then
		return
	end
	elapsed = 0
	for _, player in ipairs(core.get_connected_players()) do
		str_scanner.detect_scan(player)
	end
end)

core.register_on_leaveplayer(function(player)
	local name = player:get_player_name()
	scrolls[name] = nil
end)
