-- Slice geometry (also loaded by the mapgen script). Slices are numbered from 0; slice 0 is the
-- original slice at constants.slice_z. Slice i sits in slot i (slot 1 skipped), at slice_z + pitch * slot.
local constants = dofile(core.get_modpath("str_utils") .. "/constants.lua")
local BASE_Z = constants.slice_z
local BACK_DEPTH = constants.back_depth
local PITCH = constants.slices.pitch
local MAX = constants.slices.max
local BLOCK = 16

local slices = {MAX = MAX}

-- Older worlds generated slot 1's z range as air (surface mode's block generate distance reaches it)
local function slot(i)
	return i == 0 and 0 or i + 1
end

local function slice_of_slot(s)
	if s == 0 then
		return 0
	end
	local i = s - 1
	if s >= 2 and i < MAX then
		return i
	end
end

local function valid(i)
	return type(i) == "number" and i == math.floor(i) and i >= 0 and i < MAX
end
slices.valid = valid

-- z of slice i's gameplay row
function slices.z(i)
	return BASE_Z + PITCH * slot(i)
end

-- The slice whose region (camera in front to the end of the backing wall) holds z, or nil
function slices.index(z)
	return slice_of_slot(math.floor((z - BASE_Z + PITCH / 2) / PITCH))
end

-- Gameplay row z of the slice holding z (slice 0's when none does)
function slices.base_z(z)
	return slices.z(slices.index(z) or 0)
end

-- Where the machine rests on slice i's mechanic shop pad
function slices.start_pos(i)
	return vector.new(constants.shop_x, constants.surface_y + 1, slices.z(i))
end

-- The slice whose liquid stop layer and gameplay row are in mapblock row bz, or nil
function slices.block_slice(bz)
	local i = slices.index(bz * BLOCK + BLOCK / 2)
	if i and math.floor((slices.z(i) - 1) / BLOCK) == bz then
		return i
	end
end

-- Slices whose generated z range (liquid stop to the end of the backing wall) meets z0..z1
function slices.overlapping(z0, z1)
	local list = {}
	local first = math.max(0, math.floor((z0 - BACK_DEPTH - BASE_Z) / PITCH))
	local last = math.floor((z1 + 1 - BASE_Z) / PITCH)
	for s = first, last do
		local i = slice_of_slot(s)
		if i then
			local sz = slices.z(i)
			if sz - 1 <= z1 and sz + BACK_DEPTH >= z0 then
				list[#list + 1] = i
			end
		end
	end
	return list
end

-- Slices offered to players (runtime only: the setting, clamped to 1..MAX)
function slices.count()
	local n = tonumber(core.settings:get("str_slices_count")) or constants.slices.default_count
	return math.max(1, math.min(MAX, math.floor(n)))
end

return slices
