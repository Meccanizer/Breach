extends "res://builders/apartments.gd"
## The same block for the second lighting version: the sun shines live, and only its bounced light is baked.


func build() -> Node:
	var block := super()
	block.name = "ApartmentsSun"
	block.get_node("Sun").light_bake_mode = Light3D.BAKE_DYNAMIC
	return block
