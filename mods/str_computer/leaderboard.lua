local computer = str_computer
local colors = computer.colors
local esc = core.formspec_escape

local MARGIN, WIDTH, HEIGHT = computer.MARGIN, computer.WIDTH, computer.HEIGHT
local TAB_W, TAB_GAP = 4, 0.2
local TABLE_Y, TABLE_H = computer.TAB_Y + computer.TAB_H + 0.2, 6.6
local NOTE_Y = TABLE_Y + TABLE_H + 0.5
local BUTTON_W, BUTTON_H = 2.5, 0.6
local BUTTON_Y = HEIGHT - BUTTON_H - 0.3
local TOP_COUNT = 10
local OWN_TEXT = "#ffffff"
local OTHER_TEXT = "#b4b4b4"

local function date(time)
	return os.date("%Y-%m-%d", time)
end

local function board(name, ending)
	local list = str_playtime.get_leaderboard(ending)
	local rows = {}
	local own_rank
	for i, entry in ipairs(list) do
		local own = entry.name == name
		if own then
			own_rank = i
		end
		if i <= TOP_COUNT then
			rows[#rows + 1] = {own and OWN_TEXT or OTHER_TEXT, (own and "> " or "") .. i, esc(entry.name),
				str_playtime.format(entry.seconds), date(entry.at)}
		end
	end
	local specs = "text,align=right,width=4;text,width=20;text,align=right,width=12;text,align=right,width=12"
	local fs = {computer.table(MARGIN, TABLE_Y, WIDTH - 2 * MARGIN, TABLE_H, "leaderboard", specs,
		{"#", "Player", "Time", "Date"}, rows)}
	if #list == 0 then
		fs[#fs + 1] = ("label[%g,%g;%s]"):format(MARGIN + 0.3, TABLE_Y + 1.1, "No completions yet.")
	end
	local note
	if own_rank then
		note = ("Your best: %s, rank %d of %d."):format(str_playtime.format(list[own_rank].seconds), own_rank, #list)
	else
		note = "You have not completed this ending yet."
	end
	fs[#fs + 1] = ("label[%g,%g;%s]"):format(MARGIN + 0.3, NOTE_Y, esc(note))
	fs[#fs + 1] = ("label[%g,%g;%s]"):format(MARGIN + 0.3, NOTE_Y + 0.6,
		esc(core.colorize(colors.muted, "Each player's best run. An equal time reached earlier ranks higher.")))
	return table.concat(fs)
end

computer.screens.leaderboard = {
	build = function(player, state)
		local current = state.ending or str_playtime.ENDING_LIST[1].id
		local fs = {}
		for i, ending in ipairs(str_playtime.ENDING_LIST) do
			fs[#fs + 1] = computer.tab(MARGIN + (i - 1) * (TAB_W + TAB_GAP), TAB_W, "ending_" .. ending.id,
				ending.name, ending.id == current)
		end
		fs[#fs + 1] = board(player:get_player_name(), current)
		fs[#fs + 1] = computer.button(MARGIN, BUTTON_Y, BUTTON_W, BUTTON_H, "back", "< Back")
		return table.concat(fs)
	end,
	on_fields = function(_, fields, state)
		if fields.back then
			state.screen = "main"
			state.ending = nil
			return true
		end
		for _, ending in ipairs(str_playtime.ENDING_LIST) do
			if fields["ending_" .. ending.id] then
				state.ending = ending.id
				return true
			end
		end
	end,
}
