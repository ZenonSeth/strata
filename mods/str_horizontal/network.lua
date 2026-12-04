-- One waypoint per x column of each slice, in mod storage (slice 0 under the old "wp:<x>" keys, others
-- "wp:<slice>:<x>"): {y = y of the node, name = text, owner = player name}
-- Older saves have no owner; the first player to open the waypoint claims it
local storage = core.get_mod_storage()

-- Nodes between two waypoints along x
str_horizontal.MIN_DISTANCE = 100

-- x rounded from just below 0 is -0, which must share the column's key with 0
local function key(x, slice)
	assert(slice, "str_horizontal: waypoint key without a slice")
	x = x == 0 and 0 or x
	return slice == 0 and ("wp:" .. x) or ("wp:%d:%s"):format(slice, x)
end

-- Slice and x of a waypoint key, or nil
local function parse_key(field)
	local slice, x = field:match("^wp:(%d+):(.+)$")
	if slice then
		return tonumber(slice), tonumber(x)
	end
	x = tonumber(field:match("^wp:(.+)$"))
	if x then
		return 0, x
	end
end

-- Older saves may hold a column under a non-canonical key ("wp:-0")
for _, field in ipairs(storage:get_keys()) do
	local slice, x = parse_key(field)
	if x and key(x, slice) ~= field then
		local raw = storage:get_string(field)
		if storage:get_string(key(x, slice)) == "" then
			storage:set_string(key(x, slice), raw)
		else
			core.log("warning", ("str_horizontal: dropped duplicate waypoint %s: %s"):format(field, raw))
		end
		storage:set_string(field, "")
	end
end

function str_horizontal.get(x, slice)
	local raw = storage:get_string(key(x, slice))
	return raw ~= "" and core.parse_json(raw) or nil
end

-- A nil waypoint deletes it
function str_horizontal.save(x, slice, wp)
	storage:set_string(key(x, slice), wp and core.write_json(wp) or "")
end

-- Next number for default names
function str_horizontal.next_number()
	local n = storage:get_int("counter") + 1
	storage:set_int("counter", n)
	return n
end

-- Whether a waypoint of owner (or an unowned one) in the slice is closer than distance to x
function str_horizontal.within(x, distance, owner, slice)
	for field in pairs(storage:to_table().fields) do
		local other_slice, other = parse_key(field)
		if other and other_slice == slice and math.abs(other - x) < distance then
			local wp = str_horizontal.get(other, slice)
			if wp and (not wp.owner or wp.owner == owner) then
				return true
			end
		end
	end
	return false
end

-- One setting per player for all their waypoints; public by default
function str_horizontal.is_private(player_name)
	return storage:get_string("private:" .. player_name) == "1"
end

function str_horizontal.set_private(player_name, private)
	storage:set_string("private:" .. player_name, private and "1" or "")
end

-- Every waypoint of the slice (of all slices if nil): {slice =, x =, y =, name =, owner =}
function str_horizontal.all(slice)
	local list = {}
	for field in pairs(storage:to_table().fields) do
		local s, x = parse_key(field)
		local wp = x and (slice == nil or s == slice) and str_horizontal.get(x, s)
		if wp then
			list[#list + 1] = {slice = s, x = x, y = wp.y, name = wp.name, owner = wp.owner}
		end
	end
	table.sort(list, function(a, b) return a.x < b.x end)
	return list
end
