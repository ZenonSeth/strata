-- Top left of the HUD bar, in both modes: the player's slice, then the unread mail notice
local STATUS_HUD = "str_slices:status"
local LABEL_COLOR = "#A89F8C"
local MAIL_COLOR = "#FFE040"
local REFRESH = 1

str_hud.register_text(STATUS_HUD, {
	position = {x = 0, y = 0}, offset = {x = 42, y = 22}, size = 1.3, color = 0xA89F8C,
	align = "left", mono = true,
})

local shown = {}

local function show(player)
	local name = player:get_player_name()
	local text = core.colorize(LABEL_COLOR, "Slice: ")
		.. core.colorize(str_gui.theme.text, tostring(str_slices.get(player) + 1))
	if str_mail.unread_count(name) > 0 then
		text = text .. "   " .. core.colorize(MAIL_COLOR, "You got mail!")
	end
	if shown[name] ~= text then
		shown[name] = text
		str_hud.set_text(player, STATUS_HUD, text)
	end
end

str_mail.register_on_change(show)
core.register_on_joinplayer(show)

core.register_on_leaveplayer(function(player)
	shown[player:get_player_name()] = nil
end)

local timer = 0
core.register_globalstep(function(dtime)
	timer = timer + dtime
	if timer < REFRESH then
		return
	end
	timer = 0
	for _, player in ipairs(core.get_connected_players()) do
		show(player)
	end
end)
