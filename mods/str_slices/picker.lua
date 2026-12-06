-- The slice picker (pages of slice cards) and confirm window, opened from the mechanic shop pad menu,
-- and the move itself: a fade to black while the machine goes to the other slice's shop pad
local slices = str_utils.slices
local theme = str_gui.theme
local esc = core.formspec_escape

local PICKER = "str_slices:picker"
local CONFIRM = "str_slices:confirm"
local COOLDOWN = str_utils.constants.slices.switch_cooldown
local EMERGE_RADIUS = vector.new(16, 16, 16)

local WIDTH = 12
local PAD = 0.4
local COLUMNS, ROWS = 2, 5
local PAGE_SIZE = COLUMNS * ROWS
local GAP = 0.2
local CARD_W = (WIDTH - 2 * PAD - (COLUMNS - 1) * GAP) / COLUMNS
local CARD_H = 1.35
local INTRO_H = 0.5
local GRID_Y = str_gui.CONTENT_Y + INTRO_H + 0.2
local MESSAGE_Y = GRID_Y + ROWS * CARD_H + (ROWS - 1) * GAP + 0.1
local MESSAGE_H = 0.45
local PAGER_Y = MESSAGE_Y + MESSAGE_H + 0.1
local BUTTON_H = 0.8
local HEIGHT = PAGER_Y + BUTTON_H + PAD
local TITLE_SIZE, LINE_SIZE = 17, 14
local CLEAR = esc("[fill:1x1:#00000000")
local HOVER = esc("[fill:1x1:#ffffff14")
local PRESSED = esc("[fill:1x1:#00000030")

local CONFIRM_W = 9
local CONFIRM_TEXT_H = 3.0
local CONFIRM_INFO_H = 2.0

-- player name -> {page =, target =, message =, back = fn(player) for the Back button}
local state = {}
-- player name -> true while a move is under way
local moving = {}
-- player name -> os.time of the last move
local last_move = {}

local function get_state(name)
	state[name] = state[name] or {}
	return state[name]
end

local function plural(n, word)
	return ("%d %s%s"):format(n, word, n == 1 and "" or "s")
end

local function ago(t)
	if not t then
		return "never"
	end
	local d = math.max(0, os.time() - t)
	if d < 60 then
		return "just now"
	elseif d < 3600 then
		return plural(math.floor(d / 60), "min") .. " ago"
	elseif d < 86400 then
		return plural(math.floor(d / 3600), "hr") .. " ago"
	end
	return plural(math.floor(d / 86400), "day") .. " ago"
end

local function hypertext(x, y, w, h, text, size, color, halign)
	return ("hypertext[%g,%g;%g,%g;;<global margin=0 valign=middle halign=%s color=%s size=%d>%s]"):format(
		x, y, w, h, halign or "left", color or theme.text, size, text)
end

-- The machine stands on a mechanic shop pad
local function on_shop_pad(pos)
	local below = vector.round(vector.offset(pos, 0, -1, 0))
	local def = core.registered_nodes[core.get_node(below).name]
	return def ~= nil and def.str_pad == "shop"
end

-- nil if the player may move to slice target now, else the reason
local function problem(player, target)
	local name = player:get_player_name()
	if moving[name] then
		return "Already on the way."
	end
	if str_mode.get(player) ~= "vehicle" or str_machine.is_dead(player) or str_machine.is_held(player)
			or str_elevators.is_traveling(name) or str_machine.is_surface(player) then
		return "Park the machine on the mechanic shop pad first."
	end
	local pos = str_machine.get_pos(player)
	if not pos or not on_shop_pad(pos) then
		return "Park the machine on the mechanic shop pad first."
	end
	if not slices.valid(target) or target >= slices.count() then
		return "That slice does not exist."
	end
	if target == str_slices.get(player) then
		return "You are already in " .. str_slices.label(target) .. "."
	end
	if str_slices.get_record(target).broken then
		return str_slices.label(target) .. " is unavailable."
	end
	local wait = (last_move[name] or -math.huge) + COOLDOWN - os.time()
	if wait > 0 then
		return ("Wait %d s before moving again."):format(wait)
	end
end

local function card(i, x, y, current)
	local rec = str_slices.get_record(i)
	local here = #str_slices.players_in(i)
	local broken = rec.broken and not current
	local fs = {("image[%g,%g;%g,%g;%s;1]"):format(x, y, CARD_W, CARD_H,
		current and "str_gui_slot_hover.png" or "str_gui_slot.png")}
	local color = broken and theme.muted or theme.text
	local tx, tw = x + 0.2, CARD_W - 0.4
	fs[#fs + 1] = hypertext(tx, y + 0.08, tw, 0.45, "<b>" .. esc(str_slices.label(i)) .. "</b>", TITLE_SIZE, color)
	local badge = current and "You are here" or (broken and "Unavailable") or (here > 0 and plural(here, "player") .. " here")
	if badge then
		fs[#fs + 1] = hypertext(tx, y + 0.08, tw, 0.45, "<b>" .. esc(badge) .. "</b>", LINE_SIZE,
			current and theme.equipped or color, "right")
	end
	local used = here > 0 and "in use now" or ago(rec.used)
	fs[#fs + 1] = hypertext(tx, y + 0.52, tw, 0.38, esc("Last used (by anyone): " .. used), LINE_SIZE, color)
	fs[#fs + 1] = hypertext(tx, y + 0.9, tw, 0.38, esc(("Last reset: %s  |  Dug since reset: %s"):format(ago(rec.reset),
		str_utils.format_number(rec.dug or 0))), LINE_SIZE, color)
	if not current and not broken then
		fs[#fs + 1] = ("button[%g,%g;%g,%g;slice_%d;]"):format(x, y, CARD_W, CARD_H, i)
		fs[#fs + 1] = ("tooltip[slice_%d;%s]"):format(i, esc("Move to " .. str_slices.label(i)))
	end
	return table.concat(fs), not current and not broken and ("slice_" .. i) or nil
end

local function build_picker(player)
	local st = get_state(player:get_player_name())
	local count = slices.count()
	local pages = math.ceil(count / PAGE_SIZE)
	local current = str_slices.get(player)
	st.page = math.max(1, math.min(pages, st.page or (math.floor(current / PAGE_SIZE) + 1)))
	local fs = {
		str_gui.header(WIDTH, HEIGHT, "Change Slice"),
		hypertext(PAD, str_gui.CONTENT_Y, WIDTH - 2 * PAD, INTRO_H, esc(("You are in %s. Each slice is its own dig "
			.. "site, with its own underground."):format(str_slices.label(current))), LINE_SIZE + 1),
	}
	local cards, buttons = {}, {}
	local first = (st.page - 1) * PAGE_SIZE
	for n = 0, PAGE_SIZE - 1 do
		local i = first + n
		if i < count then
			local col, row = n % COLUMNS, math.floor(n / COLUMNS)
			local part, button = card(i, PAD + col * (CARD_W + GAP), GRID_Y + row * (CARD_H + GAP), i == current)
			cards[#cards + 1] = part
			buttons[#buttons + 1] = button
		end
	end
	if #buttons > 0 then
		local list = table.concat(buttons, ",")
		fs[#fs + 1] = ("style[%s;border=false;bgimg=%s;bgimg_middle=0;padding=0]"):format(list, CLEAR)
		fs[#fs + 1] = ("style[%s;bgimg=%s]"):format(list:gsub(",", ":hovered,") .. ":hovered", HOVER)
		fs[#fs + 1] = ("style[%s;bgimg=%s]"):format(list:gsub(",", ":pressed,") .. ":pressed", PRESSED)
	end
	fs[#fs + 1] = table.concat(cards)
	if pages > 1 then
		fs[#fs + 1] = ("button[%g,%g;2,%g;prev;< Prev]"):format(PAD, PAGER_Y, BUTTON_H)
		fs[#fs + 1] = ("button[%g,%g;2,%g;next;Next >]"):format(PAD + 2.2, PAGER_Y, BUTTON_H)
		fs[#fs + 1] = hypertext(PAD + 4.4, PAGER_Y, 3, BUTTON_H, ("Page %d of %d"):format(st.page, pages), LINE_SIZE + 1)
	end
	if st.message then
		fs[#fs + 1] = hypertext(PAD, MESSAGE_Y, WIDTH - 2 * PAD, MESSAGE_H, esc(st.message), LINE_SIZE + 1,
			theme.danger, "center")
	end
	fs[#fs + 1] = ("button[%g,%g;2.4,%g;back;Back]"):format(WIDTH - PAD - 2.4, PAGER_Y, BUTTON_H)
	return table.concat(fs)
end

-- back: optional fn(player) the Back button calls (it closes the window without one)
function str_slices.show_picker(player, back)
	if back then
		get_state(player:get_player_name()).back = back
	end
	core.show_formspec(player:get_player_name(), PICKER, build_picker(player))
end

local function build_confirm(player, target)
	local rec = str_slices.get_record(target)
	local names = str_slices.players_in(target)
	local who = #names == 0 and "no one" or table.concat(names, ", ", 1, math.min(5, #names))
		.. (#names > 5 and (" and %d more"):format(#names - 5) or "")
	local from, to = str_slices.label(str_slices.get(player)), str_slices.label(target)
	local text = ("Move your machine and its cargo to %s?\n\nEverything you placed in %s stays there: elevators, "
		.. "waypoints, signs, platforms, cargo crates, cities and rocket sites. You can come back any time from "
		.. "this pad."):format(to, from)
	local info = table.concat({
		"Players there now: " .. who,
		"Last used (by anyone): " .. (#names > 0 and "in use now" or ago(rec.used)),
		"Last reset: " .. ago(rec.reset),
		"Dug since the last reset: " .. str_utils.format_number(rec.dug or 0),
	}, "\n")
	local info_y = str_gui.CONTENT_Y + CONFIRM_TEXT_H + 0.1
	local buttons_y = info_y + CONFIRM_INFO_H + 0.3
	local height = buttons_y + BUTTON_H + PAD
	local half = (CONFIRM_W - 2 * PAD - GAP) / 2
	return table.concat({
		str_gui.header(CONFIRM_W, height, "Change Slice"),
		("textarea[%g,%g;%g,%g;;;%s]"):format(PAD, str_gui.CONTENT_Y, CONFIRM_W - 2 * PAD, CONFIRM_TEXT_H, esc(text)),
		("textarea[%g,%g;%g,%g;;;%s]"):format(PAD, info_y, CONFIRM_W - 2 * PAD, CONFIRM_INFO_H, esc(info)),
		("button[%g,%g;%g,%g;move;%s]"):format(PAD, buttons_y, half, BUTTON_H, esc("Move to " .. to)),
		("button[%g,%g;%g,%g;back;Back]"):format(PAD + half + GAP, buttons_y, half, BUTTON_H),
	})
end

local function finish_move(player, target)
	local name = player:get_player_name()
	moving[name] = nil
	str_slices.get(player)
	str_slices.mark_used(target)
	str_utils.show_popup(name, "Welcome to " .. str_slices.label(target), 3)
	core.log("action", ("str_slices: %s moved to slice %d"):format(name, target))
end

local function move(player, target)
	local name = player:get_player_name()
	local from = str_slices.get(player)
	moving[name] = true
	local dest = slices.start_pos(target)
	core.emerge_area(vector.subtract(dest, EMERGE_RADIUS), vector.add(dest, EMERGE_RADIUS), function(_, _, remaining)
		if remaining > 0 then
			return
		end
		local p = core.get_player_by_name(name)
		if not p or not moving[name] then
			moving[name] = nil
			return
		end
		moving[name] = nil
		local reason = problem(p, target)
		if not reason and not on_shop_pad(dest) then
			str_slices.mark_broken(target)
			core.log("warning", ("str_slices: no shop pad in slice %d at %s, marked unavailable"):format(target,
				core.pos_to_string(dest)))
			reason = str_slices.label(target) .. " is unavailable."
		end
		if reason then
			str_utils.show_popup(name, reason, 3, true)
			return
		end
		moving[name] = true
		str_slices.mark_used(from)
		local started = str_elevators.travel_to(p, dest, 0, {silent = true, on_arrive = function(arrived)
			finish_move(arrived, target)
		end, on_fail = function()
			moving[name] = nil
			str_utils.show_popup(name, "The trip failed: the area did not load in time.", 3, true)
		end})
		if started then
			last_move[name] = os.time()
		else
			moving[name] = nil
		end
	end)
end

core.register_on_player_receive_fields(function(player, formname, fields)
	if formname ~= PICKER and formname ~= CONFIRM then
		return
	end
	local name = player:get_player_name()
	local st = get_state(name)
	if fields.quit and not (fields.move or fields.back) then
		state[name] = nil
		return
	end
	if formname == PICKER then
		st.message = nil
		if fields.back then
			local back = st.back
			state[name] = nil
			if back then
				back(player)
			else
				core.close_formspec(name, PICKER)
			end
		elseif fields.prev or fields.next then
			st.page = (st.page or 1) + (fields.next and 1 or -1)
			str_slices.show_picker(player)
		else
			for key in pairs(fields) do
				local i = tonumber(key:match("^slice_(%d+)$"))
				if i then
					local reason = problem(player, i)
					if reason then
						st.message = reason
						str_slices.show_picker(player)
					else
						st.target = i
						core.show_formspec(name, CONFIRM, build_confirm(player, i))
					end
					return
				end
			end
		end
		return
	end
	-- The target comes from the picker click, never from the confirm window's fields
	local target = st.target
	if fields.back or target == nil then
		st.target = nil
		str_slices.show_picker(player)
		return
	end
	if fields.move then
		local reason = problem(player, target)
		if reason then
			st.target, st.message = nil, reason
			str_slices.show_picker(player)
			return
		end
		state[name] = nil
		core.close_formspec(name, CONFIRM)
		move(player, target)
	end
end)

core.register_on_leaveplayer(function(player)
	local name = player:get_player_name()
	state[name], moving[name], last_move[name] = nil, nil, nil
end)
