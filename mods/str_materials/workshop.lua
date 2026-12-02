-- Data only. Made in the launch workshop (str_rocket): from = {material = amount}.
-- Volume is 1, weight the sum of the inputs, and price REFINE_MARKUP times the inputs (see base.lua), unless set here.
return {
	{name = "rocket_propellant", description = "Rocket propellant", from = {oil = 2, sulphur = 1}},
	{name = "ceramic_tile", description = "Ceramic tile", from = {lens_glass = 1, lava = 1}},
	{name = "fuel_rod", description = "Fuel rod", from = {uranium = 2, lead_plate = 1, graphite = 1}},
}
