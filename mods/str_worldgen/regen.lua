local BLOCK = core.MAP_BLOCKSIZE
local slices = str_utils.slices

-- Loaded on first use, once every node is registered
local terrain, c_air
local data, param2, out, out2 = {}, {}, {}, {}
local regen_listeners = {}

-- fn(minp, maxp) runs after regenerate_block rewrites that area
function str_worldgen.register_on_regenerate(fn)
	regen_listeners[#regen_listeners + 1] = fn
end

-- The cycle mark (mod 256) of slice mapblock bp, or nil if it has no liquid stop corner. The mark sits
-- in the liquid stop layer in front of the slice, at the mapblock's lowest x and y corner.
function str_worldgen.block_mark(bp)
	local i = slices.block_slice(bp.z)
	if not i then
		return nil
	end
	local node = core.get_node(vector.new(bp.x * BLOCK, bp.y * BLOCK, slices.z(i) - 1))
	return core.get_item_group(node.name, str_groups.LIQUID_STOP) > 0 and node.param2 or nil
end

function str_worldgen.current_mark(z)
	return str_worldgen.get_cycle(z) % 256
end

-- Regenerates slice mapblock bp and the backing wall behind it with its slice's current cycle, clearing
-- their node meta. Only blocks below y = 0 are touched. Returns the regenerated minp, maxp.
function str_worldgen.regenerate_block(bp)
	local i = slices.block_slice(bp.z)
	if bp.y >= 0 or not i then
		return nil
	end
	local slice_z = slices.z(i)
	terrain = terrain or dofile(str_worldgen.modpath .. "/terrain.lua")
	c_air = c_air or core.get_content_id("air")
	local minp = vector.new(bp.x * BLOCK, bp.y * BLOCK, bp.z * BLOCK)
	local maxp = vector.new(minp.x + BLOCK - 1, minp.y + BLOCK - 1, slice_z + terrain.BACK_DEPTH)

	-- The neighbours are only read (the rock shapes on the edges need them); dst writes just the column
	local src = core.get_voxel_manip(vector.subtract(minp, 1), vector.add(maxp, 1))
	local area = VoxelArea(src:get_emerged_area())
	src:get_data(data)
	src:get_param2_data(param2)
	for i in area:iterp(minp, maxp) do
		data[i], param2[i] = c_air, 0
	end
	terrain.generate(data, param2, area, minp, maxp, str_worldgen.get_cycle(slice_z), i)

	local dst = core.get_voxel_manip(minp, maxp)
	local dst_area = VoxelArea(dst:get_emerged_area())
	dst:get_data(out)
	dst:get_param2_data(out2)
	for z = minp.z, maxp.z do
		for y = minp.y, maxp.y do
			local i, j = dst_area:index(minp.x, y, z), area:index(minp.x, y, z)
			for _ = minp.x, maxp.x do
				out[i], out2[i] = data[j], param2[j]
				i, j = i + 1, j + 1
			end
		end
	end
	for _, pos in ipairs(core.find_nodes_with_meta(minp, maxp)) do
		core.get_meta(pos):from_table(nil)
	end
	dst:set_data(out)
	dst:set_param2_data(out2)
	dst:write_to_map(true)
	for _, fn in ipairs(regen_listeners) do
		fn(minp, maxp)
	end
	return minp, maxp
end
