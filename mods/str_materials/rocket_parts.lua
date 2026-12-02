-- Data only. Rocket parts assembled in the launch workshop (str_rocket): from = {material = amount}.
-- Volume is 1, weight the sum of the inputs, and price REFINE_MARKUP times the inputs (see base.lua), unless set here.
return {
	{
		name = "turbopump",
		description = "Turbopump assembly",
		from = {deep_alloy = 8, tungsten_carbide = 6, bronze = 4, diamond = 2},
	},
	{
		name = "engine_nozzle",
		description = "Engine nozzle and injector",
		from = {tungsten_carbide = 10, copper_plate = 12, platinum_alloy = 4, titanium_alloy = 4},
	},
	{
		name = "star_tracker",
		description = "Autonomous star-tracker",
		from = {gold_wire = 15, silver_wire = 15, lens_glass = 10, starstone = 1},
	},
	{
		name = "thermal_shield",
		description = "Thermal shield panel",
		from = {aluminum_plate = 2, ceramic_tile = 2},
	},
	{
		name = "cryo_fuel_cell",
		description = "Cryo fuel tank",
		from = {rocket_propellant = 3, aluminum_plate = 4, lens_glass = 1},
	},
	{
		name = "hypergolic_igniter",
		description = "Hypergolic engine igniter",
		from = {fuel_rod = 1, lead_plate = 2, dragonstone = 1},
	},
	{
		name = "crew_capsule",
		description = "Crew capsule",
		from = {hardened_steel = 12, lead_plate = 6, lens_glass = 4, ceramic_tile = 6},
	},
	{
		name = "life_support",
		description = "Life support system",
		from = {aluminum_plate = 10, copper_wire = 12, silver_wire = 6, graphite = 8},
	},
}
