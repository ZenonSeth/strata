-- Invisible hand when wielding nothing
core.override_item("", {
	wield_image = "blank.png",
	wield_scale = {x = 0, y = 0, z = 0},
})

-- The vehicle's hand points at nothing (range 0); items with their own range still point
local VEHICLE_HAND = "str_foot:vehicle_hand"
core.register_craftitem(VEHICLE_HAND, {
	description = "Machine hand",
	inventory_image = "blank.png",
	wield_image = "blank.png",
	wield_scale = {x = 0, y = 0, z = 0},
	range = 0,
	stack_max = 1,
	groups = {not_in_creative_inventory = 1},
})

-- The engine uses an item in the "hand" list as the player's hand; empty on foot leaves the normal one
local function update_hand(player, mode)
	local inv = player:get_inventory()
	inv:set_size("hand", 1)
	inv:set_stack("hand", 1, mode == "foot" and "" or VEHICLE_HAND)
end

local PHYSICS_SPEED = 1.15

-- In the vehicle the body is hidden from others. Zero size, as the engine resends players with
-- is_visible forced on; a nametag color with alpha 0 removes the nametag
local function update_body(player, mode)
	local on_foot = mode == "foot"
	local size = on_foot and 1 or 0
	player:set_properties({visual_size = {x = size, y = size, z = size}})
	player:set_nametag_attributes({color = {a = on_foot and 255 or 0, r = 255, g = 255, b = 255}})
	update_hand(player, mode)
end

core.register_on_joinplayer(function(player)
	player:set_physics_override({speed = PHYSICS_SPEED})
	local mesh, textures = str_foot.get_model(str_foot.get_look(player))
	player:set_properties({
		visual = "mesh",
		mesh = mesh,
		textures = textures,
		-- Players default to no culling, which shows the inside of the hair shell
		backface_culling = true,
		eye_height = 1.62,
	})
	update_body(player, str_mode.get(player))
end)

str_mode.register_on_change(update_body)

-- On foot: normal first person, regular player controls
str_mode.register_mode("foot", {
	on_enter = function(player)
		player:set_camera({mode = "first"})
		player:hud_set_flags({wielditem = false, crosshair = true, hotbar = true})
		str_audio.music.play(player, "foot")
	end,
})
