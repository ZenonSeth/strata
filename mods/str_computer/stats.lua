local computer = str_computer
local colors = computer.colors
local esc = core.formspec_escape

local MARGIN, WIDTH, HEIGHT = computer.MARGIN, computer.WIDTH, computer.HEIGHT
local TAB_W, TAB_GAP = 3.2, 0.2
local TOP_Y = computer.TAB_Y + computer.TAB_H + 0.4
local ROW_H = 0.55
local NAME_X = MARGIN + 0.3
local RUN_X, TOTAL_X, VALUE_W = 7.5, 11.5, 3.7
local BUTTON_W, BUTTON_H = 2.5, 0.6
local BUTTON_Y = HEIGHT - BUTTON_H - 0.3
local NONE = "-"

local TABS = {
	{id = "overview", text = "Overview"},
	{id = "collected", text = "Collected"},
	{id = "completions", text = "Completions"},
}

local function thousands(n)
	local s = tostring(math.floor(n))
	return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^(-?),", "%1"))
end

local function time_or_none(seconds)
	return seconds and str_playtime.format(seconds) or NONE
end

local function date(time)
	return os.date("%Y-%m-%d", time)
end

local function item_name(item)
	local def = str_materials.get(item) or core.registered_items[item]
	local desc = def and def.description or item
	return desc:match("^[^\n]*")
end

-- One row of area labels: name on the left, the values right-aligned in their columns
local function row(y, name, run, total, color)
	local text = function(t)
		return esc(color and core.colorize(color, t) or t)
	end
	return table.concat({
		("label[%g,%g;%g,%g;%s]"):format(NAME_X, y, RUN_X - NAME_X, ROW_H, text(name)),
		"style_type[label;halign=right]",
		("label[%g,%g;%g,%g;%s]"):format(RUN_X, y, VALUE_W, ROW_H, text(run or "")),
		("label[%g,%g;%g,%g;%s]"):format(TOTAL_X, y, VALUE_W, ROW_H, text(total or "")),
		"style_type[label;halign=left]",
	})
end

local function overview(name)
	local stats = str_stats.get(name)
	local run, total = stats.run, stats.total
	local tracked = str_playtime.is_tracked(name)
	local playtime = str_playtime.get_display(name)
	local fs = {"style_type[label;valign=center]"}
	local y = TOP_Y
	local function add(label, run_value, total_value, color)
		fs[#fs + 1] = row(y, label, run_value, total_value, color)
		y = y + ROW_H
	end
	local function count(field)
		return thousands(run[field]), thousands(total[field])
	end
	add("", "This run", "All time", colors.muted)
	add("Play time", playtime and (str_playtime.format(playtime) .. (tracked and "" or "*")) or NONE, "")
	add("Max depth", thousands(run.max_depth) .. " m", thousands(total.max_depth) .. " m")
	add("Nodes drilled", thousands(run.dug.drill or 0), thousands(total.dug.drill or 0))
	add("Nodes blasted", thousands(run.dug.blast or 0), thousands(total.dug.blast or 0))
	add("Credits earned", str_player_resources.format_credits(run.earned),
		str_player_resources.format_credits(total.earned))
	add("Machines destroyed", count("destroyed"))
	add("Gas pockets", count("gas"))
	y = y + ROW_H
	add("Endings", "This run", "Best", colors.muted)
	for _, ending in ipairs(str_playtime.ENDING_LIST) do
		local best = str_playtime.get_best(name, ending.id)
		add(ending.name, time_or_none(str_playtime.get_ending(name, ending.id)), time_or_none(best and best.seconds))
	end
	fs[#fs + 1] = "style_type[label;valign=top]"
	if not tracked then
		fs[#fs + 1] = ("label[%g,%g;%s]"):format(NAME_X, y + ROW_H,
			esc(core.colorize(colors.muted, "* Tentative: this save predates play time tracking.")))
	end
	return table.concat(fs)
end

local function collected(name)
	local stats = str_stats.get(name)
	local items = {}
	for item, n in pairs(stats.total.collected) do
		items[#items + 1] = {name = item_name(item), run = stats.run.collected[item] or 0, total = n}
	end
	if #items == 0 then
		return ("label[%g,%g;%s]"):format(NAME_X, TOP_Y + 0.3, "Nothing collected yet.")
	end
	table.sort(items, function(a, b)
		if a.total ~= b.total then
			return a.total > b.total
		end
		return a.name < b.name
	end)
	local rows = {}
	for i, item in ipairs(items) do
		rows[i] = {colors.text, esc(item.name), thousands(item.run), thousands(item.total)}
	end
	local specs = "text,width=24;text,align=right,width=10;text,align=right,width=10"
	return computer.table(MARGIN, TOP_Y - 0.2, WIDTH - 2 * MARGIN, BUTTON_Y - 0.3 - (TOP_Y - 0.2), "collected", specs,
		{"Item", "This run", "All time"}, rows)
end

local function completions(name)
	local fs = {"style_type[label;valign=center]"}
	local y = TOP_Y
	for _, ending in ipairs(str_playtime.ENDING_LIST) do
		local best = str_playtime.get_best(name, ending.id)
		fs[#fs + 1] = row(y, ending.name, "Best", time_or_none(best and best.seconds), colors.muted)
		y = y + ROW_H
		local recent = str_playtime.get_recent(name, ending.id)
		if #recent == 0 then
			fs[#fs + 1] = row(y, "  Not completed yet.")
			y = y + ROW_H
		end
		for _, entry in ipairs(recent) do
			fs[#fs + 1] = row(y, "  " .. date(entry.at), nil, str_playtime.format(entry.seconds))
			y = y + ROW_H
		end
		y = y + ROW_H
	end
	fs[#fs + 1] = "style_type[label;valign=top]"
	return table.concat(fs)
end

local BUILDERS = {overview = overview, collected = collected, completions = completions}

computer.screens.stats = {
	build = function(player, state)
		local current = state.stats_tab or "overview"
		local fs = {}
		for i, tab in ipairs(TABS) do
			fs[#fs + 1] = computer.tab(MARGIN + (i - 1) * (TAB_W + TAB_GAP), TAB_W, "stats_" .. tab.id, tab.text,
				tab.id == current)
		end
		fs[#fs + 1] = BUILDERS[current](player:get_player_name())
		fs[#fs + 1] = computer.button(MARGIN, BUTTON_Y, BUTTON_W, BUTTON_H, "back", "< Back")
		return table.concat(fs)
	end,
	on_fields = function(_, fields, state)
		if fields.back then
			state.screen = "main"
			state.stats_tab = nil
			return true
		end
		for _, tab in ipairs(TABS) do
			if fields["stats_" .. tab.id] then
				state.stats_tab = tab.id
				return true
			end
		end
	end,
}
