extends "res://builders/break_in.gd"
## The same house for the second lighting version: the sun shines live, and only its bounced light is baked.


func build() -> Node:
	if not FileAccess.file_exists(ProjectSettings.globalize_path(PLAN)):
		return _rebuild_floors("res://scenes/break_in_sun.tscn")
	var house := super()
	house.name = "BreakInSun"
	house.get_node("Sun").light_bake_mode = Light3D.BAKE_DYNAMIC
	return house
