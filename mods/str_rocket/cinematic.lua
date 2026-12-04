-- Launch cutscene, timed to the launch music: a camera entity flies shots around the rocket while HUD letterbox
-- bars show the countdown and a launch control log. An empty formspec that cannot be closed keeps the mouse
-- off the look. The rocket column nodes are swapped for the rocket entity, which lifts off, drops stage 1 and
-- climbs into a sky that fades to black. Then a fade to black cuts to the capsule alone in space, where the
-- ending text and the Leave and Go back and play buttons wait.
local CAMERA = "str_rocket:camera"
local FORM = "str_rocket:cinematic"
local MUSIC = "str_rocket_launch"

-- The music's beat grid: beat k starts at FIRST_BEAT + k * BEAT seconds
local BEAT = 1.0814
local FIRST_BEAT = 0.164
local function beat(k)
	return FIRST_BEAT + BEAT * k
end

local T_TILT = beat(8)
local T_ORBIT = beat(16)
local T_IGNITION = beat(24)
local T_LIFTOFF = beat(25)
local T_CLIMB = beat(32)
-- The spike just before the phrase at beat 40, where stage 2 lights
local T_SEPARATION = beat(39.75)
local T_UPPER = beat(40)
local T_DARK = beat(48)
-- Length of the music file
local END_TIME = 56.6
-- The fade to black ends with the music; the cut to space and the ending music follow at once, then the fade in
local T_FADE = 55.35
local T_BLACK = 56.35
local T_SHOWN = T_BLACK + 3

-- Rocket acceleration (nodes/s^2) from each time on
local FLIGHT = {
	{T_LIFTOFF, 0.6},
	{T_CLIMB, 3},
	{T_SEPARATION, 0},
	{T_UPPER, 5},
}
-- Stage 1 after separation: acceleration, sideways drift (nodes/s) and tumble (rad/s)
local STAGE1_ACCEL = -3
local STAGE1_DRIFT = vector.new(1.2, 0, 0)
local STAGE1_TUMBLE = 0.25
-- Seconds of flight ahead of the rocket and stage 1 kept loaded
local LOAD_AHEAD = 1

-- Shots, in nodes from the rocket's axis: a glide in along +X towards the rocket looking at the ground, a tilt up
-- to the rocket, then an arc around the slice side (-Z), which always has something behind the rocket
local GLIDE_FROM, GLIDE_TO = 26, 11
local GLIDE_EYE = 1.8
local GLIDE_PITCH = math.rad(38)
local ORBIT_ANGLE = math.rad(-120)
local ORBIT_RADIUS = 13
local ORBIT_EYE = 1.3
-- Height above the bottom rocket cell that the camera aims at (the rocket is 7 cells tall)
local AIM_HEIGHT = 3
-- From ignition the camera backs off along the arc's end angle to this radius, looking up at the rocket
local GROUND_RADIUS = 18
local GROUND_RISE = 1.5
-- From the climb the camera rides the rocket: this far out along the arc's end angle, this high above its bottom
-- cell, looking down at AIM height so the ground falls away below
local CHASE_DIST = 14
local CHASE_EYE = 7
local CHASE_AIM = 2.5
-- How hard the camera entity is pulled back onto its path, per second
local FOLLOW = 5

-- Launch control log: {beat, text, status}; the text types out on its beat and the status follows
local LOG = {
	{0, "LAUNCH CONTROL ONLINE"},
	{1, "SITE TELEMETRY LINK", "OK"},
	{2, "PAD CLAMPS", "LOCKED"},
	{3, "TOWER UMBILICAL", "CONNECTED"},
	{4, "FUEL TANK PRESSURE", "NOMINAL"},
	{5, "OXIDIZER TANK PRESSURE", "NOMINAL"},
	{6, "STAGE 1 ENGINES", "GO"},
	{7, "STAGE 2 ENGINES", "GO"},
	{8, "CAPSULE LIFE SUPPORT", "GO"},
	{9, "GUIDANCE COMPUTER", "ALIGNED"},
	{10, "PASSENGER MANIFEST", "1 SOFT ONE"},
	{11, "COMPANY CLEARANCE", "NOT REQUIRED"},
	{12, "WEATHER", "CLEAR"},
	{13, "RANGE", "CLEAR"},
	{14, "TERMINAL COUNT", "GO"},
	{15, "ALL SYSTEMS", "GO"},
	{16, "IGNITION SEQUENCE START"},
	{18, "TOWER ARMS", "RETRACTING"},
	{20, "ENGINE CHILLDOWN", "COMPLETE"},
	{22, "INTERNAL POWER", "OK"},
	{23, "MAIN ENGINE START"},
	{24, "IGNITION"},
	{25, "LIFTOFF"},
	{26, "TOWER", "CLEAR"},
	{28, "TRAJECTORY", "NOMINAL"},
	{30, "THROTTLE", "100%"},
	{32, "STAGE 1 BURN", "NOMINAL"},
	{34, "MAX Q", "PASSED"},
	{36, "CLOUD DECK", "BELOW"},
	{38, "STAGE 1 FUEL", "DEPLETED"},
	{39.75, "STAGE SEPARATION", "CONFIRMED"},
	{40, "STAGE 2 IGNITION"},
	{42, "STAGE 2 BURN", "NOMINAL"},
	{44, "LEAVING ATMOSPHERE"},
	{46, "BLUE SKY", "GONE"},
	{48, "ORBIT INSERTION", "GO"},
	{50, "GOODBYE, STRATA"},
}
-- Ending text, typed out once the fade in is done; the buttons follow
local ENDING_TITLE = "YOU ESCAPED STRATA"
local ENDING_LINE = "Out from under the Company's thumb, you are free! "
	.. "You found the 2nd ending of the game!"
local TITLE_TYPE = 0.6
local LINE_AT = T_SHOWN + 0.8
local LINE_CHAR = 0.025
local T_BUTTONS = LINE_AT + #ENDING_LINE * LINE_CHAR + 0.3
local ENDING_COLOR = 0xE8E4D8

-- The ending shot: the capsule (the rocket's rows 5 and 6) spinning in place, seen from the south
local CAPSULE_CENTRE = 5.5
local CAPSULE_SPIN = 0.25
local SPACE_EYE = vector.new(0, 1, -5)
local SPACE_SKY = {
	"str_rocket_space_top.png", "str_rocket_space_bottom.png", "str_rocket_space_east.png",
	"str_rocket_space_west.png", "str_rocket_space_south.png", "str_rocket_space_north.png",
}
-- Played once from the cut to space
local ENDING_MUSIC = "str_rocket_ending"
local FADE_STEP = 1 / 32

local LOG_LINES = 6
local LOG_COLUMN = 28
local TYPE_TIME = 0.4
local STATUS_DELAY = 0.6

local LETTERBOX_TOP, LETTERBOX_BOTTOM = 13, 22
local LETTERBOX_IN = 0.8
local Z_BAR, Z_TEXT = 500, 501
local LOG_COLOR = 0x66FF88
local COUNT_COLOR = 0xFFB040
local DIM_COLOR = 0xA89F8C

-- Particles: the machine's rocket exhaust, bigger; the plume carries part of the rocket's velocity so it trails
local EXHAUST = {name = "str_machine_exhaust.png^[multiply:#ffa060", blend = "alpha", scale_tween = {1, 2.5}}
local EXHAUST_UPPER = {name = "str_machine_exhaust.png^[multiply:#ffd0a0", blend = "alpha", scale_tween = {1, 2.2}}
local EXHAUST_ANIMATION = {type = "vertical_frames", aspect_w = 16, aspect_h = 16, length = -1}
local PLUME_CARRY = 0.8
-- Spawners are renewed every PLUME_RENEW seconds (rounded up to server steps) and overlap a little
local PLUME_RENEW = 0.2
local PLUME_TIME = 0.3
local PLUMES = {
	stage1 = {y = -0.4, spread = 0.3, rate = 150, size = {2.5, 4}, speed = {6, 10}, texture = EXHAUST},
	upper = {y = 2.6, spread = 0.25, rate = 90, size = {1.5, 2.5}, speed = {5, 8}, texture = EXHAUST_UPPER},
}
-- Below this height the plume spreads over the pad instead of passing through it
local PLUME_COLLIDE_BELOW = 12
local DUST_COLOR = "#b5a68a"
local SMOKE_COLOR = "#d8d2c8"
local FIRE_COLOR = "#ffb060"

local SKY_STEP = 0.02
local DAY_SKY = str_environment.sky.DAY_SKY
local DAY_HORIZON = str_environment.sky.DAY_HORIZON

local FORMSPEC = "formspec_version[6]size[0.1,0.1]no_prepend[]bgcolor[#00000000;false]allow_close[false]"
-- In the middle of the bottom bar, with the game's button style
local ENDING_FORMSPEC = "formspec_version[6]size[11,0.9]position[0.5," .. (1 - LETTERBOX_BOTTOM / 200) .. "]"
	.. "anchor[0.5,0.5]bgcolor[#00000000;false]allow_close[false]"
	.. "button[0,0;5.3,0.9;ending_play;Go back and play]button[5.7,0;5.3,0.9;ending_leave;Leave]"

-- Visible (but blank and zero size): an invisible entity has no scene node on the client, so once attached to the
-- rocket it would stay where it was instead of following it
core.register_entity(CAMERA, {
	initial_properties = {
		visual = "sprite",
		textures = {"blank.png"},
		visual_size = {x = 0, y = 0, z = 0},
		physical = false,
		collide_with_objects = false,
		pointable = false,
		static_save = false,
		collisionbox = {0, 0, 0, 0, 0, 0},
		selectionbox = {0, 0, 0, 0, 0, 0},
	},
})

-- player name -> scene
local scenes = {}

local function clamp01(u)
	return math.max(0, math.min(1, u))
end

local function phase(t, t0, t1)
	return clamp01((t - t0) / (t1 - t0))
end

local function smooth(u)
	return u * u * (3 - 2 * u)
end

local function lerp(a, b, u)
	return a + (b - a) * u
end

-- Top of the walkable ground in the column at x, z within 20 nodes of y, or nil (nothing there, as in front of the slice)
local function ground_y(x, z, y)
	for gy = math.floor(y + 20), math.floor(y - 20), -1 do
		local node = core.get_node_or_nil(vector.new(x, gy, z))
		local def = node and core.registered_nodes[node.name]
		if def and def.walkable then
			return gy + 0.5
		end
	end
end

local function highest_ground(points, near_y, lowest)
	local top = lowest
	for _, p in ipairs(points) do
		local g = ground_y(math.floor(p.x + 0.5), math.floor(p.z + 0.5), near_y)
		if g and g > top then
			top = g
		end
	end
	return top
end

-- Camera heights that clear the ground along the glide and the arc
local function make_path(base)
	local floor_y = base.y - 1.5
	local glide = {}
	for r = GLIDE_TO, GLIDE_FROM do
		glide[#glide + 1] = vector.new(base.x + r, 0, base.z)
	end
	local arc = {}
	for i = 0, 24 do
		local a = ORBIT_ANGLE * i / 24
		for _, r in ipairs({GLIDE_TO, ORBIT_RADIUS}) do
			arc[#arc + 1] = vector.new(base.x + r * math.cos(a), 0, base.z + r * math.sin(a))
		end
	end
	for r = ORBIT_RADIUS, GROUND_RADIUS do
		arc[#arc + 1] = vector.new(base.x + r * math.cos(ORBIT_ANGLE), 0, base.z + r * math.sin(ORBIT_ANGLE))
	end
	return {
		base = base,
		aim = vector.offset(base, 0, AIM_HEIGHT, 0),
		glide_y = highest_ground(glide, base.y, floor_y) + GLIDE_EYE,
		low_y = highest_ground(arc, base.y, floor_y) + ORBIT_EYE,
	}
end

-- Rocket height above its pad position, vertical speed and acceleration at time t
local function flight(t)
	local h, v, a = 0, 0, 0
	for i, step in ipairs(FLIGHT) do
		if t < step[1] then
			break
		end
		local next_step = FLIGHT[i + 1]
		local dt = math.min(t, next_step and next_step[1] or t) - step[1]
		h = h + v * dt + 0.5 * step[2] * dt * dt
		v = v + step[2] * dt
		a = step[2]
	end
	return h, v, a
end

-- Stage 1's offset from the pad position and its velocity at time t (after separation)
local function stage1_flight(t)
	local h, v = flight(T_SEPARATION)
	local dt = math.max(0, t - T_SEPARATION)
	local offset = vector.multiply(STAGE1_DRIFT, dt)
	offset.y = h + v * dt + 0.5 * STAGE1_ACCEL * dt * dt
	return offset, vector.new(STAGE1_DRIFT.x, v + STAGE1_ACCEL * dt, STAGE1_DRIFT.z)
end

-- Eye position at time t, until the chase shot
local function eye_at(path, t)
	local b = path.base
	if t < T_ORBIT then
		local u = 1 - (1 - phase(t, 0, T_ORBIT)) ^ 2
		return vector.new(b.x + lerp(GLIDE_FROM, GLIDE_TO, u), path.glide_y, b.z)
	elseif t < T_IGNITION then
		local u = smooth(phase(t, T_ORBIT, T_IGNITION))
		local a, r = ORBIT_ANGLE * u, lerp(GLIDE_TO, ORBIT_RADIUS, u)
		return vector.new(b.x + r * math.cos(a), lerp(path.glide_y, path.low_y, u), b.z + r * math.sin(a))
	end
	local u = smooth(phase(t, T_IGNITION, T_CLIMB))
	local r = lerp(ORBIT_RADIUS, GROUND_RADIUS, u)
	return vector.new(b.x + r * math.cos(ORBIT_ANGLE), path.low_y + GROUND_RISE * u, b.z + r * math.sin(ORBIT_ANGLE))
end

-- Yaw and pitch (down is positive) from eye towards target
local function aim(eye, target)
	local d = vector.subtract(target, eye)
	return core.dir_to_yaw(d), -math.atan2(d.y, math.sqrt(d.x * d.x + d.z * d.z))
end

local function look_at(path, t, eye)
	local yaw, pitch = aim(eye, vector.offset(path.aim, 0, (flight(t)), 0))
	if t < T_TILT then
		return yaw, GLIDE_PITCH
	elseif t < T_ORBIT then
		return yaw, lerp(GLIDE_PITCH, pitch, smooth(phase(t, T_TILT, T_ORBIT)))
	end
	return yaw, pitch
end

local function log_text(t)
	local lines = {}
	for _, entry in ipairs(LOG) do
		local at = beat(entry[1])
		if t >= at then
			local text = entry[2]
			local line = "> " .. text:sub(1, math.floor(#text * clamp01((t - at) / TYPE_TIME)))
			if entry[3] and t >= at + STATUS_DELAY then
				line = line .. " " .. string.rep(".", math.max(2, LOG_COLUMN - #text)) .. " " .. entry[3]
			end
			lines[#lines + 1] = line
		end
	end
	if #lines > 0 and math.floor(t * 2.5) % 2 == 0 then
		lines[#lines] = lines[#lines] .. "_"
	end
	return table.concat(lines, "\n", math.max(1, #lines - LOG_LINES + 1))
end

-- Countdown text, size and color at time t
local function countdown(t)
	if t < T_ORBIT then
		return "PRE-FLIGHT", 2, DIM_COLOR
	elseif t >= T_LIFTOFF then
		return "T+" .. math.floor(t - T_IGNITION), 3.5, COUNT_COLOR
	end
	local k = math.floor((t - FIRST_BEAT) / BEAT + 1e-6)
	return "T-" .. math.max(0, 24 - k), 3.5, COUNT_COLOR
end

local function add_hud(player)
	local fill = "[fill:8x8:#000000"
	return {
		top = player:hud_add({
			type = "image", position = {x = 0.5, y = 0}, alignment = {x = 0, y = 1}, offset = {x = 0, y = 0},
			scale = {x = -100, y = -0.1}, text = fill, z_index = Z_BAR,
		}),
		bottom = player:hud_add({
			type = "image", position = {x = 0.5, y = 1}, alignment = {x = 0, y = -1}, offset = {x = 0, y = 0},
			scale = {x = -100, y = -0.1}, text = fill, z_index = Z_BAR,
		}),
		title = player:hud_add({
			type = "text", position = {x = 0.03, y = LETTERBOX_TOP / 200}, alignment = {x = 1, y = 0},
			offset = {x = 0, y = 0}, size = {x = 1.2, y = 0}, style = 4, number = DIM_COLOR, text = "",
			z_index = Z_TEXT,
		}),
		count = player:hud_add({
			type = "text", position = {x = 0.5, y = LETTERBOX_TOP / 200}, alignment = {x = 0, y = 0},
			offset = {x = 0, y = 0}, size = {x = 2, y = 0}, style = 5, number = DIM_COLOR, text = "",
			z_index = Z_TEXT,
		}),
		log = player:hud_add({
			type = "text", position = {x = 0.07, y = 1 - LETTERBOX_BOTTOM / 100}, alignment = {x = 1, y = 1},
			offset = {x = 0, y = 10}, size = {x = 1.1, y = 0}, style = 4, number = LOG_COLOR, text = "",
			z_index = Z_TEXT,
		}),
		fade = player:hud_add({
			type = "image", position = {x = 0.5, y = 0.5}, alignment = {x = 0, y = 0}, offset = {x = 0, y = 0},
			scale = {x = -100, y = -100}, text = "[fill:8x8:#00000000", z_index = Z_BAR - 1,
		}),
		ending_title = player:hud_add({
			type = "text", position = {x = 0.5, y = LETTERBOX_TOP / 200 - 0.02}, alignment = {x = 0, y = 0},
			offset = {x = 0, y = 0}, size = {x = 2.5, y = 0}, style = 5, number = COUNT_COLOR, text = "",
			z_index = Z_TEXT,
		}),
		ending_line = player:hud_add({
			type = "text", position = {x = 0.5, y = LETTERBOX_TOP / 200 + 0.03}, alignment = {x = 0, y = 0},
			offset = {x = 0, y = 0}, size = {x = 1.1, y = 0}, style = 4, number = ENDING_COLOR, text = "",
			z_index = Z_TEXT,
		}),
	}
end

-- Changes a HUD field only when it differs from what the scene last sent
local function hud_set(player, scene, key, field, value)
	local sent = scene.sent
	local id = key .. "." .. field
	if sent[id] ~= value then
		sent[id] = value
		player:hud_change(scene.hud[key], field, value)
	end
end

local function typed(text, t, at, duration)
	return text:sub(1, math.floor(#text * clamp01((t - at) / duration)))
end

local function update_hud(player, scene, t)
	local u = clamp01(scene.elapsed / LETTERBOX_IN)
	if scene.from > 0 then
		u = 1
	end
	hud_set(player, scene, "top", "scale", {x = -100, y = -math.max(0.1, LETTERBOX_TOP * smooth(u))})
	hud_set(player, scene, "bottom", "scale", {x = -100, y = -math.max(0.1, LETTERBOX_BOTTOM * smooth(u))})
	if u < 1 then
		return
	end
	local fade = smooth(phase(t, T_FADE, T_BLACK)) - smooth(phase(t, T_BLACK, T_SHOWN))
	local alpha = math.floor(255 * math.floor(fade / FADE_STEP + 0.5) * FADE_STEP + 0.5)
	hud_set(player, scene, "fade", "text", ("[fill:8x8:#000000%02x"):format(alpha))
	if t >= T_BLACK then
		hud_set(player, scene, "title", "text", "")
		hud_set(player, scene, "count", "text", "")
		hud_set(player, scene, "log", "text", "")
		hud_set(player, scene, "ending_title", "text", typed(ENDING_TITLE, t, T_SHOWN, TITLE_TYPE))
		hud_set(player, scene, "ending_line", "text", typed(ENDING_LINE, t, LINE_AT, #ENDING_LINE * LINE_CHAR))
		return
	end
	hud_set(player, scene, "title", "text", "STRATA LAUNCH CONTROL")
	local text, size, color = countdown(t)
	hud_set(player, scene, "count", "text", text)
	hud_set(player, scene, "count", "size", {x = size, y = 0})
	hud_set(player, scene, "count", "number", color)
	hud_set(player, scene, "log", "text", log_text(t))
end

local function scaled(color, value)
	return ("#%02x%02x%02x"):format(math.floor(color.r * value + 0.5), math.floor(color.g * value + 0.5),
		math.floor(color.b * value + 0.5))
end

-- The sky and then the horizon fade to black over the climb
local function update_sky(player, scene, t)
	if scene.space then
		return
	end
	local sky = 1 - smooth(phase(t, T_CLIMB, beat(46)))
	local horizon = 1 - smooth(phase(t, beat(36), T_DARK))
	sky = math.floor(sky / SKY_STEP + 0.5) * SKY_STEP
	horizon = math.floor(horizon / SKY_STEP + 0.5) * SKY_STEP
	local key = sky .. ":" .. horizon
	if scene.sky_sent == key or (horizon == 1 and sky == 1) then
		return
	end
	scene.sky_sent = key
	local top, low = scaled(DAY_SKY, sky), scaled(DAY_HORIZON, horizon)
	player:set_sky({
		type = "regular",
		fog = {fog_color = low},
		sky_color = {day_sky = top, day_horizon = low, dawn_sky = top, dawn_horizon = low},
	})
end

-- Exhaust from the rocket's engines for the next PLUME_RENEW seconds, at the rocket's current speed
local function spawn_plume(scene, t)
	local plume = PLUMES[scene.plume]
	local h, v = flight(t)
	local time = PLUME_TIME
	local carry, s = v * PLUME_CARRY, plume.spread
	core.add_particlespawner({
		amount = math.ceil(plume.rate * time),
		time = time,
		attached = scene.rocket,
		pos = {min = vector.new(-s, plume.y - 0.1, -s), max = vector.new(s, plume.y, s)},
		vel = {min = vector.new(-0.8, carry - plume.speed[2], -0.8), max = vector.new(0.8, carry - plume.speed[1], 0.8)},
		exptime = {min = 0.4, max = 0.8},
		size = {min = plume.size[1], max = plume.size[2]},
		texture = plume.texture,
		animation = EXHAUST_ANIMATION,
		glow = 14,
		collisiondetection = h < PLUME_COLLIDE_BELOW,
	})
end

-- Seconds left of an effect that runs from start to stop, at time t (0 once it is over)
local function left(t, stop)
	return math.max(0, stop - t)
end

local function puff(name)
	return {name = "str_machine_puff.png^[multiply:" .. name, blend = "alpha", alpha_tween = {0.85, 0},
		scale_tween = {0.5, 2.2}}
end

-- Sets the rocket's motion to the flight plan at time t
local function sync_flight(scene, t)
	local _, v, a = flight(t)
	scene.rocket:set_velocity(vector.new(0, v, 0))
	scene.rocket:set_acceleration(vector.new(0, a, 0))
end

-- Queues the blocks the rocket and stage 1 fly through, so any not yet generated are made before liftoff
local function emerge_flight(base)
	local drift = vector.multiply(STAGE1_DRIFT, END_TIME - T_SEPARATION)
	local low = vector.new(math.min(drift.x, 0) - 1, 0, math.min(drift.z, 0) - 1)
	local high = vector.new(math.max(drift.x, 0) + 1, flight(T_BLACK + 1) + 8, math.max(drift.z, 0) + 1)
	core.emerge_area(vector.add(base, low), vector.add(base, high))
end

-- The engine deletes a non-saved entity whose block is not in memory: load the blocks it reaches next
local function keep_loaded(obj)
	local pos = obj and obj:get_pos()
	if pos then
		core.load_area(pos, vector.add(pos, vector.multiply(obj:get_velocity(), LOAD_AHEAD)))
	end
end

local function spawn_stage1(scene, t)
	local offset, vel = stage1_flight(t)
	scene.stage1 = str_rocket.spawn_rocket(vector.add(scene.path.base, offset), "stage1")
	if scene.stage1 then
		scene.stage1:set_velocity(vel)
		scene.stage1:set_acceleration(vector.new(0, STAGE1_ACCEL, 0))
	end
end

-- Swaps the rocket for the capsule alone, spinning in place against the space sky, with the camera in front
local function cut_to_space(scene, t, player)
	scene.space = true
	scene.plume = nil
	if scene.stage1 and scene.stage1:get_pos() then
		scene.stage1:remove()
	end
	scene.stage1 = nil
	local rocket = scene.rocket
	if not rocket:get_pos() then
		return
	end
	rocket:set_velocity(vector.zero())
	rocket:set_acceleration(vector.zero())
	rocket:set_properties({mesh = str_rocket.ROCKET_MESHES.capsule, automatic_rotate = CAPSULE_SPIN})
	local centre = vector.offset(rocket:get_pos(), 0, CAPSULE_CENTRE, 0)
	local eye = vector.add(centre, SPACE_EYE)
	scene.cam:set_detach()
	scene.cam:set_velocity(vector.zero())
	scene.cam:set_pos(vector.offset(eye, 0, -scene.eye_height, 0))
	local yaw, pitch = aim(eye, centre)
	player:set_look_vertical(pitch)
	player:set_look_horizontal(yaw)
	player:set_sky({type = "skybox", base_color = "#000000", textures = SPACE_SKY, clouds = false,
		fog = {fog_color = "#000000"}, auto_dim_skybox = false})
	player:set_sun({visible = false, sunrise_visible = false})
	player:set_moon({visible = false})
	player:set_stars({visible = false})
	player:override_day_night_ratio(1)
	if scene.sound then
		core.sound_stop(scene.sound)
		scene.sound = nil
	end
	if scene.gain then
		scene.sound = core.sound_play(ENDING_MUSIC, {to_player = player:get_player_name(), gain = scene.gain})
	end
end

-- Timeline events, run once each when their time comes (late when the cutscene starts past them)
local EVENTS = {
	{T_IGNITION, function(scene, t)
		local base = scene.path.base
		scene.plume = "stage1"
		local dust = left(t, T_IGNITION + 4)
		if dust > 0 then
			core.add_particlespawner({
				amount = math.ceil(90 * dust),
				time = dust,
				pos = {min = vector.offset(base, -1.5, -0.4, -1.5), max = vector.offset(base, 1.5, 0.4, 1.5)},
				vel = {min = vector.new(-2, 0, -2), max = vector.new(2, 1, 2)},
				-- Pushed out at a speed of strength times the start distance from the pad's centre
				attract = {kind = "point", strength = {min = -1.5, max = -3}, origin = vector.offset(base, 0, -0.5, 0),
					die_on_contact = false},
				drag = vector.new(0.8, 0.5, 0.8),
				exptime = {min = 2.5, max = 5},
				size = {min = 8, max = 16},
				texture = puff(DUST_COLOR),
				collisiondetection = true,
			})
		end
		local fire = left(t, T_LIFTOFF + 1.5)
		if fire > 0 then
			core.add_particlespawner({
				amount = math.ceil(40 * fire),
				time = fire,
				pos = {min = vector.offset(base, -1, -0.5, -1), max = vector.offset(base, 1, -0.2, 1)},
				vel = {min = vector.new(-3, 0, -3), max = vector.new(3, 0.8, 3)},
				exptime = {min = 0.3, max = 0.7},
				size = {min = 5, max = 9},
				texture = puff(FIRE_COLOR),
				glow = 14,
			})
		end
	end},
	{T_LIFTOFF, function(scene, t)
		sync_flight(scene, t)
		-- Attached, but without the rocket's velocity: the smoke stays where it was left, a column over the pad
		local smoke = left(t, T_CLIMB + 1)
		if smoke > 0 then
			core.add_particlespawner({
				amount = math.ceil(30 * smoke),
				time = smoke,
				attached = scene.rocket,
				pos = {min = vector.new(-0.4, -1.2, -0.4), max = vector.new(0.4, -0.8, 0.4)},
				vel = {min = vector.new(-0.6, -0.5, -0.6), max = vector.new(0.6, 0.3, 0.6)},
				exptime = {min = 3, max = 5},
				size = {min = 6, max = 10},
				texture = {name = "str_machine_puff.png^[multiply:" .. SMOKE_COLOR, blend = "alpha",
					alpha_tween = {0.6, 0}, scale_tween = {0.4, 2.2}},
			})
		end
	end},
	{T_CLIMB, sync_flight},
	{T_SEPARATION, function(scene, t)
		sync_flight(scene, t)
		scene.plume = nil
		scene.rocket:set_properties({mesh = str_rocket.ROCKET_MESHES.upper})
		spawn_stage1(scene, t)
		if t < T_SEPARATION + 0.5 then
			local _, v = flight(t)
			core.add_particlespawner({
				amount = 40,
				time = 0.2,
				attached = scene.rocket,
				pos = {min = vector.new(-0.5, 2.3, -0.5), max = vector.new(0.5, 2.6, 0.5)},
				vel = {min = vector.new(-2.5, v * 0.9 - 1, -2.5), max = vector.new(2.5, v * 0.9 + 1, 2.5)},
				exptime = {min = 0.8, max = 1.5},
				size = {min = 3, max = 6},
				texture = puff("#e8e8e8"),
			})
		end
	end},
	{T_UPPER, function(scene, t)
		sync_flight(scene, t)
		scene.plume = "upper"
	end},
	{T_BLACK, cut_to_space},
	{T_BUTTONS, function(scene, t, player)
		scene.form = ENDING_FORMSPEC
		core.show_formspec(player:get_player_name(), FORM, scene.form)
	end},
}

local function run_events(scene, t, player)
	while EVENTS[scene.event] and t >= EVENTS[scene.event][1] do
		EVENTS[scene.event][2](scene, t, player)
		scene.event = scene.event + 1
	end
end

local function update_effects(player, scene, t)
	run_events(scene, t, player)
	if scene.plume and t >= scene.next_plume then
		scene.next_plume = t + PLUME_RENEW
		spawn_plume(scene, t)
	end
	if scene.stage1 and scene.stage1:get_pos() then
		local dt = t - T_SEPARATION
		scene.stage1:set_rotation(vector.new(STAGE1_TUMBLE * 0.4 * dt, 0, STAGE1_TUMBLE * dt))
	end
	update_sky(player, scene, t)
end

local function update_camera(player, scene, t, dtime)
	if not scene.cam:get_pos() or not scene.rocket:get_pos() then
		return false
	end
	if scene.space then
		return true
	end
	if t >= T_CLIMB then
		-- Riding the rocket: the attachment moves the camera with it, so the look never has to change
		if not scene.chasing then
			scene.chasing = true
			local eye = vector.new(CHASE_DIST * math.cos(ORBIT_ANGLE), CHASE_EYE, CHASE_DIST * math.sin(ORBIT_ANGLE))
			scene.cam:set_velocity(vector.zero())
			-- Attach offsets are in tenths of a node, then scaled by the parent's visual_size
			scene.cam:set_attach(scene.rocket, "",
				vector.multiply(vector.offset(eye, 0, -scene.eye_height, 0), 10 / str_rocket.ROCKET_SCALE))
			local yaw, pitch = aim(eye, vector.new(0, CHASE_AIM, 0))
			player:set_look_vertical(pitch)
			player:set_look_horizontal(yaw)
		end
		return true
	end
	local eye = eye_at(scene.path, t)
	local pos = vector.offset(eye, 0, -scene.eye_height, 0)
	local lead = math.max(dtime, 0.05)
	local vel = vector.divide(vector.subtract(eye_at(scene.path, t + lead), eye), lead)
	scene.cam:set_velocity(vector.add(vel, vector.multiply(vector.subtract(pos, scene.cam:get_pos()), FOLLOW)))
	local yaw, pitch = look_at(scene.path, t, eye)
	if not scene.yaw or math.abs(yaw - scene.yaw) > 1e-4 or math.abs(pitch - scene.pitch) > 1e-4 then
		scene.yaw, scene.pitch = yaw, pitch
		player:set_look_vertical(pitch)
		player:set_look_horizontal(yaw)
	end
	return true
end

local function remove_objects(scene)
	for _, key in ipairs({"cam", "stage1", "rocket"}) do
		local obj = scene[key]
		if obj and obj:get_pos() then
			obj:remove()
		end
	end
end

local function finish(name)
	local scene = scenes[name]
	if not scene then
		return
	end
	scenes[name] = nil
	if scene.sound then
		core.sound_fade(scene.sound, math.max(scene.gain, 0.01), 0)
	end
	local player = core.get_player_by_name(name)
	if player then
		for _, id in pairs(scene.hud) do
			player:hud_remove(id)
		end
		core.close_formspec(name, FORM)
		player:set_detach()
		str_hotbar.set_hidden(player, false)
		player:hud_set_flags(scene.flags)
		if scene.space then
			player:set_sky({type = "regular", clouds = true, auto_dim_skybox = true})
			player:override_day_night_ratio(nil)
			str_environment.sky.forget(player)
			str_environment.lighting.forget(player)
		end
		str_environment.hold_sky(player, false)
		str_machine.set_cutscene(player, false)
	end
	remove_objects(scene)
	if scene.on_end and player then
		scene.on_end(player)
	end
end

-- Swaps the rocket column nodes above base for air; the cutscene's rocket entity takes their place
local function clear_column(base)
	for i, node in ipairs(str_rocket.ROCKET_COLUMN) do
		local pos = vector.offset(base, 0, i - 1, 0)
		if core.get_node(pos).name == node then
			core.remove_node(pos)
		end
	end
end

-- Plays the launch cutscene for the rocket whose bottom cell is at base: the rocket column nodes there are
-- removed for good (the caller puts them back if it wants them). opts.from skips that many seconds into it;
-- opts.on_end(player) runs once control is back. Returns false and a reason if the player has no machine.
function str_rocket.play_launch(player, base, opts)
	opts = opts or {}
	local name = player:get_player_name()
	finish(name)
	if not str_machine.set_cutscene(player, true) then
		return false, "No machine to leave."
	end
	str_playtime.record_ending(name, "rocket")
	local from = math.max(0, math.min(opts.from or 0, T_BLACK))
	local scene = {
		path = make_path(base), from = from, elapsed = 0, on_end = opts.on_end, sent = {}, event = 1, next_plume = 0,
		eye_height = player:get_properties().eye_height or 1.625, flags = player:hud_get_flags(),
	}
	clear_column(base)
	emerge_flight(base)
	scene.rocket = str_rocket.spawn_rocket(vector.offset(base, 0, (flight(from)), 0),
		from >= T_SEPARATION and "upper" or nil)
	scene.cam = core.add_entity(vector.offset(eye_at(scene.path, math.min(from, T_CLIMB)), 0, -scene.eye_height, 0),
		CAMERA)
	if not scene.rocket or not scene.cam then
		remove_objects(scene)
		str_machine.set_cutscene(player, false)
		return false, "Could not place the rocket or the camera."
	end
	sync_flight(scene, from)
	player:set_attach(scene.cam)
	str_hotbar.set_hidden(player, true)
	player:hud_set_flags({hotbar = false, crosshair = false, wielditem = false, healthbar = false,
		breathbar = false, minimap = false})
	str_environment.hold_sky(player, true)
	scene.hud = add_hud(player)
	str_audio.music.stop(player)
	if str_audio.is_enabled(player, "music") then
		scene.gain = str_audio.get_volume(player, "music")
		if from < END_TIME then
			scene.sound = core.sound_play(MUSIC, {to_player = name, gain = scene.gain, start_time = from})
		end
	end
	core.show_formspec(name, FORM, FORMSPEC)
	scenes[name] = scene
	-- Started past separation: the rocket is already the upper part, so only stage 1 is still to place
	if from >= T_SEPARATION then
		while EVENTS[scene.event][1] <= T_SEPARATION do
			scene.event = scene.event + 1
		end
		spawn_stage1(scene, from)
	end
	update_effects(player, scene, from)
	update_camera(player, scene, from, 0)
	update_hud(player, scene, from)
	return true
end

core.register_globalstep(function(dtime)
	for name, scene in pairs(scenes) do
		local player = core.get_player_by_name(name)
		if player then
			scene.elapsed = scene.elapsed + dtime
			local t = scene.from + scene.elapsed
			keep_loaded(scene.rocket)
			keep_loaded(scene.stage1)
			if not update_camera(player, scene, t, dtime) then
				finish(name)
			else
				update_effects(player, scene, t)
				update_hud(player, scene, t)
			end
		end
	end
end)

-- The window cannot be closed, but keep it up should anything close it
core.register_on_player_receive_fields(function(player, formname, fields)
	if formname ~= FORM then
		return
	end
	local name = player:get_player_name()
	local scene = scenes[name]
	if not scene then
		return true
	end
	if scene.form and fields.ending_play then
		finish(name)
	elseif scene.form and fields.ending_leave then
		finish(name)
		core.disconnect_player(name, "You escaped Strata. Thanks for playing!")
	elseif fields.quit then
		core.show_formspec(name, FORM, scene.form or FORMSPEC)
	end
	return true
end)

core.register_on_leaveplayer(function(player)
	local name = player:get_player_name()
	local scene = scenes[name]
	if scene then
		scenes[name] = nil
		remove_objects(scene)
	end
end)
