local esc = core.formspec_escape
local theme = str_gui.theme

local WIDTH, HEIGHT = str_company.WIDTH, str_company.HEIGHT
local X, W = 0.4, WIDTH - 0.8
local TOP = str_gui.CONTENT_Y
local PANEL_H, PANEL_GAP, PAD = 2.3, 0.3, 0.25
local GOODS_W = 7.5
local BUTTON_W, BUTTON_H = 2.6, 0.8

-- player name -> result of the last Deliver, shown once
local message = {}

local function order_panel(player, i, order, y)
	local ready = str_tasks.can_deliver(player, order)
	local rows = {}
	for _, good in ipairs(str_tasks.goods(order)) do
		local have = str_tasks.held(player, good.name)
		rows[#rows + 1] = {icon = good.def.icon, text = good.def.description,
			right = ("%d / %d"):format(math.min(have, good.count), good.count),
			right_color = have >= good.count and theme.equipped or theme.muted}
	end
	local reward = str_tasks.order_reward(player, order)
	local rx = X + PAD + GOODS_W + 0.5
	local rw = X + W - PAD - rx
	local field = "task_deliver_" .. i
	local fs = {
		str_gui.input_bg(X, y, W, PANEL_H),
		str_gui.icon_rows(X + PAD, y + PAD, GOODS_W, {"Company order", "Held / Needed"}, rows),
		str_gui.info_text(rx, y + PAD, rw, str_gui.ICON_ROW_H, "Reward", theme.muted),
		str_gui.info_text(rx, y + PAD + str_gui.ICON_ROW_H, rw, 0.6, esc(reward.text)),
	}
	if not ready then
		fs[#fs + 1] = ("style[%s;textcolor=%s]"):format(field, theme.muted)
	end
	fs[#fs + 1] = ("button[%g,%g;%g,%g;%s;Deliver]"):format(X + W - PAD - BUTTON_W, y + PANEL_H - PAD - BUTTON_H,
		BUTTON_W, BUTTON_H, field)
	if not ready then
		fs[#fs + 1] = ("tooltip[%s;%s]"):format(field, esc("Needs all the goods in your hold or shop storage"))
	end
	return table.concat(fs)
end

local function build(player, name)
	local active = str_tasks.active(player)
	local fs = {}
	for i, entry in ipairs(active) do
		fs[#fs + 1] = order_panel(player, i, entry.order, TOP + (i - 1) * (PANEL_H + PANEL_GAP))
	end
	if #active == 0 then
		fs[#fs + 1] = ("label[%g,%g;%s]"):format(X, TOP + 0.4,
			esc(core.colorize(theme.muted, "No open orders. New orders arrive while you drive on the surface.")))
	end
	local note = message[name]
		or "Goods come from your shop storage first, then the hold. Your tasks are listed in the Cargo Hold window."
	message[name] = nil
	fs[#fs + 1] = ("label[%g,%g;%s]"):format(X, HEIGHT - 0.45, esc(note))
	return table.concat(fs)
end

local function on_fields(player, fields)
	for i, entry in ipairs(str_tasks.active(player)) do
		if fields["task_deliver_" .. i] then
			local ok, text = str_tasks.deliver(player, entry.order.id)
			message[player:get_player_name()] = text
			if ok then
				str_audio.sfx.play("shop_register", {player = player})
			end
			return true
		end
	end
end

str_company.register_tab({
	id = "tasks", title = "Tasks", after = "sell", build = build, on_fields = on_fields,
	on_leave = function(name)
		message[name] = nil
	end,
})
