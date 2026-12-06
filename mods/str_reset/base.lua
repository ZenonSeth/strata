local FORMNAME = "str_reset:confirm"
local WIDTH = 10
local PAD = 0.6
local TEXT_H = 8.4
local BUTTON_W, BUTTON_H, BUTTON_GAP = 3.6, 0.8, 0.4
local HEIGHT = str_gui.CONTENT_Y + TEXT_H + 0.4 + BUTTON_H + 0.4
-- The hand item list is set by the mode, not by the player
local KEEP_LISTS = {hand = true}

local TEXT = table.concat({
	"Start a new run from scratch?",
	"",
	"Everything is reset: your machine goes back to stock, your workshop to how you found it, and your hotbars, "
		.. "shop storage, credits, blueprints, discoveries, tasks, transmissions and story mail are cleared. "
		.. "Your debt is restored.",
	"",
	"Your elevators, waypoints, cargo crates and rocket sites are removed from the map, with everything in them.",
	"",
	"Your play time restarts, so you can compete for new ending times.",
	"",
	"Kept: mail from other players, your all-time stats and best ending times, your looks and settings. "
		.. "Dug tunnels stay.",
}, "\n")

local esc = core.formspec_escape

local function show(name)
	local left = (WIDTH - 2 * BUTTON_W - BUTTON_GAP) / 2
	local y = HEIGHT - BUTTON_H - 0.4
	core.show_formspec(name, FORMNAME, table.concat({
		str_gui.header(WIDTH, HEIGHT, "Reset Run"),
		("textarea[%g,%g;%g,%g;;;%s]"):format(PAD, str_gui.CONTENT_Y, WIDTH - 2 * PAD, TEXT_H, esc(TEXT)),
		("style[confirm_reset:hovered;bgcolor=%s]"):format(str_gui.theme.danger),
		("button[%g,%g;%g,%g;confirm_reset;Confirm Reset]"):format(left, y, BUTTON_W, BUTTON_H),
		("button[%g,%g;%g,%g;back;Back]"):format(left + BUTTON_W + BUTTON_GAP, y, BUTTON_W, BUTTON_H),
	}))
end

local function clear_inventory(player)
	local inv = player:get_inventory()
	for listname in pairs(inv:get_lists()) do
		if not KEEP_LISTS[listname] then
			inv:set_list(listname, {})
		end
	end
end

-- Puts the player's progress back to a new game's; they must be on foot
function str_reset.run(player)
	local name = player:get_player_name()
	if str_mode.get(player) ~= "foot" or not str_machine.reset(player) then
		return false
	end
	str_playtime.reset(name)
	clear_inventory(player)
	str_storage.clear(player)
	str_player_resources.set_credits(player, 0)
	str_story.reset(player)
	str_recipes.reset(player)
	str_transmissions.reset_run(player)
	str_refinery.reset(player)
	str_company.reset_buyback(player)
	str_tasks.reset(player)
	str_mail.clear_story(name)
	str_start.send_starting_mail(name)
	str_start.reset_letter(player)
	str_elevators.remove_owned(name)
	str_horizontal.remove_owned(name)
	str_cargo_crates.remove_owned(name)
	str_rocket.reset(player)
	str_interior_storage.clear(name)
	str_furnish.clear_pending(name)
	str_start.replace_interior(player)
	core.log("action", "str_reset: " .. name .. " reset their run")
	return true
end

str_sleep.set_reset_handler(function(player)
	show(player:get_player_name())
end)

core.register_on_player_receive_fields(function(player, formname, fields)
	if formname ~= FORMNAME then
		return
	end
	local name = player:get_player_name()
	if fields.back then
		str_sleep.show_bed(name)
	elseif fields.confirm_reset then
		core.close_formspec(name, FORMNAME)
		if str_mode.get(player) == "foot" then
			str_sleep.night(player, function(sleeper)
				if not str_reset.run(sleeper) then
					str_utils.show_popup(name, "The run could not be reset.", 3, true)
				end
			end, str_start.show_letter)
		end
	end
end)
