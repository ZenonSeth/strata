str_upgrades = {}
str_upgrades.modpath = core.get_modpath(core.get_current_modname())

dofile(str_upgrades.modpath .. "/base.lua")
dofile(str_upgrades.modpath .. "/station.lua")
dofile(str_upgrades.modpath .. "/uses.lua")
