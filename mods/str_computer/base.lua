local computer = str_computer
local esc = core.formspec_escape

local FORMNAME = "str_computer:main"
local WIDTH, HEIGHT = 16, 12
local MARGIN = 0.5
local FRAME = 0.05
local MENU_BUTTON_W, MENU_BUTTON_H, MENU_GAP = 8, 0.7, 0.2

-- Light grey on black; flat, no theme textures
local colors = {frame = "#cfcfcf", bg = "#000000", text = "#ececec", muted = "#8c8c8c", hover = "#ffffff30", press = "#ffffff50"}
computer.colors = colors
computer.WIDTH, computer.HEIGHT, computer.MARGIN = WIDTH, HEIGHT, MARGIN
computer.CONTENT_Y = 1.3
computer.TAB_Y, computer.TAB_H = 1.15, 0.6

-- screen id -> {build = fn(player, state) -> formspec elements, on_fields = fn(player, fields, state) -> true to redraw}
computer.screens = {}

-- player name -> {screen = id, ...screen data}
local states = {}

local function fill(color)
	return esc("[fill:8x8:" .. color)
end
computer.fill = fill

-- A flat button with left-aligned text. Buttons only center their text, so the text is a label drawn under a
-- transparent button; the hover fill is translucent to let it show through
local TEXT_PAD = 0.3

function computer.button(x, y, w, h, name, text)
	local style = ("border=false;bgimg=%s;bgimg_middle=0"):format(fill("#00000000"))
	return table.concat({
		("label[%g,%g;%s]"):format(x + TEXT_PAD, y + h / 2, esc(text)),
		("style[%s;%s]"):format(name, style),
		("style[%s:hovered;%s;bgimg=%s]"):format(name, style, fill(colors.hover)),
		("style[%s:pressed;%s;bgimg=%s]"):format(name, style, fill(colors.press)),
		("button[%g,%g;%g,%g;%s;]"):format(x, y, w, h, name),
	})
end

-- The active tab is a solid block with dark text and does nothing when clicked
function computer.tab(x, w, name, text, active)
	local y, h = computer.TAB_Y, computer.TAB_H
	if not active then
		return computer.button(x, y, w, h, name, text)
	end
	return ("image[%g,%g;%g,%g;%s]"):format(x, y, w, h, fill(colors.frame))
		.. ("label[%g,%g;%s]"):format(x + TEXT_PAD, y + h / 2, esc(core.colorize(colors.bg, text)))
end

-- A read-only table with a header row: specs are tablecolumns entries, rows are {color, cell, ...} with cells
-- already escaped; colours beat the selection highlight, so nothing shows as selected
function computer.table(x, y, w, h, name, specs, header, rows)
	local header_h = 0.7
	local options = "tableoptions[border=false;background=%s;highlight=%s;highlight_text=%s]"
	local cells = {}
	for _, row in ipairs(rows) do
		for _, cell in ipairs(row) do
			cells[#cells + 1] = esc(cell)
		end
	end
	local head = {}
	for i, cell in ipairs(header) do
		head[i] = esc(cell)
	end
	return table.concat({
		options:format(colors.bg, colors.bg, colors.muted),
		"tablecolumns[" .. specs .. "]",
		("table[%g,%g;%g,%g;%s_header;%s;0]"):format(x, y, w, header_h, name, table.concat(head, ",")),
		options:format(colors.bg, colors.bg, colors.text),
		("tablecolumns[color,span=%d;%s]"):format(#header, specs),
		("table[%g,%g;%g,%g;%s;%s;0]"):format(x, y + header_h, w, h - header_h, name, table.concat(cells, ",")),
	})
end

local function frame(title)
	return table.concat({
		"formspec_version[8]",
		("size[%g,%g]"):format(WIDTH, HEIGHT),
		"style_type[label,button,textarea;font=mono]",
		("image[0,0;%g,%g;%s]"):format(WIDTH, HEIGHT, fill(colors.frame)),
		("image[%g,%g;%g,%g;%s]"):format(FRAME, FRAME, WIDTH - 2 * FRAME, HEIGHT - 2 * FRAME, fill(colors.bg)),
		("label[%g,0.6;%s]"):format(MARGIN, esc(title)),
		("image[%g,0.95;%g,0.03;%s]"):format(MARGIN, WIDTH - 2 * MARGIN, fill(colors.muted)),
	})
end

function computer.show(player, screen)
	local name = player:get_player_name()
	local state = states[name]
	if screen then
		state.screen = screen
	end
	core.show_formspec(name, FORMNAME,
		frame("TERMINAL") .. computer.screens[state.screen].build(player, state))
end

computer.screens.main = {
	build = function(player)
		local unread = str_mail.unread_count(player:get_player_name())
		local entries = {
			{"open_mail", unread > 0 and ("> Mail (%d unread)"):format(unread) or "> Mail"},
			{"open_stats", "> Stats"},
		}
		if str_playtime.competitive() then
			entries[#entries + 1] = {"open_leaderboard", "> Leaderboard"}
		end
		entries[#entries + 1] = {"log_off", "> Log off"}
		local fs = {}
		for i, entry in ipairs(entries) do
			local y = computer.CONTENT_Y + 0.3 + (i - 1) * (MENU_BUTTON_H + MENU_GAP)
			fs[#fs + 1] = computer.button(MARGIN, y, MENU_BUTTON_W, MENU_BUTTON_H, entry[1], entry[2])
		end
		return table.concat(fs)
	end,
	on_fields = function(player, fields, state)
		if fields.open_mail then
			state.screen = "mail"
			return true
		elseif fields.open_stats then
			state.screen = "stats"
			return true
		elseif fields.open_leaderboard and str_playtime.competitive() then
			state.screen = "leaderboard"
			return true
		elseif fields.log_off then
			core.close_formspec(player:get_player_name(), FORMNAME)
		end
	end,
}

core.register_on_player_receive_fields(function(player, formname, fields)
	if formname ~= FORMNAME or fields.quit then
		return
	end
	local state = states[player:get_player_name()]
	if state and computer.screens[state.screen].on_fields(player, fields, state) then
		computer.show(player)
	end
end)

core.register_on_leaveplayer(function(player)
	states[player:get_player_name()] = nil
end)

str_interior.register_on_use(str_utils.constants.interact.terminal, function(player_name)
	local player = core.get_player_by_name(player_name)
	if player then
		states[player_name] = {screen = "main"}
		computer.show(player)
	end
end)
