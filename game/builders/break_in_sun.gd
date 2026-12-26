extends "res://builders/break_in.gd"
## The same house for the second lighting version: the sun shines live, and only its bounced light is baked.


func build() -> Node:
	var house := super()
	house.name = "BreakInSun"
	house.get_node("Sun").light_bake_mode = Light3D.BAKE_DYNAMIC
	return house
