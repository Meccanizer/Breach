extends "res://builders/hallway.gd"
## The same room for the second lighting version: the sun shines live, and only its bounced light is baked.


func build() -> Node:
	var room := super()
	room.name = "HallwaySun"
	room.get_node("Sun").light_bake_mode = Light3D.BAKE_DYNAMIC
	return room
