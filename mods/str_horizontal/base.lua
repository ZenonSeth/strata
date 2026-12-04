local FORMNAME = "str_horizontal:main"
local NODE = "str_horizontal:waypoint"
local ITEM = "str_horizontal:waypoint"
local slices = str_utils.slices
local SURFACE_Y = str_utils.constants.surface_y
local MIN_DISTANCE = str_horizontal.MIN_DISTANCE
local NAME_MAX = 24

local esc = core.formspec_escape

core.register_node(NODE, {
	description = "Waypoint",
	tiles = {"str_horizontal_waypoint.png"},
	groups = {not_in_creative_inventory = 1},
	diggable = false,
	is_ground_content = false,
	str_interact = "waypoint",
})

local function node_pos(x, y, slice)
	return vector.new(x, y, slices.z(slice) + 1)
end

local function target_pos(player)
	local pos = str_machine.get_pos(player)
	return pos and vector.round(vector.new(pos.x, pos.y, slices.base_z(pos.z) + 1))
end

-- Window state per player: {x, y, selected (x of the chosen destination), message}
local open_at = {}

local function still_there(st)
	return core.get_node(node_pos(st.x, st.y, st.slice)).name == NODE and str_horizontal.get(st.x, st.slice) ~= nil
end

-- Private waypoints are only shown to their owner
local function visible(wp, player_name)
	return not wp.owner or wp.owner == player_name or not str_horizontal.is_private(wp.owner)
end

-- Every waypoint the player may use, nearest first, so the current one (marked) leads the list
local function destinations(st, player_name)
	local list = {}
	for _, wp in ipairs(str_horizontal.all(st.slice)) do
		if visible(wp, player_name) then
			wp.distance = math.abs(wp.x - st.x)
			wp.current = wp.x == st.x
			list[#list + 1] = wp
		end
	end
	table.sort(list, function(a, b) return a.distance < b.distance end)
	return list
end

local PAD = 0.7
local WIDTH = 10
local TABLE_H = 3.4
local FIELD_W, BUTTON_W, BUTTON_GAP = 5.6, 2.8, 0.2
local TABLE_COLUMNS = {
	{title = "Destination", spec = "text,width=14,padding=0.3"},
	{title = "Distance", spec = "text,width=8,padding=0.3"},
}
local ROW_H = 0.8
local HEIGHT = str_gui.CONTENT_Y + 0.1 + ROW_H + 0.3 + TABLE_H + 0.3 + 0.6 + 0.3 + ROW_H + 0.4
local ACCESS_W = 3.4

local function build(player_name)
	local st = open_at[player_name]
	local wp = str_horizontal.get(st.x, st.slice)
	local own = wp.owner == player_name
	local height = HEIGHT + (own and ROW_H + 0.3 or 0)
	local fs = {str_gui.header(WIDTH, height, "Waypoint")}
	local y = str_gui.CONTENT_Y + 0.1
	local buttons_y = height - ROW_H - 0.4
	if own then
		fs[#fs + 1] = "field_close_on_enter[name;false]"
		fs[#fs + 1] = str_gui.input_bg(PAD, y, FIELD_W, ROW_H)
		fs[#fs + 1] = ("field[%g,%g;%g,%g;name;;%s]"):format(PAD, y, FIELD_W, ROW_H, esc(wp.name))
		fs[#fs + 1] = ("button[%g,%g;%g,%g;rename;Rename]"):format(PAD + FIELD_W + BUTTON_GAP, y, BUTTON_W, ROW_H)
		y = y + ROW_H + 0.3
		fs[#fs + 1] = "style_type[label;valign=center]"
		fs[#fs + 1] = ("label[%g,%g;%g,%g;%s]"):format(PAD, y, WIDTH - 2 * PAD - ACCESS_W - BUTTON_GAP, ROW_H,
			esc("All your waypoints:"))
		fs[#fs + 1] = "style_type[label;valign=top]"
		fs[#fs + 1] = ("button[%g,%g;%g,%g;access;%s]"):format(WIDTH - PAD - ACCESS_W, y, ACCESS_W, ROW_H,
			str_horizontal.is_private(player_name) and "Access: Private" or "Access: Public")
	else
		fs[#fs + 1] = ("label[%g,%g;%s]"):format(PAD, y + ROW_H / 2, esc(wp.name .. " - Owner: " .. (wp.owner or "")))
	end
	local rows, selected, can_go = {}, 0, false
	for i, dest in ipairs(destinations(st, player_name)) do
		rows[i] = {cells = dest.current and {dest.name .. " (Current)", ""}
			or {dest.name, ("%d m %s"):format(dest.distance, dest.x < st.x and "west" or "east")}}
		if dest.x == st.selected then
			selected, can_go = i, not dest.current
		end
	end
	fs[#fs + 1] = str_gui.list_table({
		x = PAD, y = y + ROW_H + 0.3, w = WIDTH - 2 * PAD, h = TABLE_H, name = "dests",
		columns = TABLE_COLUMNS, rows = rows, selected = selected,
	})
	local button_x = PAD
	if can_go then
		fs[#fs + 1] = ("button[%g,%g;%g,%g;go;Go]"):format(button_x, buttons_y, BUTTON_W, ROW_H)
	end
	button_x = button_x + BUTTON_W + BUTTON_GAP
	if own then
		fs[#fs + 1] = ("button[%g,%g;%g,%g;pickup;Pick up]"):format(button_x, buttons_y, BUTTON_W, ROW_H)
	end
	fs[#fs + 1] = ("button_exit[%g,%g;%g,%g;done;Done]"):format(
		button_x + BUTTON_W + BUTTON_GAP, buttons_y, BUTTON_W, ROW_H)
	if st.message then
		fs[#fs + 1] = ("label[%g,%g;%s]"):format(PAD, buttons_y - 0.4, esc(st.message))
	end
	return table.concat(fs)
end

local function show(player_name, message)
	open_at[player_name].message = message
	core.show_formspec(player_name, FORMNAME, build(player_name))
end

local function open(player, pos)
	local name = player:get_player_name()
	local slice = slices.index(pos.z) or 0
	local wp = str_horizontal.get(pos.x, slice)
	if core.get_node(pos).name ~= NODE or str_elevators.is_traveling(name) or not wp then
		return
	end
	if not wp.owner then
		wp.owner = name
		str_horizontal.save(pos.x, slice, wp)
	end
	if not visible(wp, name) then
		str_utils.show_popup(name, "This waypoint is private.", 2, true)
		return
	end
	open_at[name] = {x = pos.x, y = pos.y, slice = slice}
	show(name)
end

str_interact.register("waypoint", {label = "Waypoint", on_use = open})

local function pick_up(player, st)
	local name = player:get_player_name()
	local wp = str_horizontal.get(st.x, st.slice)
	if not wp or wp.owner ~= name then
		return
	end
	local stack = ItemStack(ITEM)
	if not str_hotbar.room_for(player, stack) then
		show(name, "Your inventory is full.")
		return
	end
	str_elevators.restore(node_pos(st.x, st.y, st.slice))
	str_horizontal.save(st.x, st.slice, nil)
	str_hotbar.give(player, stack)
	open_at[name] = nil
	core.close_formspec(name, FORMNAME)
end

local function rename(st, text, player_name)
	local wp = str_horizontal.get(st.x, st.slice)
	local clean = text:gsub("[^%w _'%-%.]", ""):sub(1, NAME_MAX):match("^%s*(.-)%s*$")
	if not wp or clean == "" or wp.owner ~= player_name then
		return
	end
	wp.name = clean
	str_horizontal.save(st.x, st.slice, wp)
end

local function go(player, st)
	if not st.selected then
		return
	end
	local name = player:get_player_name()
	for _, dest in ipairs(destinations(st, name)) do
		if dest.x == st.selected and not dest.current then
			open_at[name] = nil
			core.close_formspec(name, FORMNAME)
			str_elevators.travel_to(player, vector.new(dest.x, dest.y, slices.z(st.slice)), dest.distance)
			return
		end
	end
end

core.register_on_player_receive_fields(function(player, formname, fields)
	if formname ~= FORMNAME then
		return
	end
	local name = player:get_player_name()
	if fields.quit then
		open_at[name] = nil
		return
	end
	local st = open_at[name]
	if not st or str_elevators.is_traveling(name) or not still_there(st) then
		open_at[name] = nil
		core.close_formspec(name, FORMNAME)
		return
	end
	if fields.pickup then
		pick_up(player, st)
	elseif fields.rename or fields.key_enter_field == "name" then
		rename(st, fields.name or "", name)
		show(name)
	elseif fields.access then
		if str_horizontal.get(st.x, st.slice).owner == name then
			str_horizontal.set_private(name, not str_horizontal.is_private(name))
		end
		show(name)
	elseif fields.go then
		go(player, st)
	elseif fields.dests then
		local event = core.explode_table_event(fields.dests)
		if event.type == "CHG" or event.type == "DCL" then
			local dest = destinations(st, name)[event.row]
			st.selected = dest and dest.x
			if event.type == "DCL" and dest then
				go(player, st)
			else
				show(name)
			end
		end
	end
end)

core.register_on_leaveplayer(function(player)
	open_at[player:get_player_name()] = nil
end)

-- Returns a problem text, or nil once the waypoint is placed
local function place(player, pos)
	if pos.y < SURFACE_Y then
		return "A waypoint must be at or above the surface."
	end
	local player_name = player:get_player_name()
	local slice = slices.index(pos.z) or 0
	if str_horizontal.get(pos.x, slice) then
		return "This column already has a waypoint."
	end
	if str_horizontal.within(pos.x, MIN_DISTANCE, player_name, slice) then
		return ("Your waypoints must be %d metres apart."):format(MIN_DISTANCE)
	end
	if not (str_elevators.is_ground(vector.offset(pos, 0, -1, 0)) and str_elevators.is_clearable(pos)) then
		return "A waypoint can't be placed here."
	end
	if str_groups.at(vector.offset(pos, 0, 0, -1), str_groups.CARGO_CRATE) then
		return "A cargo crate is in the way."
	end
	str_elevators.put(pos, NODE)
	str_horizontal.save(pos.x, slice, {y = pos.y, name = "Waypoint " .. str_horizontal.next_number(), owner = player_name})
	open(player, pos)
end

core.register_craftitem(ITEM, {
	description = "Waypoint\nPlaced behind the machine at the surface; travel between all waypoints",
	inventory_image = "str_horizontal_waypoint.png",
	on_use = function(itemstack, user)
		if not user or str_mode.get(user) ~= "vehicle" or str_machine.is_dead(user)
				or str_elevators.is_traveling(user:get_player_name()) or str_machine.blocked_on_surface(user) then
			return
		end
		local pos = target_pos(user)
		if not pos then
			return
		end
		local problem = place(user, pos)
		if problem then
			str_utils.show_popup(user:get_player_name(), problem, 2, true)
			return
		end
		itemstack:take_item()
		return itemstack
	end,
	on_drop = function(itemstack) return itemstack end,
})

-- Removes the player's waypoints and forgets their privacy setting
function str_horizontal.remove_owned(name)
	for _, wp in ipairs(str_horizontal.all()) do
		if wp.owner == name then
			local pos = node_pos(wp.x, wp.y, wp.slice)
			core.load_area(pos)
			if core.get_node(pos).name == NODE then
				str_elevators.restore(pos)
			end
			str_horizontal.save(wp.x, wp.slice, nil)
		end
	end
	str_horizontal.set_private(name, false)
end

-- Waypoints lost while their record stayed come back on start
core.after(0, function()
	for _, wp in ipairs(str_horizontal.all()) do
		local pos = node_pos(wp.x, wp.y, wp.slice)
		core.emerge_area(pos, pos, function(_, _, remaining)
			local now = remaining == 0 and str_horizontal.get(wp.x, wp.slice)
			if now and now.y == wp.y and core.get_node(pos).name ~= NODE and str_elevators.is_clearable(pos) then
				str_elevators.put(pos, NODE)
				core.log("action", "str_horizontal: put back missing waypoint at " .. core.pos_to_string(pos))
			end
		end)
	end
end)
