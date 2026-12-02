-- Data only. Rocket site build stages, in order.
-- duration = seconds the build timer runs once started.
-- materials = {material = amount} paid from storage then cargo hold (like str_storage / str_machine.cargo).
-- parts = {rocket_part = amount} consumed from the launch workshop's output.
-- A stage unlocks only after the previous one is complete; each stage adds to the rocket's look later.
return {
	{
		name = "pad",
		description = "Flame trench & blast pad",
		duration = 300,
		materials = {steel = 40, lead_plate = 20, nickel_steel = 15, lava = 10},
		parts = {},
	},
	{
		name = "tower",
		description = "Launch tower & umbilicals",
		duration = 300,
		materials = {steel = 30, nickel_steel = 20, copper_wire = 15, bronze = 10, aluminum_plate = 5},
		parts = {},
	},
	{
		name = "stage_1",
		description = "Stage 1: heavy booster",
		duration = 480,
		materials = {aluminum_plate = 25, deep_alloy = 15, cryo_fuel_cell = 20},
		parts = {turbopump = 3, engine_nozzle = 3, hypergolic_igniter = 3},
	},
	{
		name = "stage_2",
		description = "Stage 2: vacuum stage",
		duration = 480,
		materials = {deep_alloy = 15, titanium_alloy = 10, platinum_alloy = 8, cryo_fuel_cell = 20},
		parts = {turbopump = 3, engine_nozzle = 3, hypergolic_igniter = 3},
	},
	{
		name = "capsule",
		description = "Escape capsule & drive",
		duration = 600,
		materials = {cryo_fuel_cell = 10},
		parts = {crew_capsule = 1, life_support = 1, star_tracker = 1, thermal_shield = 30},
	},
}
