-- Data only. Ids are saved in player data: never rename or reuse one.

-- Reached in order; reward in credits
str_tasks.depths = {
	{id = "depth_25", depth = 25, reward = 100},
	{id = "depth_75", depth = 75, reward = 175},
	{id = "depth_150", depth = 150, reward = 300},
	{id = "depth_250", depth = 250, reward = 500},
	{id = "depth_350", depth = 350, reward = 750},
	{id = "depth_600", depth = 600, reward = 1200},
	{id = "depth_900", depth = 900, reward = 1800},
	{id = "depth_1300", depth = 1300, reward = 2700},
	{id = "depth_1950", depth = 1950, reward = 4000},
	{id = "depth_2600", depth = 2600, reward = 6000},
	{id = "depth_3475", depth = 3475, reward = 9000},
	{id = "depth_4475", depth = 4475, reward = 13000},
	{id = "depth_5000", depth = 5000, reward = 20000},
}

-- Delivery orders by pool. A pool opens at the drill tier of the best bit the player has built, so it only
-- asks for what that bit can dig. goods = {material = count}; blueprint = {category, level}, given instead
-- of credits unless already owned
str_tasks.pools = {
	{title = "Copper", tier = 1, orders = {
		{id = "cu_1", goods = {copper_plate = 5, copper_wire = 5}},
		{id = "cu_2", goods = {copper_plate = 6, copper_wire = 4}, blueprint = {"tank", "copper"}},
		{id = "cu_3", goods = {copper_plate = 4, copper_wire = 10}},
		{id = "cu_4", goods = {copper_plate = 10, copper_wire = 5}, blueprint = {"hull", "copper"}},
		{id = "cu_5", goods = {copper_plate = 12, copper_wire = 6}},
	}},
	{title = "Bronze", tier = 2, orders = {
		{id = "br_1", goods = {bronze = 8, copper_wire = 5}, blueprint = {"tank", "bronze"}},
		{id = "br_2", goods = {bronze = 10, copper_plate = 6}},
		{id = "br_3", goods = {bronze = 6, lapis = 1}},
		{id = "br_4", goods = {bronze = 10, turquoise = 1}, blueprint = {"hull", "bronze"}},
		{id = "br_5", goods = {bronze = 5, silver_wire = 2}},
		{id = "br_6", goods = {bronze = 15, copper_wire = 10}},
	}},
	{title = "Steel", tier = 3, orders = {
		{id = "st_1", goods = {steel = 8, bronze = 4}, blueprint = {"tank", "steel"}},
		{id = "st_2", goods = {steel = 10, bronze = 5}},
		{id = "st_3", goods = {steel = 6, silver_wire = 3}, blueprint = {"engine", "inline4"}},
		{id = "st_4", goods = {steel = 8, opal = 1}},
		{id = "st_5", goods = {steel = 12, jade = 1}, blueprint = {"hull", "steel"}},
		{id = "st_6", goods = {steel = 15, copper_wire = 10}},
	}},
	{title = "Nickel steel", tier = 4, orders = {
		{id = "ni_1", goods = {nickel_steel = 10, lens_glass = 5}},
		{id = "ni_2", goods = {nickel_steel = 8, moonstone = 1}},
		{id = "ni_3", goods = {hardened_steel = 6, ruby = 1}},
		{id = "ni_4", goods = {aluminum_plate = 10, amazonite = 1}},
	}},
	{title = "Aurum alloy", tier = 5, orders = {
		{id = "au_1", goods = {titanium_alloy = 5, silver_wire = 5}},
		{id = "au_2", goods = {hardened_steel = 6, garnet = 1}},
		{id = "au_3", goods = {titanium_alloy = 4, peridot = 1}},
	}},
	{title = "Tungsten", tier = 6, orders = {
		{id = "tu_1", goods = {tungsten_carbide = 10, topaz = 1}},
		{id = "tu_2", goods = {tungsten_carbide = 8, titanium_alloy = 4}},
	}},
}
