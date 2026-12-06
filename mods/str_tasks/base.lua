-- Per-player task state in mod storage under tasks:<name>:
-- {done = {<id> = true}, history = {{id, at}, ...} newest first, active = {{id, given}, ...},
--  next_order_at = seconds, drawn_tier = tier last drawn for, started = has driven the machine};
-- times are seconds of play (str_playtime)
local CONST = str_utils.constants.tasks
local storage = core.get_mod_storage()
local res = str_player_resources
local stats = str_machine.stats
local theme = str_gui.theme

local CHECK_INTERVAL = 5
-- Seconds a just finished task stays on the HUD
local DONE_SHOW = 6
local HISTORY_MAX = 50
local HUD_RECENT = 3
local HUD_KEY, DONE_KEY = "str_tasks:hud", "str_tasks:show_done"
local DONE_COLOR = "#7ccf6a"

str_audio.sfx.register("task_done", {sound = "str_tasks_done", gain = 0.6})
str_audio.sfx.register("task_new", {sound = "str_tasks_new", gain = 0.6})

local order_by_id, depth_by_id = {}, {}
for _, pool in ipairs(str_tasks.pools) do
	for _, order in ipairs(pool.orders) do
		order.pool = pool
		order_by_id[order.id] = order
	end
end
for _, task in ipairs(str_tasks.depths) do
	depth_by_id[task.id] = task
end
str_tasks.order_by_id, str_tasks.depth_by_id = order_by_id, depth_by_id

local function round2(value)
	local unit = 1
	while value / unit >= 100 do
		unit = unit * 10
	end
	return math.floor(value / unit + 0.5) * unit
end

-- Goods as a sorted list of {name, count, def}, the same order everywhere
function str_tasks.goods(order)
	local list = {}
	for name, count in pairs(order.goods) do
		list[#list + 1] = {name = name, count = count, def = str_materials.get(name)}
	end
	table.sort(list, function(a, b)
		return a.def.price * a.count > b.def.price * b.count
	end)
	return list
end

function str_tasks.order_credits(order)
	local value = 0
	for _, good in ipairs(str_tasks.goods(order)) do
		value = value + good.def.price * good.count
	end
	return round2(value * CONST.order_reward_mult)
end

local function blueprint_recipe(order)
	return order.blueprint and str_recipes.level_recipe(order.blueprint[1], order.blueprint[2])
end

local function blueprint_title(order)
	local category = str_machine_data.get_upgrade(order.blueprint[1])
	for _, level in ipairs(category.levels) do
		if level.name == order.blueprint[2] then
			return level.description .. " blueprint"
		end
	end
	return "Blueprint"
end

-- What delivering pays now: {blueprint = recipe name, text} or {credits, text}
function str_tasks.order_reward(player, order)
	local recipe = blueprint_recipe(order)
	if recipe and not str_recipes.has(player, recipe) then
		return {blueprint = recipe, text = blueprint_title(order)}
	end
	local credits = str_tasks.order_credits(order)
	return {credits = credits, text = res.format_credits(credits) .. " credits"}
end

function str_tasks.order_text(order)
	local parts = {}
	for _, good in ipairs(str_tasks.goods(order)) do
		parts[#parts + 1] = ("%d %s"):format(good.count, good.def.description)
	end
	return "Deliver " .. table.concat(parts, ", ")
end

function str_tasks.depth_text(task)
	return ("Reach %d m depth"):format(task.depth)
end

function str_tasks.task_text(id)
	local order = order_by_id[id]
	if order then
		return str_tasks.order_text(order)
	end
	return depth_by_id[id] and str_tasks.depth_text(depth_by_id[id]) or id
end

-- Units of a material in the hold and shop storage together
function str_tasks.held(player, name)
	return (str_storage.get(player)[name] or 0) + (str_machine.cargo.get(player)[name] or 0)
end

function str_tasks.can_deliver(player, order)
	for name, count in pairs(order.goods) do
		if str_tasks.held(player, name) < count then
			return false
		end
	end
	return true
end

-- Highest drill tier of any bit the player has built; never 0 (the woodcutter)
local drill = str_machine_data.get_upgrade("drill")
local function bit_tier(player)
	local best = 1
	for _, level in ipairs(drill.levels) do
		local tier = level.stats.drill_tier or 0
		if tier > best and stats.has_level(player, "drill", level.name) then
			best = tier
		end
	end
	return best
end

-- The highest pool the tier opens
local function pool_for(tier)
	local found = str_tasks.pools[1]
	for _, pool in ipairs(str_tasks.pools) do
		if pool.tier <= tier then
			found = pool
		end
	end
	return found
end

local cache = {}

local function key(name)
	return "tasks:" .. name
end

local function now(name)
	return str_playtime.get_display(name) or 0
end

-- Depth tasks already reached complete without pay: old saves and a fresh run start from here
local function fresh(player)
	local max_depth = str_machine.get_max_depth(player)
	local data = {done = {}, history = {}, active = {}, next_order_at = 0, drawn_tier = 0, started = max_depth > 0}
	for _, task in ipairs(str_tasks.depths) do
		if task.depth <= max_depth then
			data.done[task.id] = true
		end
	end
	return data
end

local function sanitize(data)
	data.done = type(data.done) == "table" and data.done or {}
	local history, active = {}, {}
	for _, entry in ipairs(type(data.history) == "table" and data.history or {}) do
		if type(entry) == "table" and (order_by_id[entry.id] or depth_by_id[entry.id]) then
			history[#history + 1] = {id = entry.id, at = tonumber(entry.at) or 0}
		end
	end
	for _, entry in ipairs(type(data.active) == "table" and data.active or {}) do
		if type(entry) == "table" and order_by_id[entry.id] and not data.done[entry.id] then
			active[#active + 1] = {id = entry.id, given = tonumber(entry.given) or 0}
		end
	end
	data.history, data.active = history, active
	data.next_order_at = tonumber(data.next_order_at) or 0
	data.drawn_tier = tonumber(data.drawn_tier) or 0
	data.started = data.started == true
	return data
end

local function save(name)
	if cache[name] then
		storage:set_string(key(name), core.write_json(cache[name]))
	end
end

local function load(player)
	local name = player:get_player_name()
	if not cache[name] then
		local raw = storage:get_string(key(name))
		local data = raw ~= "" and core.parse_json(raw)
		if type(data) == "table" then
			cache[name] = sanitize(data)
		else
			cache[name] = fresh(player)
			save(name)
		end
	end
	return cache[name]
end

-- The first depth task not done, or nil; none until the player first drives the machine
function str_tasks.current_depth(player)
	local data = load(player)
	if not data.started then
		return nil
	end
	for _, task in ipairs(str_tasks.depths) do
		if not data.done[task.id] then
			return task
		end
	end
end

-- Active orders, oldest first: {{order, given}, ...}
function str_tasks.active(player)
	local list = {}
	for _, entry in ipairs(load(player).active) do
		list[#list + 1] = {order = order_by_id[entry.id], given = entry.given}
	end
	return list
end

-- Finished tasks, newest first: {{id, at}, ...}
function str_tasks.history(player)
	return load(player).history
end

function str_tasks.hud_enabled(player)
	return player:get_meta():get_string(HUD_KEY) ~= "off"
end

function str_tasks.show_done(player)
	return player:get_meta():get_string(DONE_KEY) == "on"
end

-- player name -> {{text, until}, ...}: tasks just finished, shown for a moment
local just_done = {}

local HUD = "str_tasks:list"
str_hud.register_text(HUD, {
	position = {x = 1, y = 0}, offset = {x = -10, y = 80}, size = 1.1, color = 0xE8E0D0,
	align = "right", valign = "top",
})

local function goods_progress(player, order)
	local parts = {}
	for _, good in ipairs(str_tasks.goods(order)) do
		local have = math.min(str_tasks.held(player, good.name), good.count)
		local text = ("%s %d/%d"):format(good.def.description, have, good.count)
		parts[#parts + 1] = have >= good.count and core.colorize(DONE_COLOR, text) or text
	end
	return table.concat(parts, ", ")
end

function str_tasks.refresh_hud(player)
	local name = player:get_player_name()
	if not str_tasks.hud_enabled(player) then
		str_hud.set_text(player, HUD, "")
		return
	end
	local lines = {}
	local depth = str_tasks.current_depth(player)
	if depth then
		lines[#lines + 1] = "[ ] " .. str_tasks.depth_text(depth)
	end
	for _, entry in ipairs(str_tasks.active(player)) do
		lines[#lines + 1] = "[ ] " .. goods_progress(player, entry.order)
	end
	local shown = {}
	local t = os.time()
	for _, item in ipairs(just_done[name] or {}) do
		if item.until_time > t then
			shown[item.id] = true
			lines[#lines + 1] = core.colorize(DONE_COLOR, "[x] " .. item.text)
		end
	end
	if str_tasks.show_done(player) then
		local count = 0
		for _, entry in ipairs(load(player).history) do
			if count >= HUD_RECENT then
				break
			end
			if not shown[entry.id] then
				count = count + 1
				lines[#lines + 1] = core.colorize(theme.muted, "[x] " .. str_tasks.task_text(entry.id))
			end
		end
	end
	if #lines > 0 then
		table.insert(lines, 1, core.colorize(theme.muted, "Tasks"))
	end
	str_hud.set_text(player, HUD, table.concat(lines, "\n"))
end

local function changed(player)
	str_tasks.refresh_hud(player)
	str_inventory.refresh(player)
end

function str_tasks.set_hud_enabled(player, on)
	player:get_meta():set_string(HUD_KEY, on and "" or "off")
	changed(player)
end

function str_tasks.set_show_done(player, on)
	player:get_meta():set_string(DONE_KEY, on and "on" or "")
	changed(player)
end

local function finish(player, id, text, reward_text)
	local name = player:get_player_name()
	local data = load(player)
	data.done[id] = true
	table.insert(data.history, 1, {id = id, at = now(name)})
	while #data.history > HISTORY_MAX do
		data.history[#data.history] = nil
	end
	save(name)
	just_done[name] = just_done[name] or {}
	table.insert(just_done[name], {id = id, text = text, until_time = os.time() + DONE_SHOW})
	core.after(DONE_SHOW + 1, function()
		local current = core.get_player_by_name(name)
		if current then
			str_tasks.refresh_hud(current)
		end
	end)
	str_audio.sfx.play("task_done", {player = player})
	str_utils.show_popup(name, ("Task complete: %s (%s)"):format(text, reward_text), 4)
	changed(player)
end

local function check_depth(player)
	local max_depth = str_machine.get_max_depth(player)
	local task = str_tasks.current_depth(player)
	while task and task.depth <= max_depth do
		res.add_credits(player, task.reward)
		res.show_gain(player, task.reward)
		finish(player, task.id, str_tasks.depth_text(task), res.format_credits(task.reward) .. " credits")
		task = str_tasks.current_depth(player)
	end
end

-- Takes the goods (shop storage first, then the hold) and pays; returns ok, message
function str_tasks.deliver(player, id)
	local data = load(player)
	local order = order_by_id[id]
	local index
	for i, entry in ipairs(data.active) do
		if entry.id == id then
			index = i
		end
	end
	if not order or not index then
		return false, "That order is no longer open."
	end
	if not str_tasks.can_deliver(player, order) then
		return false, "You do not have all the goods in your hold and storage."
	end
	for name, count in pairs(order.goods) do
		count = count - str_storage.remove(player, name, count)
		if count > 0 then
			str_machine.cargo.remove(player, name, count)
		end
	end
	local reward = str_tasks.order_reward(player, order)
	if reward.blueprint then
		str_recipes.unlock(player, reward.blueprint)
	else
		res.add_credits(player, reward.credits)
		res.show_gain(player, reward.credits)
	end
	table.remove(data.active, index)
	local wait = math.random(CONST.after_delivery[1], CONST.after_delivery[2])
	data.next_order_at = math.min(data.next_order_at, now(player:get_player_name()) + wait)
	finish(player, id, str_tasks.order_text(order), reward.text)
	return true, "Delivered. Received: " .. reward.text .. "."
end

-- Unfinished orders not already active, from the pool of the tier, then lower pools
local function candidates(data, tier)
	local active = {}
	for _, entry in ipairs(data.active) do
		active[entry.id] = true
	end
	for i = #str_tasks.pools, 1, -1 do
		local pool = str_tasks.pools[i]
		if pool.tier <= tier then
			local list = {}
			for _, order in ipairs(pool.orders) do
				if not data.done[order.id] and not active[order.id] then
					list[#list + 1] = order
				end
			end
			if #list > 0 then
				return list, pool
			end
		end
	end
end

local function draw(player, data, tier)
	local list = candidates(data, tier)
	if not list then
		return false
	end
	local name = player:get_player_name()
	local order = list[math.random(#list)]
	data.active[#data.active + 1] = {id = order.id, given = now(name)}
	data.next_order_at = now(name) + CONST.order_interval
	data.drawn_tier = math.max(data.drawn_tier, tier)
	save(name)
	str_audio.sfx.play("task_new", {player = player})
	str_utils.show_popup(name, "New Company order: " .. str_tasks.order_text(order), 4)
	changed(player)
	return true
end

-- New orders only arrive while driving on the surface: a new bit tier brings one at once, else the timer
local function check_orders(player)
	local data = load(player)
	if #data.active >= CONST.max_active then
		return
	end
	local tier = bit_tier(player)
	if tier > data.drawn_tier then
		local pool = pool_for(tier)
		local has_pool = false
		for _, entry in ipairs(data.active) do
			has_pool = has_pool or order_by_id[entry.id].pool == pool
		end
		local _, from = candidates(data, tier)
		if not has_pool and from == pool and draw(player, data, tier) then
			return
		end
		data.drawn_tier = tier
		save(player:get_player_name())
	end
	if now(player:get_player_name()) >= data.next_order_at then
		draw(player, data, tier)
	end
end

-- player name -> true while the machine is at or above the surface
local surface = {}

-- In the machine only, so a new player in the workshop is not handed orders before driving out
local function at_surface(player)
	return str_mode.get(player) == "vehicle" and surface[player:get_player_name()] == true
end

str_machine.register_on_depth_change(function(player, depth)
	surface[player:get_player_name()] = depth <= 0
	check_depth(player)
end)

str_machine.cargo.register_on_change(str_tasks.refresh_hud)
str_storage.register_on_change(str_tasks.refresh_hud)

function str_tasks.reset(player)
	local name = player:get_player_name()
	cache[name] = fresh(player)
	just_done[name] = nil
	save(name)
	changed(player)
end

-- Boarding only: a player with no saved mode joins in the vehicle mode for a moment before the workshop
str_mode.register_on_change(function(player, mode, old_mode)
	local data = load(player)
	if mode == "vehicle" and old_mode == "foot" and not data.started then
		local name = player:get_player_name()
		data.started = true
		data.drawn_tier = math.max(data.drawn_tier, 1)
		data.next_order_at = math.max(data.next_order_at, now(name) + CONST.first_order_delay)
		save(name)
		str_audio.sfx.play("task_new", {player = player})
		changed(player)
	end
end)

core.register_on_joinplayer(function(player)
	load(player)
	check_depth(player)
	str_tasks.refresh_hud(player)
end)

core.register_on_leaveplayer(function(player)
	local name = player:get_player_name()
	save(name)
	cache[name], surface[name], just_done[name] = nil, nil, nil
end)

local since_check = 0
core.register_globalstep(function(dtime)
	since_check = since_check + dtime
	if since_check < CHECK_INTERVAL then
		return
	end
	since_check = 0
	for _, player in ipairs(core.get_connected_players()) do
		if at_surface(player) then
			check_orders(player)
		end
	end
end)
