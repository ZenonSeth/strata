local FORMNAME = "str_elevators:main"
local META_NODE, META_PARAM2 = "str_elevators:backing", "str_elevators:backing_param2"
local slices = str_utils.slices
local SURFACE_Y = str_utils.constants.surface_y
local MIN_DISTANCE = str_elevators.MIN_DISTANCE
local MIN_X_DISTANCE = str_elevators.MIN_X_DISTANCE
local NAME_MAX = 24

local esc = core.formspec_escape

local NODES = {
	surface_low = {kind = "surface", description = "Elevator Surface (lower)"},
	surface_high = {kind = "surface", description = "Elevator Surface (upper)"},
	stop = {kind = "stop", description = "Elevator Stop", light = 13},
}
local kind_of_node = {}
for id, def in pairs(NODES) do
	local name = "str_elevators:" .. id
	kind_of_node[name] = def.kind
	local node = {
		description = def.description,
		tiles = {"str_elevators_" .. id .. ".png"},
		groups = {not_in_creative_inventory = 1},
		diggable = false,
		is_ground_content = false,
		str_interact = "elevator",
		light_source = def.light,
	}
	if id == "surface_high" then
		node.drawtype = "nodebox"
		node.node_box = {type = "fixed", fixed = str_elevators.surface_high_boxes}
		node.paramtype = "light"
		node.sunlight_propagates = true
		node.tiles = {}
		for i, face in ipairs({"top", "bottom", "left", "right", "back", "front"}) do
			node.tiles[i] = "str_elevators_surface_high_" .. face .. ".png"
		end
	end
	core.register_node(name, node)
end

local ITEMS = {surface = "str_elevators:surface_station", stop = "str_elevators:stop_station"}

local rock, cover = {}, {}
for _, stratum in ipairs(str_nodes.data.strata) do
	rock["str_nodes:" .. stratum.name] = true
	if stratum.hot then
		rock[str_nodes.data.hot_node(stratum.name)] = true
	end
end
for _, biome in ipairs(str_utils.constants.biomes) do
	cover["str_nodes:surface_" .. biome.name] = true
	cover["str_nodes:surface_" .. biome.name .. "_back"] = true
end

local function is_rock(pos)
	return rock[core.get_node(pos).name] == true
end

-- Rock or the hill's surface cover
local function is_ground(pos)
	local name = core.get_node(pos).name
	return rock[name] == true or cover[name] == true
end

-- What a surface station may replace: ground, air, grass and bushes and trees; never buildings, pads or interactables
local function is_clearable(pos)
	local name = core.get_node(pos).name
	return rock[name] or cover[name] or name == "air" or name:find("^str_decor:") ~= nil
end

local function offset_y(pos, dy)
	return vector.offset(pos, 0, dy, 0)
end

-- Sets name at pos, remembering the ground it replaces (anything else restores as air)
local function put(pos, name)
	local old = core.get_node(pos)
	core.set_node(pos, {name = name})
	if rock[old.name] or cover[old.name] then
		local meta = core.get_meta(pos)
		meta:set_string(META_NODE, old.name)
		meta:set_int(META_PARAM2, old.param2)
	end
end

local function restore(pos)
	local meta = core.get_meta(pos)
	local backing = meta:get_string(META_NODE)
	if backing ~= "" then
		core.set_node(pos, {name = backing, param2 = meta:get_int(META_PARAM2)})
	else
		core.set_node(pos, {name = "air"})
	end
end

str_elevators.is_ground, str_elevators.is_clearable = is_ground, is_clearable
str_elevators.put, str_elevators.restore = put, restore

-- Cell behind the machine, or nil if the machine is not driving
local function target_pos(player)
	local pos = str_machine.get_pos(player)
	return pos and vector.round(vector.new(pos.x, pos.y, slices.base_z(pos.z) + 1))
end

-- Window state per player: {kind, x, y (the stop, or the surface station's lower node), confirm, message, scroll}
local open_at = {}

local function station_at(pos)
	local name = core.get_node(pos).name
	local kind = kind_of_node[name]
	if not kind then
		return nil
	end
	local y = name == "str_elevators:surface_high" and pos.y - 1 or pos.y
	return {kind = kind, x = pos.x, y = y, slice = slices.index(pos.z) or 0}
end

-- The nodes that make up a station
local function station_nodes(st)
	local pos = vector.new(st.x, st.y, slices.z(st.slice) + 1)
	if st.kind == "surface" then
		return {pos, offset_y(pos, 1)}
	end
	return {pos}
end

local function still_there(st)
	for _, pos in ipairs(station_nodes(st)) do
		if not kind_of_node[core.get_node(pos).name] then
			return false
		end
	end
	return true
end

-- Every place on the network for the window's list; the station itself is marked current
local function destinations(st, net)
	local list = str_elevators.destinations(net)
	for _, dest in ipairs(list) do
		dest.current = dest.y == st.y
	end
	return list
end

local function is_live(st, net)
	return net ~= nil and (st.kind == "surface" or str_elevators.stop_index(net, st.y) ~= nil)
end

-- A stop's owner is also kept in its node meta, so it stays known once the stop is disconnected
local OWNER_META = "str_elevators:owner"

local function stop_record(net, y)
	local i = net and str_elevators.stop_index(net, y)
	return i and net.stops[i] or nil
end

local function stop_node_meta(st)
	return core.get_meta(vector.new(st.x, st.y, slices.z(st.slice) + 1))
end

-- The network's owner for a surface station, the stop's own for a stop; "" when unknown
local function station_owner(st, net)
	if st.kind == "surface" then
		return net and net.owner or ""
	end
	local stop = stop_record(net, st.y)
	return stop and stop.owner or stop_node_meta(st):get_string(OWNER_META)
end

local function can_ride(net, name)
	return not net.private or net.owner == name
end

-- The network owner may also clear other players' stops off their network
local function can_pick_up(st, net, name)
	local owner = station_owner(st, net)
	return owner == "" or owner == name or (st.kind == "stop" and net ~= nil and net.owner == name)
end

-- Older saves have no owners: the first player to open a station claims its network and the stop
local function claim(st, net, name)
	if not net then
		return
	end
	local changed = false
	if not net.owner then
		net.owner, changed = name, true
	end
	local stop = st.kind == "stop" and stop_record(net, st.y)
	if stop and not stop.owner then
		stop.owner, changed = name, true
		stop_node_meta(st):set_string(OWNER_META, name)
	end
	if changed then
		str_elevators.save_network(st.x, st.slice, net)
	end
end

local PAD = 0.4
local WIDTH, HEIGHT = 12.2, 8.4
local COMPACT_W, COMPACT_H = 9.2, 4.8
local CLOSE_W, CLOSE_H = 2.6, 0.8
local PANEL_Y = str_gui.CONTENT_Y
local FOOTER_Y = HEIGHT - PAD - CLOSE_H
local PANEL_H = FOOTER_Y - 0.3 - PANEL_Y
local LEFT_X, LEFT_W = PAD, 6.2
local SCROLL_W, SCROLL_GAP = 0.35, 0.12
local VIEW_W = LEFT_W - SCROLL_W - SCROLL_GAP
local CARD_H, CARD_GAP, CARD_ICON = 1.05, 0.12, 0.72
local RIGHT_X = LEFT_X + LEFT_W + 0.25
local RIGHT_W = WIDTH - PAD - RIGHT_X
local INFO_PAD = 0.25

local CLEAR = esc("[fill:1x1:#00000000")
local HOVER = esc("[fill:1x1:#ffffff14")
local PRESSED = esc("[fill:1x1:#00000030")
local SUB_COLOR = "#b0aa9e"

local function stop_name(net, y)
	local i = str_elevators.stop_index(net, y)
	return i and net.stops[i].name or ""
end

local function confirm_text(net)
	return ("%d stop%s will be disconnected. Pick up again to confirm."):format(
		#net.stops, #net.stops == 1 and "" or "s")
end

local function info_lines(x, y, w, h, lines)
	local text = {}
	for i, line in ipairs(lines) do
		text[i] = ("<style color=%s>%s:</style> %s"):format(SUB_COLOR, esc(line[1]), esc(line[2]))
	end
	return ("hypertext[%g,%g;%g,%g;;<global margin=0 color=%s size=15>%s]"):format(
		x, y, w, h, str_gui.theme.text, table.concat(text, "\n"))
end

local function dest_icon(st, dest)
	if dest.surface then
		return "str_elevators_surface_high.png"
	elseif dest.current then
		return "str_elevators_stop.png"
	elseif dest.y > st.y then
		return "str_elevators_surface_low.png^[transformFY"
	end
	return "str_elevators_surface_low.png"
end

local function build_destinations(st, net)
	local theme = str_gui.theme
	local dests = destinations(st, net)
	local cards, btn_names = {}, {}
	local bottom = 0
	for i, dest in ipairs(dests) do
		local cy = (i - 1) * (CARD_H + CARD_GAP)
		local bg = dest.current and "str_gui_slot_hover.png" or "str_gui_slot.png"
		local depth = math.max(0, SURFACE_Y - dest.y)
		local text_x = 0.16 + CARD_ICON + 0.18
		local text_w = VIEW_W - text_x - 0.16
		cards[#cards + 1] = ("image[0,%g;%g,%g;%s;1]"):format(cy, VIEW_W, CARD_H, bg)
		cards[#cards + 1] = ("image[0.16,%g;%g,%g;%s]"):format(
			cy + (CARD_H - CARD_ICON) / 2, CARD_ICON, CARD_ICON, esc(dest_icon(st, dest)))
		cards[#cards + 1] = ("hypertext[%g,%g;%g,0.42;;<global margin=0 color=%s size=15><b>%s</b>]"):format(
			text_x, cy + 0.12, text_w - 1.35, theme.text, esc(dest.name))
		if dest.current then
			cards[#cards + 1] = ("hypertext[%g,%g;1.3,0.42;;<global margin=0 halign=right color=%s size=13><b>Current</b>]"):format(
				VIEW_W - 1.46, cy + 0.12, theme.equipped)
			local sub = dest.surface and "Surface" or ("%d m depth"):format(depth)
			cards[#cards + 1] = ("hypertext[%g,%g;%g,0.36;;<global margin=0 color=%s size=13>%s]"):format(
				text_x, cy + 0.56, text_w, SUB_COLOR, esc(sub))
		else
			cards[#cards + 1] = ("hypertext[%g,%g;1.3,0.42;;<global margin=0 halign=right color=%s size=14>%s]"):format(
				VIEW_W - 1.46, cy + 0.12, theme.text, esc(("%d m"):format(depth)))
			local sub = ("%d m %s"):format(math.abs(dest.y - st.y), dest.y > st.y and "up" or "down")
			cards[#cards + 1] = ("hypertext[%g,%g;%g,0.36;;<global margin=0 color=%s size=13>%s]"):format(
				text_x, cy + 0.56, text_w, SUB_COLOR, esc(sub))
			local btn = "dest_" .. i
			btn_names[#btn_names + 1] = btn
			cards[#cards + 1] = ("button[0,%g;%g,%g;%s;]"):format(cy, VIEW_W, CARD_H, btn)
			cards[#cards + 1] = ("tooltip[%s;%s]"):format(btn, esc("Travel to " .. dest.name))
		end
		bottom = cy + CARD_H
	end
	if #dests == 1 then
		cards[#cards + 1] = ("hypertext[0.1,%g;%g,1.2;;<global margin=0 color=%s size=14>%s]"):format(
			CARD_H + 0.25, VIEW_W - 0.2, SUB_COLOR,
			esc("Place Elevator Stops below this column to add destinations."))
	end
	local fs = {}
	if #btn_names > 0 then
		local list = table.concat(btn_names, ",")
		fs[#fs + 1] = ("style[%s;border=false;bgimg=%s;bgimg_middle=0;padding=0]"):format(list, CLEAR)
		fs[#fs + 1] = ("style[%s;bgimg=%s]"):format(list:gsub(",", ":hovered,") .. ":hovered", HOVER)
		fs[#fs + 1] = ("style[%s;bgimg=%s]"):format(list:gsub(",", ":pressed,") .. ":pressed", PRESSED)
	end
	local max = math.max(0, math.ceil((bottom - PANEL_H) * 10))
	fs[#fs + 1] = ("scroll_container[%g,%g;%g,%g;dests_scroll;vertical;0.1]"):format(LEFT_X, PANEL_Y, VIEW_W, PANEL_H)
	fs[#fs + 1] = table.concat(cards)
	fs[#fs + 1] = "scroll_container_end[]"
	if max > 0 then
		fs[#fs + 1] = ("scrollbaroptions[min=0;max=%d;smallstep=10;largestep=%d;thumbsize=%d]"):format(
			max, math.floor(PANEL_H * 10), math.max(1, math.floor(max * PANEL_H / bottom)))
		fs[#fs + 1] = ("scrollbar[%g,%g;%g,%g;vertical;dests_scroll;%d]"):format(
			LEFT_X + LEFT_W - SCROLL_W, PANEL_Y, SCROLL_W, PANEL_H, math.min(st.scroll or 0, max))
	end
	return table.concat(fs)
end

local function build_station_panel(st, net, player_name, owner, pickup)
	local theme = str_gui.theme
	local ix, iy = RIGHT_X + INFO_PAD, PANEL_Y + INFO_PAD
	local iw = RIGHT_W - 2 * INFO_PAD
	local ibottom = PANEL_Y + PANEL_H - INFO_PAD
	local icon = st.kind == "surface" and "str_elevators_surface_high.png" or "str_elevators_stop.png"
	local heading = st.kind == "surface" and "Surface Station" or stop_name(net, st.y)
	local sub = ("%d m depth"):format(math.max(0, SURFACE_Y - st.y))
	local title_markup = ("<b><style size=17>%s</style></b>\n<style color=%s size=13>%s</style>"):format(
		esc(heading), SUB_COLOR, esc(sub))
	local lines = {
		{"Stops", ("%d connected"):format(#net.stops)},
		{"Access", net.private and "Private" or "Public"},
	}
	if owner ~= "" and owner ~= player_name then
		lines[#lines + 1] = {"Owner", owner}
	end
	local fs = {
		str_gui.input_bg(RIGHT_X, PANEL_Y, RIGHT_W, PANEL_H),
		str_gui.info_title(ix, iy, iw, {image = icon}, title_markup),
		info_lines(ix, iy + str_gui.INFO_IMAGE + 0.2, iw, 1.3, lines),
	}
	local ctrl_y = PANEL_Y + 2.7
	if st.kind == "stop" and owner == player_name then
		fs[#fs + 1] = "field_close_on_enter[name;false]"
		fs[#fs + 1] = str_gui.input_bg(ix, ctrl_y, iw, 0.7)
		fs[#fs + 1] = ("field[%g,%g;%g,0.7;name;;%s]"):format(ix, ctrl_y, iw, esc(stop_name(net, st.y)))
		fs[#fs + 1] = ("button[%g,%g;%g,0.72;rename;Rename]"):format(ix, ctrl_y + 0.82, iw)
	elseif st.kind == "surface" and net.owner == player_name then
		fs[#fs + 1] = ("button[%g,%g;%g,0.75;access;%s]"):format(ix, ctrl_y, iw,
			net.private and "Access: Private" or "Access: Public")
	end
	if pickup then
		if st.kind == "stop" or st.confirm or not net or #net.stops == 0 then
			fs[#fs + 1] = "style[pickup:hovered;bgcolor=#d04030]"
		end
		fs[#fs + 1] = ("button[%g,%g;%g,0.75;pickup;Pick up]"):format(ix, ibottom - 0.75, iw)
	end
	return table.concat(fs)
end

local function build(player_name)
	local st = open_at[player_name]
	local net = str_elevators.get_network(st.x, st.slice)
	local title = st.kind == "surface" and "Elevator - Surface station" or "Elevator stop"
	local pickup = can_pick_up(st, net, player_name)
	local live = is_live(st, net)
	local owner = station_owner(st, net)
	local theme = str_gui.theme
	if not live or not can_ride(net, player_name) then
		local footer_y = COMPACT_H - PAD - CLOSE_H
		local panel_h = footer_y - 0.3 - PANEL_Y
		local icon = st.kind == "surface" and "str_elevators_surface_high.png" or "str_elevators_stop.png"
		local owner_note = owner ~= player_name and owner ~= "" and ("\nOwner: " .. owner) or ""
		local text = not live and "This stop is not connected to a surface station."
			or ("This elevator is private." .. owner_note)
		local fs = {
			str_gui.header(COMPACT_W, COMPACT_H, title),
			str_gui.input_bg(PAD, PANEL_Y, COMPACT_W - 2 * PAD, panel_h),
			str_gui.info_title(PAD + INFO_PAD, PANEL_Y + (panel_h - str_gui.INFO_IMAGE) / 2,
				COMPACT_W - 2 * (PAD + INFO_PAD), {image = icon}, esc(text)),
		}
		if pickup then
			fs[#fs + 1] = "style[pickup:hovered;bgcolor=#d04030]"
			fs[#fs + 1] = ("button[%g,%g;%g,%g;pickup;Pick up]"):format(PAD, footer_y, CLOSE_W, CLOSE_H)
		end
		if st.message then
			local msg_x = pickup and PAD + CLOSE_W + 0.2 or PAD
			local msg_w = COMPACT_W - PAD - CLOSE_W - 0.2 - msg_x
			fs[#fs + 1] = str_gui.info_text(msg_x, footer_y, msg_w, CLOSE_H, esc(st.message), theme.danger)
		end
		fs[#fs + 1] = ("button_exit[%g,%g;%g,%g;close;Close]"):format(
			COMPACT_W - PAD - CLOSE_W, footer_y, CLOSE_W, CLOSE_H)
		return table.concat(fs)
	end
	local fs = {
		str_gui.header(WIDTH, HEIGHT, title),
		build_destinations(st, net),
		build_station_panel(st, net, player_name, owner, pickup),
	}
	local message = st.message or (st.confirm and net and confirm_text(net))
	if message then
		fs[#fs + 1] = str_gui.info_text(PAD, FOOTER_Y, WIDTH - 2 * PAD - CLOSE_W - 0.2, CLOSE_H,
			esc(message), theme.danger)
	end
	fs[#fs + 1] = ("button_exit[%g,%g;%g,%g;close;Close]"):format(WIDTH - PAD - CLOSE_W, FOOTER_Y, CLOSE_W, CLOSE_H)
	return table.concat(fs)
end

local function show(player_name, message)
	open_at[player_name].message = message
	core.show_formspec(player_name, FORMNAME, build(player_name))
end

local function open(player, pos)
	local st = station_at(pos)
	local name = player:get_player_name()
	if not st or str_elevators.is_traveling(name) then
		return
	end
	local net = str_elevators.get_network(st.x, st.slice)
	claim(st, net, name)
	if is_live(st, net) and not can_ride(net, name) and not can_pick_up(st, net, name) then
		str_utils.show_popup(name, "This elevator is private.", 2, true)
		return
	end
	open_at[name] = st
	show(name)
end

str_interact.register("elevator", {label = "Elevator", on_use = open})

local function pick_up(player, st)
	local name = player:get_player_name()
	local net = str_elevators.get_network(st.x, st.slice)
	if not can_pick_up(st, net, name) then
		return
	end
	if st.kind == "surface" and net and #net.stops > 0 and not st.confirm then
		st.confirm = true
		show(name)
		return
	end
	local stack = ItemStack(ITEMS[st.kind])
	if not str_hotbar.room_for(player, stack) then
		show(name, "Your inventory is full.")
		return
	end
	for _, pos in ipairs(station_nodes(st)) do
		restore(pos)
	end
	if st.kind == "surface" then
		str_elevators.save_network(st.x, st.slice, nil)
	elseif net then
		local i = str_elevators.stop_index(net, st.y)
		if i then
			table.remove(net.stops, i)
			str_elevators.save_network(st.x, st.slice, net)
		end
	end
	str_hotbar.give(player, stack)
	open_at[name] = nil
	core.close_formspec(name, FORMNAME)
end

local function rename(st, text, player_name)
	local net = str_elevators.get_network(st.x, st.slice)
	local i = net and str_elevators.stop_index(net, st.y)
	local clean = text:gsub("[^%w _'%-%.]", ""):sub(1, NAME_MAX):match("^%s*(.-)%s*$")
	if not i or clean == "" or net.stops[i].owner ~= player_name then
		return
	end
	net.stops[i].name = clean
	str_elevators.save_network(st.x, st.slice, net)
end

local function go(player, st, target_y)
	local net = str_elevators.get_network(st.x, st.slice)
	if not net or not is_live(st, net) or not target_y or not can_ride(net, player:get_player_name()) then
		return
	end
	for _, dest in ipairs(destinations(st, net)) do
		if dest.y == target_y and not dest.current then
			local name = player:get_player_name()
			open_at[name] = nil
			core.close_formspec(name, FORMNAME)
			str_elevators.travel(player, st.x, st.y, dest.y, st.slice)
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
	if fields.dests_scroll then
		st.scroll = core.explode_scrollbar_event(fields.dests_scroll).value
	end
	if fields.pickup then
		pick_up(player, st)
	elseif fields.rename or fields.key_enter_field == "name" then
		rename(st, fields.name or "", name)
		show(name)
	elseif fields.access then
		local net = str_elevators.get_network(st.x, st.slice)
		if st.kind == "surface" and net and net.owner == name then
			net.private = not net.private
			str_elevators.save_network(st.x, st.slice, net)
		end
		show(name)
	else
		for key in pairs(fields) do
			local idx = tonumber(key:match("^dest_(%d+)$"))
			if idx then
				local net = str_elevators.get_network(st.x, st.slice)
				local dest = net and destinations(st, net)[idx]
				if dest and not dest.current then
					go(player, st, dest.y)
				end
				return
			end
		end
	end
end)

core.register_on_leaveplayer(function(player)
	open_at[player:get_player_name()] = nil
end)

-- Placement: each returns a problem text, or nil once the station is placed

local function place_surface(player, pos)
	if pos.y < SURFACE_Y then
		return "A surface station must be at or above the surface."
	end
	local slice = slices.index(pos.z) or 0
	if str_elevators.get_network(pos.x, slice) then
		return "This column already has a surface station."
	end
	local player_name = player:get_player_name()
	if str_elevators.network_within(pos.x, MIN_X_DISTANCE, player_name, slice) then
		return ("Your surface stations must be %d metres apart."):format(MIN_X_DISTANCE)
	end
	local upper = offset_y(pos, 1)
	if not (is_ground(offset_y(pos, -1)) and is_clearable(pos) and is_clearable(upper)) then
		return "A surface station can't be placed here."
	end
	local crate = str_groups.CARGO_CRATE
	if str_groups.at(vector.offset(pos, 0, 0, -1), crate) or str_groups.at(vector.offset(upper, 0, 0, -1), crate) then
		return "A cargo crate is in the way."
	end
	put(pos, "str_elevators:surface_low")
	put(upper, "str_elevators:surface_high")
	str_elevators.save_network(pos.x, slice, {top = pos.y, stops = {}, counter = 0, owner = player_name, private = false})
end

local function place_stop(player, pos)
	if pos.y >= SURFACE_Y then
		return "A stop must be below the surface."
	end
	local slice = slices.index(pos.z) or 0
	local net = str_elevators.get_network(pos.x, slice)
	if not net then
		return "A stop needs a surface station in this column."
	end
	local player_name = player:get_player_name()
	if not can_ride(net, player_name) then
		return "This elevator is private."
	end
	if not (is_rock(pos) and is_rock(offset_y(pos, -1))) then
		return "A stop can't be placed here."
	end
	if str_groups.at(vector.offset(pos, 0, 0, -1), str_groups.CARGO_CRATE) then
		return "A cargo crate is in the way."
	end
	local too_close = math.abs(pos.y - net.top) < MIN_DISTANCE
	for _, stop in ipairs(net.stops) do
		too_close = too_close or math.abs(pos.y - stop.y) < MIN_DISTANCE
	end
	if too_close then
		return ("Stops must be %d metres from the surface station and each other."):format(MIN_DISTANCE)
	end
	net.counter = (net.counter or 0) + 1
	net.stops[#net.stops + 1] = {y = pos.y, name = "Stop " .. net.counter, owner = player_name}
	str_elevators.save_network(pos.x, slice, net)
	put(pos, "str_elevators:stop")
	core.get_meta(pos):set_string(OWNER_META, player_name)
	open(player, pos)
end

local function register_item(kind, description, image, place)
	core.register_craftitem(ITEMS[kind], {
		description = description,
		inventory_image = image,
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
end

register_item("surface", "Elevator Surface Station\nPlaced behind the machine at the surface; stops are placed below it",
	"str_elevators_surface_high.png", place_surface)
register_item("stop", "Elevator Stop\nPlaced behind the machine below a surface station in the same column",
	"str_elevators_stop.png", place_stop)

-- Removes everything the player owns: their networks with their own stations (other players' stops on them stay,
-- disconnected) and their stops on other networks
function str_elevators.remove_owned(name)
	for _, entry in ipairs(str_elevators.all()) do
		local net, z = entry.net, slices.z(entry.slice) + 1
		local function clear(y)
			local pos = vector.new(entry.x, y, z)
			core.load_area(pos)
			if kind_of_node[core.get_node(pos).name] then
				restore(pos)
			end
		end
		local kept = {}
		for _, stop in ipairs(net.stops) do
			if stop.owner == name then
				clear(stop.y)
			else
				kept[#kept + 1] = stop
			end
		end
		if net.owner == name then
			clear(net.top)
			clear(net.top + 1)
			str_elevators.save_network(entry.x, entry.slice, nil)
		elseif #kept ~= #net.stops then
			net.stops = kept
			str_elevators.save_network(entry.x, entry.slice, net)
		end
	end
end

-- Node the network in column x of the slice expects at y, and the stop record there
local function expected_node(x, y, slice)
	local net = str_elevators.get_network(x, slice)
	if not net then
		return nil
	end
	if y == net.top then
		return "str_elevators:surface_low"
	elseif y == net.top + 1 then
		return "str_elevators:surface_high"
	end
	local stop = stop_record(net, y)
	return stop and "str_elevators:stop", stop
end

local function restore_station(x, y, slice)
	local pos = vector.new(x, y, slices.z(slice) + 1)
	local name, stop = expected_node(x, y, slice)
	if not name or core.get_node(pos).name == name or not is_clearable(pos) then
		return
	end
	put(pos, name)
	if stop and stop.owner then
		core.get_meta(pos):set_string(OWNER_META, stop.owner)
	end
	core.log("action", "str_elevators: put back missing " .. name .. " at " .. core.pos_to_string(pos))
end

-- Stations lost while their record stayed (e.g. the old x = -0 pick-up bug) come back on start
core.after(0, function()
	for _, entry in ipairs(str_elevators.all()) do
		local ys = {entry.net.top, entry.net.top + 1}
		for _, stop in ipairs(entry.net.stops) do
			ys[#ys + 1] = stop.y
		end
		for _, y in ipairs(ys) do
			local pos = vector.new(entry.x, y, slices.z(entry.slice) + 1)
			core.emerge_area(pos, pos, function(_, _, remaining)
				if remaining == 0 then
					restore_station(entry.x, y, entry.slice)
				end
			end)
		end
	end
end)

-- Swapping through air forces a light update (same-node swaps skip it); swap_node keeps the meta
core.register_lbm({
	name = "str_elevators:relight_stops",
	label = "Light up elevator stops placed before they were light sources",
	nodenames = {"str_elevators:stop"},
	run_at_every_load = false,
	action = function(pos, node)
		core.swap_node(pos, {name = "air"})
		core.swap_node(pos, node)
	end,
})
