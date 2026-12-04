str_admin = {}
str_admin.modpath = core.get_modpath(core.get_current_modname())

-- Local-only admin tools: a missing base.lua is normal, a broken one is logged
local base = str_admin.modpath .. "/base.lua"
local file = io.open(base, "r")
if file then
	file:close()
	local ok, err = pcall(dofile, base)
	if not ok then
		core.log("error", "str_admin: failed to load base.lua: " .. tostring(err))
	end
end
