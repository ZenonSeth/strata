-- Play time of the current run, in mod storage under playtime:<name>:
-- {tracked = bool, seconds = played, started = os.time() at run start, endings = {<id> = seconds at first reach}}
-- Players from before this mod have no record and stay untracked until a reset starts a new run;
-- their seconds still count from when the record was made, for a tentative display only.
-- Completions across runs, kept through resets, under playtime_records:<name>:
-- {<id> = {best = {seconds, at}, recent = {{seconds, at}, ...}}}, newest first; at is os.time()
local storage = core.get_mod_storage()
local SAVE_INTERVAL = 30
local RECENT_COUNT = 5

str_playtime.ENDINGS = {debt = true, rocket = true}
-- Display order and names of the endings
str_playtime.ENDING_LIST = {
	{id = "debt", name = "Corporate Ending"},
	{id = "rocket", name = "True Ending"},
}

local SHOW_KEY = "str_playtime:show"

local cache = {}
local show_listeners = {}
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

-- Seconds for display: the run time, or for an untracked player the time counted since tracking began
function str_playtime.get_display(name)
	local data = load(name)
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

local function records_key(name)
	return "playtime_records:" .. name
end

local function valid_entry(entry)
	return type(entry) == "table" and tonumber(entry.seconds) and tonumber(entry.at) and true or false
end

local function load_records(name)
	local raw = storage:get_string(records_key(name))
	local records = raw ~= "" and core.parse_json(raw) or nil
	if type(records) ~= "table" then
		records = {}
	end
	return records
end

local function ending_records(records, id)
	local rec = records[id]
	if type(rec) ~= "table" then
		rec = {}
		records[id] = rec
	end
	if not valid_entry(rec.best) then
		rec.best = nil
	end
	if type(rec.recent) ~= "table" then
		rec.recent = {}
	end
	return rec
end

-- ending id -> player name -> {seconds, at}: every player's best, read from storage on first use
local bests

local function load_bests()
	if bests then
		return bests
	end
	bests = {}
	for id in pairs(str_playtime.ENDINGS) do
		bests[id] = {}
	end
	local prefix = records_key("")
	for _, k in ipairs(storage:get_keys()) do
		if k:sub(1, #prefix) == prefix then
			local name = k:sub(#prefix + 1)
			local records = load_records(name)
			for id in pairs(str_playtime.ENDINGS) do
				local best = ending_records(records, id).best
				if best then
					bests[id][name] = {seconds = tonumber(best.seconds), at = tonumber(best.at)}
				end
			end
		end
	end
	return bests
end

local function add_completion(name, id, seconds)
	local records = load_records(name)
	local rec = ending_records(records, id)
	local entry = {seconds = seconds, at = os.time()}
	if not rec.best or seconds < rec.best.seconds then
		rec.best = entry
		load_bests()[id][name] = {seconds = seconds, at = entry.at}
	end
	table.insert(rec.recent, 1, entry)
	for i = #rec.recent, RECENT_COUNT + 1, -1 do
		rec.recent[i] = nil
	end
	storage:set_string(records_key(name), core.write_json(records))
end

-- Keeps the first time only, and adds it to the completion records; does nothing for an untracked player
function str_playtime.record_ending(name, id)
	assert(str_playtime.ENDINGS[id], "str_playtime: unknown ending " .. tostring(id))
	local data = tracked_data(name)
	if data and not data.endings[id] then
		data.endings[id] = data.seconds
		save(name)
		add_completion(name, id, data.seconds)
	end
end

-- Fastest completion of the ending over all runs as {seconds, at}, or nil
function str_playtime.get_best(name, id)
	local best = ending_records(load_records(name), id).best
	return best and {seconds = tonumber(best.seconds), at = tonumber(best.at)}
end

-- Last completions of the ending (up to 5), newest first, as a list of {seconds, at}
function str_playtime.get_recent(name, id)
	local list = {}
	for _, entry in ipairs(ending_records(load_records(name), id).recent) do
		if valid_entry(entry) then
			list[#list + 1] = {seconds = tonumber(entry.seconds), at = tonumber(entry.at)}
		end
	end
	return list
end

-- Every player's best completion of the ending as a list of {name, seconds, at}, fastest first;
-- an equal time reached earlier ranks higher
function str_playtime.get_leaderboard(id)
	local list = {}
	for name, best in pairs(load_bests()[id] or {}) do
		list[#list + 1] = {name = name, seconds = best.seconds, at = best.at}
	end
	table.sort(list, function(a, b)
		if a.seconds ~= b.seconds then
			return a.seconds < b.seconds
		elseif a.at ~= b.at then
			return a.at < b.at
		end
		return a.name < b.name
	end)
	return list
end

local reset_listeners = {}

-- fn(name) after a new run starts through reset
function str_playtime.register_on_reset(fn)
	reset_listeners[#reset_listeners + 1] = fn
end

-- Starts a new tracked run at zero; an untracked player becomes tracked
function str_playtime.reset(name)
	cache[name] = fresh_run()
	save(name)
	for _, fn in ipairs(reset_listeners) do
		fn(name)
	end
end

-- Per-player setting: play time shown on the HUD (off by default)
function str_playtime.show_enabled(player)
	return player:get_meta():get_int(SHOW_KEY) == 1
end

function str_playtime.set_show(player, on)
	player:get_meta():set_int(SHOW_KEY, on and 1 or 0)
	for _, fn in ipairs(show_listeners) do
		fn(player)
	end
end

-- fn(player) runs after the show setting changes
function str_playtime.register_on_show_change(fn)
	show_listeners[#show_listeners + 1] = fn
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
		local data = load(player:get_player_name())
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
