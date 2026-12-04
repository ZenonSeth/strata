str_slices = {}
str_slices.modpath = core.get_modpath(core.get_current_modname())

dofile(str_slices.modpath .. "/base.lua")
dofile(str_slices.modpath .. "/picker.lua")
dofile(str_slices.modpath .. "/hud.lua")
