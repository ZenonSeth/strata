local esc = core.formspec_escape
local theme = str_gui.theme
local format_credits = str_player_resources.format_credits

local WIDTH, HEIGHT = str_inventory.WIDTH, str_inventory.HEIGHT
local MARGIN = 0.4
local ROW_Y, ROW_H = str_gui.CONTENT_Y, 0.8
local TOGGLE_W = 1.6
-- Task tiles on the left, the selected task's details on the right (as in the refinery)
local GRID_NAME = "tasks"
local GRID_Y, GRID_W, GRID_COLUMNS = ROW_Y + ROW_H + 0.3, 5.2, 2
local GRID_H = HEIGHT - 1.15 - GRID_Y
local INFO_X = MARGIN + GRID_W + 0.25
local INFO_W = WIDTH - MARGIN - INFO_X
local INFO_PAD = 0.25
local HINT_COLOR = "#a9abb0"
local DEPTH_ICON = "str_upgrades_part_drill_stock.png"

local selected, grid_scroll = {}, {}

-- Tile entries with the task each shows: {task = {kind = "depth"|"order", def, done}, ...}
local function entries(player)
	local list = {}
	local function add(kind, def, done)
		local ready = kind == "order" and not done and str_tasks.can_deliver(player, def)
		local entry = {id = (done and "done_" or "") .. def.id, dim = done, task = {kind = kind, def = def, done = done}}
		if kind == "depth" then
			entry.image, entry.label = DEPTH_ICON, ("Reach %d m"):format(def.depth)
		else
			entry.image, entry.label = str_tasks.goods(def)[1].def.icon, "Delivery"
		end
		entry.status = done and "Done" or ready and "Ready" or "Open"
		entry.status_color = done and theme.muted or ready and theme.equipped or nil
		entry.task.ready = ready
		list[#list + 1] = entry
	end
	local depth = str_tasks.current_depth(player)
	if depth then
		add("depth", depth)
	end
	for _, active in ipairs(str_tasks.active(player)) do
		add("order", active.order)
	end
	if str_tasks.show_done(player) then
		for _, past in ipairs(str_tasks.history(player)) do
			local order, task = str_tasks.order_by_id[past.id], str_tasks.depth_by_id[past.id]
			if order or task then
				add(order and "order" or "depth", order or task, true)
			end
		end
	end
	return list
end

local function current(player, list)
	local name = player:get_player_name()
	for _, entry in ipairs(list) do
		if entry.id == selected[name] then
			return entry
		end
	end
	selected[name] = list[1] and list[1].id
	return list[1]
end

local function info_line(x, y, w, label, value, color)
	return str_gui.info_text(x, y, w, str_gui.ICON_ROW_H, ("<style color=%s>%s:</style> %s"):format(theme.muted,
		esc(label), color and ("<style color=%s>%s</style>"):format(color, esc(value)) or esc(value)))
end

local function details(player, entry)
	local task, def = entry.task, entry.task.def
	local x, y, w = INFO_X + INFO_PAD, GRID_Y + INFO_PAD, INFO_W - 2 * INFO_PAD
	local row_h = str_gui.ICON_ROW_H
	local subtitle = task.kind == "depth" and "Depth task" or ("Company order, %s tier"):format(def.pool.title)
	local fs = {
		str_gui.info_title(x, y, w, {image = entry.image}, ("<b><style size=18>%s</style></b>\n<style color=%s>%s</style>")
			:format(esc(entry.label), theme.muted, esc(subtitle))),
	}
	local top = y + str_gui.INFO_IMAGE + 0.25
	fs[#fs + 1] = info_line(x, top, w, "Status", task.done and "Done" or task.ready and "Ready to deliver" or "Open",
		task.done and theme.muted or task.ready and theme.equipped or nil)
	if task.kind == "depth" then
		fs[#fs + 1] = info_line(x, top + row_h, w, "Deepest",
			("%d / %d m"):format(math.min(str_machine.get_max_depth(player), def.depth), def.depth))
		fs[#fs + 1] = info_line(x, top + 2 * row_h, w, "Reward", format_credits(def.reward) .. " credits")
		return table.concat(fs)
	end
	if not task.done then
		fs[#fs + 1] = info_line(x, top + row_h, w, "Reward", str_tasks.order_reward(player, def).text)
	end
	local rows = {}
	for _, good in ipairs(str_tasks.goods(def)) do
		local have = str_tasks.held(player, good.name)
		rows[#rows + 1] = {icon = good.def.icon, text = ("%d %s"):format(good.count, good.def.description),
			right = not task.done and ("%d / %d"):format(math.min(have, good.count), good.count) or nil,
			right_color = have >= good.count and theme.equipped or theme.muted}
	end
	fs[#fs + 1] = str_gui.icon_rows(x, top + 2 * row_h + 0.3, w,
		task.done and {"Delivered"} or {"Needs", "Have / Needed"}, rows)
	return table.concat(fs)
end

local function toggle(x, label, field, on)
	return ("label[%g,%g;%g,%g;%s]button[%g,%g;%g,%g;%s;%s]"):format(x, ROW_Y, 2.6, ROW_H, esc(label),
		x + 2.7, ROW_Y, TOGGLE_W, ROW_H, field, on and "On" or "Off")
end

local function build(player)
	local list = entries(player)
	local entry = current(player, list)
	local fs = {
		"style_type[label;valign=center]",
		toggle(MARGIN, "On screen", "tasks_hud", str_tasks.hud_enabled(player)),
		toggle(MARGIN + 5, "Completed", "tasks_done", str_tasks.show_done(player)),
		"style_type[label;valign=top]",
		str_gui.input_bg(INFO_X, GRID_Y, INFO_W, GRID_H),
	}
	if entry then
		fs[#fs + 1] = str_gui.tile_grid({
			x = MARGIN, y = GRID_Y, w = GRID_W, h = GRID_H, name = GRID_NAME, columns = GRID_COLUMNS,
			name_lines = 1, scroll = grid_scroll[player:get_player_name()], entries = list, selected = entry.id,
		})
		fs[#fs + 1] = details(player, entry)
	else
		fs[#fs + 1] = str_gui.info_text(INFO_X + INFO_PAD, GRID_Y + INFO_PAD, INFO_W - 2 * INFO_PAD, 1.2,
			esc("No open tasks. New Company orders arrive while you drive on the surface."), theme.muted)
	end
	-- 0.9x the theme's 1.15x label size
	fs[#fs + 1] = ("style_type[label;font_size=*1.035]label[%g,%g;%s]label[%g,%g;%s]style_type[label;font_size=*1.15]")
		:format(MARGIN, HEIGHT - 0.85, esc(core.colorize(HINT_COLOR, "Deliver orders at the Company Shop (Tasks tab).")),
		MARGIN, HEIGHT - 0.45, esc(core.colorize(HINT_COLOR, "New orders arrive while you drive on the surface.")))
	return table.concat(fs)
end

local function on_fields(player, fields)
	local name = player:get_player_name()
	local scroll = str_gui.tile_scroll(fields, GRID_NAME)
	if scroll then
		grid_scroll[name] = scroll
	end
	if fields.tasks_hud then
		str_tasks.set_hud_enabled(player, not str_tasks.hud_enabled(player))
		return true
	elseif fields.tasks_done then
		str_tasks.set_show_done(player, not str_tasks.show_done(player))
		return true
	end
	local clicked = str_gui.tile_clicked(fields, GRID_NAME, entries(player))
	if clicked then
		selected[name] = clicked
		str_inventory.refresh(player)
		return true
	end
end

str_inventory.register_tab({
	id = "tasks", title = "Tasks", tooltip = "Tasks", image = "str_tasks_tab.png",
	after = "equipment", build = build, on_fields = on_fields,
	on_leave = function(name)
		selected[name], grid_scroll[name] = nil, nil
	end,
})
