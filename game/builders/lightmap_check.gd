extends RefCounted
## A closed gray room with one lamp, for testing that baked light survives wall damage.


func build() -> Node:
	var root := GameWorld.new()
	root.name = "LightmapCheck"
	var picture := Image.create_empty(72, 72, false, Image.FORMAT_RGB8)
	picture.fill(Color(0.6, 0.6, 0.6))
	var gray := Surfaces.of(ImageTexture.create_from_image(picture), null, Vector2.ONE, 0.9, 0.2)
	var walls := {
		"Back": [Vector3(-2, 0, -2), Vector3.BACK, 3.0], "Front": [Vector3(2, 0, 2), Vector3.FORWARD, 3.0],
		"Left": [Vector3(-2, 0, 2), Vector3.RIGHT, 3.0], "Right": [Vector3(2, 0, -2), Vector3.LEFT, 3.0],
		"Floor": [Vector3(-2, 0, 2), Vector3.UP, 4.0], "Ceiling": [Vector3(-2, 3, -2), Vector3.DOWN, 4.0],
	}
	for wall_name in walls:
		var w: Array = walls[wall_name]
		var panel := Kit.panel(Kit.DRYWALL, w[0], w[1], 4.0, w[2], 0.12, gray, gray)
		panel.name = wall_name
		root.add_child(panel)
	var lamp := OmniLight3D.new()
	lamp.name = "Lamp"
	lamp.position = Vector3(0, 2.4, 0)
	lamp.omni_range = 8
	lamp.light_energy = 2
	lamp.light_bake_mode = Light3D.BAKE_STATIC
	root.add_child(lamp)
	var lightmap := LightmapGI.new()
	lightmap.set_script(load("res://scripts/baked_light.gd"))
	lightmap.name = "LightmapGI"
	lightmap.quality = LightmapGI.BAKE_QUALITY_HIGH
	lightmap.directional = true
	lightmap.interior = true
	root.add_child(lightmap)
	return root
