local BLOCK = core.MAP_BLOCKSIZE
local slices = str_utils.slices
local SURFACE_Y = str_utils.constants.surface_y
local STOP_NODE = "str_elevators:stop"

-- Name of a connected player in the slice who is below ground (or riding an elevator), or nil
local function someone_below(slice)
	for _, player in ipairs(core.get_connected_players()) do
		local name = player:get_player_name()
		local pos = str_mode.get(player) == "vehicle" and str_machine.get_pos(player) or player:get_pos()
		if str_slices.get(player) == slice and (pos.y < SURFACE_Y or str_elevators.is_traveling(name)) then
			return name
		end
	end
end

-- Regenerates everything below y = 0 in the slice, lazily: each slice mapblock is redone the next time it
-- activates. Returns the new cycle, or nil and the reason it can't happen yet.
function str_sleep.reset_world(slice)
	local below = someone_below(slice)
	if below then
		return nil, ("Everyone in %s must be above ground first (%s is below)."):format(str_slices.label(slice), below)
	end
	local cycle = str_worldgen.next_cycle(slices.z(slice))
	str_slices.note_reset(slice)
	core.log("action", ("str_sleep: reset slice %d to cycle %d"):format(slice, cycle))
	return cycle
end

-- Puts back the elevator stops inside minp..maxp, with the slice cell in front cleared
local function restore_stops(minp, maxp)
	for _, i in ipairs(slices.overlapping(minp.z, maxp.z)) do
		local slice_z = slices.z(i)
		local z = slice_z + 1
		if z >= minp.z and z <= maxp.z then
			for _, entry in ipairs(str_elevators.all(i)) do
				if entry.x >= minp.x and entry.x <= maxp.x then
					for _, stop in ipairs(entry.net.stops) do
						if stop.y >= minp.y and stop.y <= maxp.y and stop.y < -1 then
							str_elevators.put(vector.new(entry.x, stop.y, z), STOP_NODE)
							local front = vector.new(entry.x, stop.y, slice_z)
							core.set_node(front, {name = "air"})
							str_nodes.refresh_shapes(front)
						end
					end
				end
			end
		end
	end
end

core.register_lbm({
	name = "str_sleep:regenerate",
	label = "Regenerate the ground after a world reset",
	nodenames = {"group:" .. str_groups.LIQUID_STOP},
	run_at_every_load = true,
	bulk_action = function(pos_list)
		local bp = vector.floor(vector.divide(pos_list[1], BLOCK))
		local i = slices.block_slice(bp.z)
		local mark = bp.y < 0 and i and str_worldgen.block_mark(bp)
		if not mark or mark == str_worldgen.current_mark(slices.z(i)) then
			return
		end
		local minp, maxp = str_worldgen.regenerate_block(bp)
		if minp then
			restore_stops(minp, maxp)
		end
	end,
})

-- Someone who logged off underground may come back after a reset: redo their block now and free the machine's cell
core.register_on_joinplayer(function(player)
	local cell = vector.round(str_machine.get_saved_pos(player))
	if cell.y >= SURFACE_Y then
		return
	end
	core.emerge_area(cell, cell, function(_, _, calls_remaining)
		if calls_remaining > 0 then
			return
		end
		local slice_z = slices.base_z(cell.z)
		local bp = vector.floor(vector.divide(vector.new(cell.x, cell.y, slice_z - 1), BLOCK))
		local mark = str_worldgen.block_mark(bp)
		if mark and mark ~= str_worldgen.current_mark(slice_z) then
			local minp, maxp = str_worldgen.regenerate_block(bp)
			if minp then
				restore_stops(minp, maxp)
			end
		end
		local def = core.registered_nodes[core.get_node(cell).name]
		if not def or def.walkable ~= false then
			core.set_node(cell, {name = "air"})
			str_nodes.refresh_shapes(cell)
		end
	end)
end)

-- Chunks the mapgen makes fresh (e.g. after blocks were deleted) get their stops back too
core.register_on_generated(function(minp, maxp)
	if minp.y < 0 then
		restore_stops(minp, vector.new(maxp.x, math.min(maxp.y, -1), maxp.z))
	end
end)
