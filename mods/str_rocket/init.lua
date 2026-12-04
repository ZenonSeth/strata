str_rocket = {}
str_rocket.modpath = core.get_modpath(core.get_current_modname())

dofile(str_rocket.modpath .. "/base.lua")
dofile(str_rocket.modpath .. "/workshop.lua")
dofile(str_rocket.modpath .. "/site.lua")
dofile(str_rocket.modpath .. "/site_nodes.lua")
dofile(str_rocket.modpath .. "/site_build.lua")
dofile(str_rocket.modpath .. "/rocket.lua")
dofile(str_rocket.modpath .. "/cinematic.lua")
