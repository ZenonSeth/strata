local fog = {}

-- Fixed span, independent of the lights upgrades; override is off at and above FADE_START
local FADE_START = -10
local FADE_END = -50
local DAY_SKY = str_environment.sky.DAY_SKY
local DAY_HORIZON = str_environment.sky.DAY_HORIZON
local STEP = 0.02
-- Climbing from start_y to end_y (cloud height) dims the sky, then the horizon, to their brightness in the launch
-- cutscene as the rocket passes cloud height
local THIN_AIR = str_utils.constants.thin_air
local TOP_SKY = 0.57
local TOP_HORIZON = 0.9
local HORIZON_FADE_Y = (THIN_AIR.start_y + THIN_AIR.end_y) / 2
-- Interiors sit far above the world and keep the day sky
local INTERIOR_Y = str_utils.constants.interior.origin.y - 1000

local sent = {}
-- Players whose sky is set by something else (a cutscene)
local held = {}

local function brightness_at(y)
	local t = math.max(0, math.min((y - FADE_END) / (FADE_START - FADE_END), 1))
	local eased = t * t * (3 - 2 * t)
	return math.floor(eased / STEP + 0.5) * STEP
end

local function climb_fade(y, from, top, power)
	local t = math.max(0, math.min((y - from) / (THIN_AIR.end_y - from), 1))
	return math.floor((1 - (1 - top) * t ^ power) / STEP + 0.5) * STEP
end

local function scaled(color, value)
	return string.format("#%02x%02x%02x",
		math.floor(color.r * value + 0.5),
		math.floor(color.g * value + 0.5),
		math.floor(color.b * value + 0.5))
end

local function update_altitude(player, name, y)
	local top = climb_fade(y, THIN_AIR.start_y, TOP_SKY, 1)
	local low = climb_fade(y, HORIZON_FADE_Y, TOP_HORIZON, 2)
	local key = top .. ":" .. low
	if sent[name] == key then
		return
	end
	sent[name] = key
	local sky, horizon = scaled(DAY_SKY, top), scaled(DAY_HORIZON, low)
	player:set_sky({
		type = "regular",
		fog = {fog_color = horizon},
		sky_color = {day_sky = sky, day_horizon = horizon, dawn_sky = sky, dawn_horizon = horizon},
	})
end

-- Fog and sky darken together; switch to a plain black sky at FADE_END
function fog.update(player, y)
	local name = player:get_player_name()
	if held[name] then
		return
	end
	if y > THIN_AIR.start_y and y < INTERIOR_Y then
		update_altitude(player, name, y)
		return
	end
	local value = y >= FADE_START and -1 or brightness_at(y)
	if sent[name] == value then
		return
	end
	sent[name] = value
	if value == 0 then
		player:set_sky({
			type = "plain",
			base_color = "#000000",
			fog = {fog_color = "#000000"},
		})
		return
	end
	local brightness = value >= 0 and value or 1
	player:set_sky({
		type = "regular",
		fog = {fog_color = value >= 0 and scaled(DAY_HORIZON, value) or "#00000000"},
		sky_color = {
			day_sky = scaled(DAY_SKY, brightness),
			day_horizon = scaled(DAY_HORIZON, brightness),
			-- Engine defaults, back from the altitude sky
			dawn_sky = "#b4bafa",
			dawn_horizon = "#bac1f0",
		},
	})
end

-- While held, the fog leaves the player's sky alone; letting go sends the depth sky again
function fog.hold(player, on)
	local name = player:get_player_name()
	held[name] = on or nil
	sent[name] = nil
end

function fog.forget(player)
	local name = player:get_player_name()
	sent[name] = nil
	held[name] = nil
end

core.register_globalstep(function()
	for _, player in ipairs(core.get_connected_players()) do
		fog.update(player, player:get_pos().y)
	end
end)

str_environment.fog = fog
