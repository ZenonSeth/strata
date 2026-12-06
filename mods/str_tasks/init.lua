str_tasks = {}
str_tasks.modpath = core.get_modpath(core.get_current_modname())

dofile(str_tasks.modpath .. "/tasks.lua")
dofile(str_tasks.modpath .. "/base.lua")
dofile(str_tasks.modpath .. "/inventory_tab.lua")
dofile(str_tasks.modpath .. "/company_tab.lua")
