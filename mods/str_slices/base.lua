-- Each player's current slice (player meta) and a record per slice (mod storage). The machine's
-- position is the truth: a driving player is in the slice their machine is in.
local slices = str_utils.slices
local storage = core.get_mod_storage()

local META_KEY = "str_slices:slice"
local RECORD_PREFIX = "slice:"
-- Seconds between marking the slices with players in them as used (and saving dig counts)
local TICK = 60

-- player name -> slice
local cache = {}
-- slice -> {used = os.time, reset = os.time, dug = count since the last reset, broken = bool}
local records = {}
local dirty = {}

-- Players see slices numbered from 1
function str_slices.label(i)
	return "Slice " .. (i + 1)
end

function str_slices.count()
	return slices.count()
end

local function record(i)
	local rec = records[i]
	if not rec then
		local raw = storage:get_string(RECORD_PREFIX .. i)
		rec = raw ~= "" and core.parse_json(raw) or nil
		if type(rec) ~= "table" then
			rec = {}
		end
		records[i] = rec
	end
	return rec
end

-- Copy of slice i's record: {used, reset, dug, broken}, each may be nil
function str_slices.get_record(i)
	return table.copy(record(i))
end

local function save_dirty()
	for i in pairs(dirty) do
		storage:set_string(RECORD_PREFIX .. i, core.write_json(record(i)))
	end
	dirty = {}
end

local function touch(i, field, value)
	record(i)[field] = value
	dirty[i] = true
end

local function set(player, i)
	local name = player:get_player_name()
	if cache[name] ~= i then
		cache[name] = i
		player:get_meta():set_int(META_KEY, i)
	end
end

-- Slice the player is in (0 for saves from before slices)
function str_slices.get(player)
	local name = player:get_player_name()
	local pos = str_mode.get(player) == "vehicle" and str_machine.get_pos(player)
	local here = pos and slices.index(pos.z)
	if here then
		if cache[name] ~= nil and cache[name] ~= here then
			core.log("action", ("str_slices: %s is now in slice %d"):format(name, here))
		end
		set(player, here)
		return here
	end
	if cache[name] == nil then
		local i = player:get_meta():get_int(META_KEY)
		cache[name] = slices.valid(i) and i or 0
	end
	return cache[name]
end

-- Where the machine rests on the shop pad of the player's slice
function str_slices.start_pos(player)
	return slices.start_pos(str_slices.get(player))
end

-- Names of the online players in slice i (on foot in their workshop counts as their slice)
function str_slices.players_in(i)
	local list = {}
	for _, player in ipairs(core.get_connected_players()) do
		if str_slices.get(player) == i then
			list[#list + 1] = player:get_player_name()
		end
	end
	table.sort(list)
	return list
end

-- str_sleep: slice i's ground was reset
function str_slices.note_reset(i)
	touch(i, "reset", os.time())
	touch(i, "dug", 0)
	save_dirty()
end

function str_slices.mark_used(i)
	touch(i, "used", os.time())
end

-- A slice whose shop pad is missing (its z range was generated empty by an older version) is not offered
function str_slices.mark_broken(i)
	touch(i, "broken", true)
	save_dirty()
end

str_machine.register_on_dig(function(_, pos)
	local i = slices.index(pos.z)
	if i then
		touch(i, "dug", (record(i).dug or 0) + 1)
	end
end)

-- The saved machine position decides the slice; both are player meta, so they are saved together
core.register_on_joinplayer(function(player)
	local i = slices.index(str_machine.get_saved_pos(player).z) or 0
	local stored = player:get_meta():get_int(META_KEY)
	if stored ~= i then
		core.log("action", ("str_slices: %s joined in slice %d (meta said %d)"):format(player:get_player_name(), i, stored))
	end
	set(player, i)
	str_slices.mark_used(i)
end)

core.register_on_leaveplayer(function(player)
	local name = player:get_player_name()
	str_slices.mark_used(str_slices.get(player))
	cache[name] = nil
end)

local timer = 0
core.register_globalstep(function(dtime)
	timer = timer + dtime
	if timer < TICK then
		return
	end
	timer = 0
	for _, player in ipairs(core.get_connected_players()) do
		str_slices.mark_used(str_slices.get(player))
	end
	save_dirty()
end)

core.register_on_shutdown(function()
	for _, player in ipairs(core.get_connected_players()) do
		str_slices.mark_used(str_slices.get(player))
	end
	save_dirty()
end)
