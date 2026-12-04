-- Upgrade station, 2x2: a steel bench with a cabinet (bottom row), a gantry with a lens over a scan pad and a
-- screen (top row). Every workshop starts with one; it is never made or sold, so a lost one comes back there.

local BL = {
	{-16/32, 12/32, -16/32, 16/32, 16/32, 16/32},
	{-16/32, -16/32, -15/32, -12/32, 12/32, -11/32},
	{-16/32, -16/32, 11/32, -12/32, 12/32, 15/32},
	{-16/32, 8/32, -11/32, -12/32, 12/32, 11/32},
	{-16/32, -16/32, -11/32, -12/32, -12/32, 11/32},
	{-4/32, -16/32, -10/32, 16/32, 12/32, 16/32},
}

local BR = {
	{-16/32, 12/32, -16/32, 16/32, 16/32, 16/32},
	{12/32, -16/32, -15/32, 16/32, 12/32, -11/32},
	{12/32, -16/32, 11/32, 16/32, 12/32, 15/32},
	{12/32, 8/32, -11/32, 16/32, 12/32, 11/32},
	{12/32, -16/32, -11/32, 16/32, -12/32, 11/32},
	{-16/32, -16/32, -10/32, 4/32, 12/32, 16/32},
}

local TL = {
	{-10/32, -7/32, 10/32, 16/32, 14/32, 14/32},
	{-2/32, -16/32, 10/32, 2/32, -7/32, 14/32},
	{6/32, -16/32, 2/32, 10/32, 8/32, 6/32},
	{6/32, 5/32, 2/32, 16/32, 8/32, 6/32},
	{12/32, -3/32, 0, 16/32, 5/32, 8/32},
	{13/32, -5/32, 1/32, 16/32, -3/32, 7/32},
	{6/32, -16/32, -2/32, 16/32, -14/32, 10/32},
}

local TR = {
	{-16/32, -7/32, 10/32, 10/32, 14/32, 14/32},
	{-2/32, -16/32, 10/32, 2/32, -7/32, 14/32},
	{-10/32, -16/32, 2/32, -6/32, 8/32, 6/32},
	{-16/32, 5/32, 2/32, -6/32, 8/32, 6/32},
	{-16/32, -3/32, 0, -12/32, 5/32, 8/32},
	{-16/32, -5/32, 1/32, -13/32, -3/32, 7/32},
	{-16/32, -16/32, -2/32, -6/32, -14/32, 10/32},
}

local TEXTURE = "str_interior_shop_upgrade_"

str_furnish.register_piece("station", {
	description = "Upgrade station",
	material = "metal",
	prompt = "Upgrades",
	craft = false,
	window = str_upgrades.show_at,
	info = "Place it in your workshop on the concrete floor\nRight-click it to upgrade the machine and create items",
	image = "str_upgrades_station.png",
	-- where the workshop schematic used to hold it
	default_spot = {pos = vector.new(1, 1, 8), param2 = 3},
	variants = {
		{id = "floor", support = str_groups.SHOP_FLOOR, cells = {
			{node = "station_bl", offset = vector.zero(), boxes = BL, texture = TEXTURE .. "bl",
				-- spans the right half too, so the whole bench is easy to point at
				selection = {{-16/32, -16/32, -16/32, 48/32, 16/32, 16/32}}},
			{node = "station_br", offset = vector.new(1, 0, 0), boxes = BR, texture = TEXTURE .. "br",
				selection = {{-15/32, -15/32, -15/32, 15/32, 15/32, 15/32}}},
			{node = "station_tl", offset = vector.new(0, 1, 0), boxes = TL, texture = TEXTURE .. "tl", light_source = 5,
				-- one solid box over both top halves, so the gaps under the gantry still point at it
				selection = {{-10/32, -16/32, -3/32, 42/32, 14/32, 14/32}}},
			{node = "station_tr", offset = vector.new(1, 1, 0), boxes = TR, texture = TEXTURE .. "tr", light_source = 5},
		}},
	},
})

-- Copies of the old schematic in unused interior slots
for _, part in ipairs({"bl", "br", "tl", "tr"}) do
	core.register_alias("str_interior:shop_upgrade_" .. part, "str_upgrades:station_" .. part)
end
