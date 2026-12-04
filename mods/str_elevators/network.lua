-- One network per x column of each slice, in mod storage (slice 0 under the old "net:<x>" keys, others "net:<slice>:<x>"):
-- {top = y of the surface station, stops = {{y =, name =, owner =}, ...}, counter = n, owner =, private = bool}
-- Older saves have no owners; the first player to open a station claims them
local storage = core.get_mod_storage()

-- Nodes between a stop and every other stop or the surface station
str_elevators.MIN_DISTANCE = 250
-- Nodes between two surface stations along x
str_elevators.MIN_X_DISTANCE = 200

-- x rounded from just below 0 is -0, which must share the column's key with 0
local function key(x, slice)
	assert(slice, "str_elevators: network key without a slice")
	x = x == 0 and 0 or x
	return slice == 0 and ("net:" .. x) or ("net:%d:%s"):format(slice, x)
end

-- Slice and x of a network key, or nil
local function parse_key(field)
	local slice, x = field:match("^net:(%d+):(.+)$")
	if slice then
		return tonumber(slice), tonumber(x)
	end
	x = tonumber(field:match("^net:(.+)$"))
	if x then
		return 0, x
	end
end

-- Older saves may hold a column under a non-canonical key ("net:-0")
for _, field in ipairs(storage:get_keys()) do
	local slice, x = parse_key(field)
	if x and key(x, slice) ~= field then
		local raw = storage:get_string(field)
		if storage:get_string(key(x, slice)) == "" then
			storage:set_string(key(x, slice), raw)
		else
			core.log("warning", ("str_elevators: dropped duplicate network %s: %s"):format(field, raw))
		end
		storage:set_string(field, "")
	end
end

function str_elevators.get_network(x, slice)
	local raw = storage:get_string(key(x, slice))
	local net = raw ~= "" and core.parse_json(raw) or nil
	if net then
		net.stops = net.stops or {}
	end
	return net
end

-- A nil network deletes it
function str_elevators.save_network(x, slice, net)
	storage:set_string(key(x, slice), net and core.write_json(net) or "")
end

-- Whether a network of owner (or an unowned one) in the slice has its column closer than distance to x
function str_elevators.network_within(x, distance, owner, slice)
	for field in pairs(storage:to_table().fields) do
		local other_slice, other = parse_key(field)
		if other and other_slice == slice and math.abs(other - x) < distance then
			local net = str_elevators.get_network(other, slice)
			if net and (not net.owner or net.owner == owner) then
				return true
			end
		end
	end
	return false
end

-- Every network of the slice (of all slices if nil): {slice =, x =, net =}
function str_elevators.all(slice)
	local list = {}
	for field in pairs(storage:to_table().fields) do
		local s, x = parse_key(field)
		local net = x and (slice == nil or s == slice) and str_elevators.get_network(x, s)
		if net then
			list[#list + 1] = {slice = s, x = x, net = net}
		end
	end
	return list
end

function str_elevators.stop_index(net, y)
	for i, stop in ipairs(net.stops) do
		if stop.y == y then
			return i
		end
	end
end

-- Every place the network reaches, highest first: {y =, name =, surface = bool}
function str_elevators.destinations(net)
	local list = {{y = net.top, name = "Surface", surface = true}}
	for _, stop in ipairs(net.stops) do
		list[#list + 1] = {y = stop.y, name = stop.name}
	end
	table.sort(list, function(a, b) return a.y > b.y end)
	return list
end
