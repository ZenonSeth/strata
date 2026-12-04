str_reset = {}
str_reset.modpath = core.get_modpath(core.get_current_modname())

dofile(str_reset.modpath .. "/base.lua")
