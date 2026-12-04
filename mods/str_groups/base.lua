str_groups.CARGO_CRATE = "cargo_crate"
-- Interior nodes whose name is per-player state (e.g. door open/closed), kept across sessions by str_interior_storage
str_groups.SAVED_STATE = "str_saved_state"
-- The invisible layer in front of the slice that keeps liquids in it, plain or glowing
str_groups.LIQUID_STOP = "str_liquid_stop"
-- Items carried in the hand hotbar (on foot); items without it belong to the machine hotbar
str_groups.FOOT_ITEM = "str_foot_item"
-- Interior nodes that block pointing; items that place on them make this group pointable
str_groups.BLOCKING = "str_blocking"
-- Interior floors and counters that placed decoration can stand on
str_groups.FLOOR = "str_floor"
str_groups.COUNTER = "str_counter"
-- The workshop's concrete floor only (no grate, no home floor)
str_groups.SHOP_FLOOR = "str_shop_floor"
-- Natural surface ground (grass, snow, sand) that rocket sites can be built on
str_groups.SURFACE = "str_surface"

-- Whether the node at pos is in group
function str_groups.at(pos, group)
	return core.get_item_group(core.get_node(pos).name, group) > 0
end
