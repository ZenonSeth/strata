-- Rocket site build nodes (pad, tower, rocket, scaffold) and the layout of a player's site by stage
local SHAPES = dofile(str_rocket.modpath .. "/site_shapes.lua")
local SCAFFOLD = "str_rocket:scaffold"
local FULL = {type = "fixed", fixed = {{-0.5, -0.5, -0.5, 0.5, 0.5, 0.5}}}

-- Pad and scaffold use the fence's taller collision box, so the machine cannot step up onto the site
for name, boxes in pairs(SHAPES) do
	local prefix = "str_rocket_" .. name
	core.register_node("str_rocket:" .. name, {
		description = "Rocket site",
		drawtype = "nodebox",
		node_box = {type = "fixed", fixed = boxes},
		collision_box = (name:sub(1, 4) == "pad_" or name == "scaffold") and str_rocket.SITE_COLLISION or FULL,
		tiles = {prefix .. "_top.png", prefix .. "_bottom.png", prefix .. "_left.png",
			prefix .. "_right.png", prefix .. "_back.png", prefix .. "_front.png"},
		paramtype = "light",
		paramtype2 = "facedir",
		sunlight_propagates = true,
		pointable = false,
		diggable = false,
		buildable_to = false,
		is_ground_content = false,
		drop = "",
		groups = {not_in_creative_inventory = 1, str_rocket = 1},
		str_interact = str_rocket.SITE_BUILD_INTERACT,
	})
end

-- Pad cells {x, z, node, facedir}: the corner faces -X/-Z, the trench edge -Z, the side edges -X when unturned
local PAD = {
	{0, 0, "pad_centre", 0},
	{-1, -1, "pad_corner", 0}, {-1, 1, "pad_corner", 1}, {1, 1, "pad_corner", 2}, {1, -1, "pad_corner", 3},
	{0, -1, "pad_edge_trench", 0}, {0, 1, "pad_edge_trench", 2},
	{-1, 0, "pad_edge_tower", 0}, {1, 0, "pad_edge_side", 2},
}
local TOWER = {"tower_base", "tower_arm_near", "tower_mid", "tower_mid", "tower_arm_far", "tower_arm_far", "tower_top"}

-- stage name -> list of {x, y, z, node, facedir} offsets from the site anchor (the fence layer)
local STAGE_CELLS = {pad = {}, tower = {}, stage_1 = {}, stage_2 = {}, capsule = {}}
for _, c in ipairs(PAD) do
	table.insert(STAGE_CELLS.pad, {c[1], 0, c[2], c[3], c[4]})
end
for i, node in ipairs(TOWER) do
	table.insert(STAGE_CELLS.tower, {-1, i, 0, node, 0})
end
for i, node in ipairs({"s1_engines", "s1_fuel", "s1_oxidizer"}) do
	table.insert(STAGE_CELLS.stage_1, {0, i, 0, node, 0})
end
for i, node in ipairs({"s2_engines", "s2_tanks"}) do
	table.insert(STAGE_CELLS.stage_2, {0, 3 + i, 0, node, 0})
end
for i, node in ipairs({"capsule_drive", "capsule_top"}) do
	table.insert(STAGE_CELLS.capsule, {0, 5 + i, 0, node, 0})
end

local function set(pos, name, param2)
	local cur = core.get_node(pos)
	if cur.name ~= name or cur.param2 ~= param2 then
		core.set_node(pos, {name = name, param2 = param2})
	end
end

-- Places the player's site as far as it is built: done stages, scaffold for the one being built, else the fence
function str_rocket.apply_site(player)
	local name = player:get_player_name()
	local d = str_rocket.data(name)
	local anchor = d.site
	if not anchor then
		return
	end
	core.load_area(vector.offset(anchor, -2, -1, -2), vector.offset(anchor, 2, 8, 2))
	local building = str_rocket.building_get(player)
	for i, stage in ipairs(str_rocket.stages) do
		local done = str_rocket.stage_completed(name, stage.name)
		local scaffold = not done and building and building.stage_index == i
		if stage.name == "pad" and not done and not scaffold then
			str_rocket.restore("site", anchor)
		elseif done or scaffold then
			for _, c in ipairs(STAGE_CELLS[stage.name] or {}) do
				local pos = vector.offset(anchor, c[1], c[2], c[3])
				if done then
					set(pos, "str_rocket:" .. c[4], c[5])
				else
					set(pos, SCAFFOLD, 0)
				end
			end
		end
	end
end
