-- Per-player stats in mod storage under stats:<name> as {run = set, total = set}; a set is
-- {dug = {drill = n, blast = n}, collected = {<item> = n}, max_depth = n, earned = cents, destroyed = n, gas = n}.
-- run is cleared by str_playtime.reset; total is kept for good.
local storage = core.get_mod_storage()
local SAVE_INTERVAL = 30

local COUNTERS = {destroyed = true, gas = true, earned = true, max_depth = true}
local MAPS = {dug = true, collected = true}

local cache = {}
local dirty = {}
local since_save = 0

local function key(name)
	return "stats:" .. name
end

local function clean_set(set)
	set = type(set) == "table" and set or {}
	for field in pairs(COUNTERS) do
		set[field] = tonumber(set[field]) or 0
	end
	for field in pairs(MAPS) do
		local map = type(set[field]) == "table" and set[field] or {}
		for k, v in pairs(map) do
			map[k] = tonumber(v)
		end
		set[field] = map
	end
	return set
end

local function load(name)
	if cache[name] then
		return cache[name]
	end
	local raw = storage:get_string(key(name))
	local data = raw ~= "" and core.parse_json(raw) or nil
	data = type(data) == "table" and data or {}
	data.run, data.total = clean_set(data.run), clean_set(data.total)
	cache[name] = data
	return data
end

local function save(name)
	if cache[name] then
		storage:set_string(key(name), core.write_json(cache[name]))
	end
	dirty[name] = nil
end

local function both(name, fn)
	local data = load(name)
	fn(data.run)
	fn(data.total)
	dirty[name] = true
end

-- Adds to a counter: destroyed or gas
function str_stats.add(name, field, amount)
	assert(COUNTERS[field] and field ~= "earned" and field ~= "max_depth", "str_stats: not a counter " .. tostring(field))
	both(name, function(set) set[field] = set[field] + amount end)
end

-- Adds to one entry of a map: dug (by method) or collected (by item)
function str_stats.add_to(name, field, entry, amount)
	assert(MAPS[field], "str_stats: not a map " .. tostring(field))
	both(name, function(set) set[field][entry] = (set[field][entry] or 0) + amount end)
end

-- Adds credits earned by selling; kept as whole cents
function str_stats.add_earned(name, credits)
	local cents = math.floor(credits * 100 + 0.5)
	if cents > 0 then
		both(name, function(set) set.earned = set.earned + cents end)
	end
end

local function raise_depth(name, depth, total_only)
	local data = load(name)
	local changed = false
	for _, set in ipairs(total_only and {data.total} or {data.run, data.total}) do
		if depth > set.max_depth then
			set.max_depth = depth
			changed = true
		end
	end
	dirty[name] = dirty[name] or changed or nil
end

-- {run = set, total = set} as copies, with earned in credits
function str_stats.get(name)
	local data = table.copy(load(name))
	data.run.earned, data.total.earned = data.run.earned / 100, data.total.earned / 100
	return data
end

str_machine.register_on_dig(function(player, _, _, method)
	str_stats.add_to(player:get_player_name(), "dug", method, 1)
end)

str_machine.register_on_collect(function(player, item, count)
	str_stats.add_to(player:get_player_name(), "collected", item, count)
end)

str_machine.register_on_depth_change(function(player, depth)
	raise_depth(player:get_player_name(), depth)
end)

str_machine.register_on_destroy(function(player)
	str_stats.add(player:get_player_name(), "destroyed", 1)
end)

str_playtime.register_on_reset(function(name)
	load(name).run = clean_set(nil)
	save(name)
end)

-- The machine's own record covers depth reached before these stats existed
core.register_on_joinplayer(function(player)
	raise_depth(player:get_player_name(), str_machine.get_max_depth(player), true)
end)

core.register_on_leaveplayer(function(player)
	local name = player:get_player_name()
	save(name)
	cache[name] = nil
end)

core.register_globalstep(function(dtime)
	since_save = since_save + dtime
	if since_save < SAVE_INTERVAL then
		return
	end
	since_save = 0
	for name in pairs(dirty) do
		save(name)
	end
end)

core.register_on_shutdown(function()
	for name in pairs(dirty) do
		save(name)
	end
end)
