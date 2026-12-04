-- Rocket entity: the built rocket column as one mesh, for the launch
str_rocket.ROCKET_ENTITY = "str_rocket:rocket"

-- The rocket's nodes from the bottom cell (site anchor + (0, 1, 0)) up; stage 1 is the first three
str_rocket.ROCKET_COLUMN = {
	"str_rocket:s1_engines", "str_rocket:s1_fuel", "str_rocket:s1_oxidizer",
	"str_rocket:s2_engines", "str_rocket:s2_tanks", "str_rocket:capsule_drive", "str_rocket:capsule_top",
}

-- Meshes, all with the origin at the bottom cell's centre: the whole rocket, stage 1, stage 2 with the capsule,
-- the capsule alone
str_rocket.ROCKET_MESHES = {
	rocket = "str_rocket_rocket.obj",
	stage1 = "str_rocket_stage1.obj",
	upper = "str_rocket_upper.obj",
	capsule = "str_rocket_capsule.obj",
}

-- Mesh units are nodes; attachments to the rocket are scaled by this too
str_rocket.ROCKET_SCALE = 10

core.register_entity(str_rocket.ROCKET_ENTITY, {
	initial_properties = {
		visual = "mesh",
		mesh = str_rocket.ROCKET_MESHES.rocket,
		textures = {"str_rocket_rocket_atlas.png"},
		visual_size = {x = str_rocket.ROCKET_SCALE, y = str_rocket.ROCKET_SCALE},
		backface_culling = true,
		physical = false,
		collide_with_objects = false,
		pointable = false,
		static_save = false,
		collisionbox = {0, 0, 0, 0, 0, 0},
		selectionbox = {0, 0, 0, 0, 0, 0},
	},
})

-- Spawns the rocket entity with its bottom cell at pos; part is a key of ROCKET_MESHES (default the whole rocket)
function str_rocket.spawn_rocket(pos, part)
	local obj = core.add_entity(pos, str_rocket.ROCKET_ENTITY)
	if obj and part and part ~= "rocket" then
		obj:set_properties({mesh = str_rocket.ROCKET_MESHES[part]})
	end
	return obj
end
