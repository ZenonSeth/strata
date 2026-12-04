-- Play time of the current run, in mod storage under playtime:<name>:
-- {tracked = bool, seconds = played, started = os.time() at run start, endings = {<id> = seconds at first reach}}
-- Players from before this mod have no record and stay untracked until a reset starts a new run.
local storage = core.get_mod_storage()
local SAVE_INTERVAL = 30

str_playtime.ENDINGS = {debt = true, rocket = true}

local cache = {}
local new_players = {}
local since_save = 0

local function key(name)
	return "playtime:" .. name
end

local function fresh_run()
	return {tracked = true, seconds = 0, started = os.time(), endings = {}}
end

local function save(name)
	if cache[name] then
		storage:set_string(key(name), core.write_json(cache[name]))
	end
end

local function load(name)
	if cache[name] then
		return cache[name]
	end
	local raw = storage:get_string(key(name))
	local data = raw ~= "" and core.parse_json(raw) or nil
	if type(data) ~= "table" then
		return nil
	end
	data.seconds = tonumber(data.seconds) or 0
	if type(data.endings) ~= "table" then
		data.endings = {}
	end
	cache[name] = data
	return data
end

local function tracked_data(name)
	local data = load(name)
	return data and data.tracked and data or nil
end

-- Seconds played in the current run, or nil for an untracked player
function str_playtime.get(name)
	local data = tracked_data(name)
	return data and data.seconds
end

function str_playtime.is_tracked(name)
	return tracked_data(name) ~= nil
end

-- os.time() when the current run started, or nil for an untracked player
function str_playtime.get_started(name)
	local data = tracked_data(name)
	return data and data.started
end

-- Run time at which the ending was first reached in this run, or nil if not reached or untracked
function str_playtime.get_ending(name, id)
	local data = tracked_data(name)
	return data and data.endings[id]
end

-- Keeps the first time only; does nothing for an untracked player
function str_playtime.record_ending(name, id)
	assert(str_playtime.ENDINGS[id], "str_playtime: unknown ending " .. tostring(id))
	local data = tracked_data(name)
	if data and not data.endings[id] then
		data.endings[id] = data.seconds
		save(name)
	end
end

-- Starts a new tracked run at zero; an untracked player becomes tracked
function str_playtime.reset(name)
	cache[name] = fresh_run()
	save(name)
end

-- The str_competitive setting: whether play times and leaderboards are shown (they are recorded either way)
function str_playtime.competitive()
	return core.settings:get_bool("str_competitive", false)
end

function str_playtime.format(seconds)
	seconds = math.floor(seconds)
	return ("%dh %02dm %02ds"):format(math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60)
end

-- Runs before on_joinplayer, and only for a player with no saved data
core.register_on_newplayer(function(player)
	new_players[player:get_player_name()] = true
end)

core.register_on_joinplayer(function(player)
	local name = player:get_player_name()
	if new_players[name] then
		new_players[name] = nil
		cache[name] = fresh_run()
		save(name)
	elseif not load(name) then
		cache[name] = {tracked = false, seconds = 0, endings = {}}
		save(name)
	end
end)

core.register_on_leaveplayer(function(player)
	local name = player:get_player_name()
	save(name)
	cache[name], new_players[name] = nil, nil
end)

core.register_globalstep(function(dtime)
	for _, player in ipairs(core.get_connected_players()) do
		local data = tracked_data(player:get_player_name())
		if data then
			data.seconds = data.seconds + dtime
		end
	end
	since_save = since_save + dtime
	if since_save >= SAVE_INTERVAL then
		since_save = 0
		for name in pairs(cache) do
			save(name)
		end
	end
end)

core.register_on_shutdown(function()
	for name in pairs(cache) do
		save(name)
	end
end)
