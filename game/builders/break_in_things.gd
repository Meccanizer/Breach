extends "res://builders/break_in_floors.gd"
## Stand-ins for everything in the plan that has no model yet. Each is made of boxes that are its parts, so that it can be
## shot to pieces, pushed over or opened. What they are made of goes to data/break_in_things.json, for the game.
## A part is [name, middle x, y, z, width, height, depth, what it stands on, more]. Front is +z, the floor is y = 0.

const Known := preload("res://scripts/break_in_things.gd")
const DOOR_USE := ["Open", "Close"]

var made := {} ## by kind: its facts
var kinds := {} ## by block, size: its kind
var skins := {} ## by stuff: how the stand-ins look


func _skins() -> void:
	# their own materials: those of the walls show baked light
	skins = {
		"wood": Surfaces.make("wood", Vector2(2, 1), 0.55, 0.3, 1.0, Color(0.92, 0.86, 0.8), "stand_in_wood"),
		"metal": Surfaces.make("metal", Vector2(1, 1), 0.45, 0.6, 1.0, Color.WHITE, "stand_in_metal"),
		"green": Surfaces.make("metal", Vector2(1, 1), 0.5, 0.5, 1.0, Color(0.5, 0.66, 0.5), "stand_in_green"),
		"blue": Surfaces.make("metal", Vector2(1, 1), 0.5, 0.5, 1.0, Color(0.5, 0.62, 0.8), "stand_in_blue"),
		"plant": Surfaces.make("lawn", Vector2(1, 1), 1.0, 0.05, 1.0, Color(1.7, 1.35, 0.7), "stand_in_hay"),
		"cloth": Surfaces.make("felt", Vector2(2, 2), 0.95, 0.1, 1.0, Color(0.75, 0.85, 0.7), "stand_in_tarpaulin"),
		"coal": Surfaces.make("asphalt", Vector2(1, 1), 0.9, 0.2, 1.0, Color(0.35, 0.35, 0.38), "stand_in_coal"),
		"bricks": Surfaces.make("bricks", Vector2(1, 0.4167), 0.85, 0.25, 1.0, Color.WHITE, "stand_in_bricks"),
	}


## One block of the plan as a thing that can be broken. at: its middle at the floor.
func _stand_in(block: String, size: Vector3, opens: bool) -> Node3D:
	var key := "%s %s %s" % [block, size, opens]
	if not kinds.has(key):
		var kind := block.replace(" ", "_")
		if made.has(kind):
			kind += "_%d" % (kinds.size() + 1)
		kinds[key] = kind
		made[kind] = Furniture.facts(kind) if Furniture.facts(kind).has("look") else _facts_of(block, size, opens)
		Furniture.facts("crate")
		Furniture._known[Furniture.DIR + "furniture.json"][kind] = made[kind]
	return _body_of(kinds[key])


func _body_of(kind: String) -> Node3D:
	var facts: Dictionary = made[kind]
	var thing: RigidBody3D = Furniture.make(kind)
	thing.name = kind.to_pascal_case()
	if facts.has("look"): # it has a model of its own
		return thing
	var old := thing.get_node("Mesh")
	thing.remove_child(old)
	old.free()
	var whole := Shape.new()
	for part: Dictionary in facts.parts:
		var shape := whole
		if part.has("moves"):
			shape = Shape.new()
		for box: Array in part.solid:
			var half := Vector3(box[3], box[4], box[5]) / 2
			var middle := Vector3(box[0], box[1], box[2])
			shape.box(middle - half, middle + half)
		if part.has("moves"):
			var mesh := _mesh_node(shape.mesh(false), skins[facts.skin], Transform3D.IDENTITY, false)
			mesh.name = part.name
			mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			thing.add_child(mesh)
	var mesh := _mesh_node(whole.mesh(facts.fixed), skins[facts.skin])
	mesh.name = "Mesh"
	mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	thing.add_child(mesh)
	thing.move_child(mesh, 0)
	return thing


func _write_things() -> void:
	var file := FileAccess.open(Known.FILE, FileAccess.WRITE)
	file.store_string(JSON.stringify(made, " ", false))


# --- what they are made of ---

func _facts_of(block: String, size: Vector3, opens: bool) -> Dictionary:
	var w := size.x
	var h := size.y
	var d := size.z
	match block:
		"bar counter", "reception desk", "workbench", "tool bench", "plant bench", "radio table":
			return _counter(w, h, d, opens)
		"cutting table":
			return _facts(size, "wood", "wood", 30, _table(w, h, d))
		"overturned table":
			return _facts(size, "wood", "wood", 24, [["top", 0, h / 2, 0, w, h, 0.05, []], ["leg_a", -w / 2 + 0.12, h * 0.85, -d / 2, 0.06, 0.06, d - 0.05, ["top"]],
					["leg_b", w / 2 - 0.12, h * 0.85, -d / 2, 0.06, 0.06, d - 0.05, ["top"]], ["leg_c", -w / 2 + 0.12, h * 0.15, -d / 2, 0.06, 0.06, d - 0.05, ["top"]],
					["leg_d", w / 2 - 0.12, h * 0.15, -d / 2, 0.06, 0.06, d - 0.05, ["top"]]])
		"boiler":
			return _facts(size, "metal", "metal", 900, [["drum", 0, 0.95, -0.05, w * 0.8, 1.5, d * 0.8, ["feet"]], ["feet", 0, 0.1, -0.05, w * 0.7, 0.2, d * 0.7, []],
					["pipe", -w * 0.2, 1.95, -0.05, 0.25, 0.5, 0.25, ["drum"]], ["ash_box", 0, 0.32, d * 0.38, 0.5, 0.24, 0.16, ["drum"]],
					["hatch", 0, 0.85, d * 0.35 + 0.02, 0.6, 0.5, 0.04, ["drum"], _hinge(-0.3, 0.85, d * 0.35 + 0.02)]],
					[_hold("hatch", "drum", 0, 0.86, d * 0.35 - 0.2, 0.56, 0.36, 0.3)], true)
		"car under a tarpaulin":
			var lid := {"moves": {"hinge": [w * 0.28, 0.86, 0], "axis": [0, 0, 1], "angle": 65}, "use": DOOR_USE}
			return _facts(size, "metal", "cloth", 850, [["frame", 0, 0.42, 0, w, 0.42, d * 0.96, []], ["bonnet", -w * 0.33, 0.74, 0, w * 0.33, 0.24, d * 0.92, ["frame"]],
					["cabin", w * 0.05, 0.98, 0, w * 0.44, 0.72, d * 0.88, ["frame"]], ["boot", w * 0.39, 0.7, 0, w * 0.2, 0.12, d * 0.9, ["frame"]],
					["lid", w * 0.39, 0.86, 0, w * 0.22, 0.04, d * 0.92, ["frame"], lid], ["wheel_a", -w * 0.32, 0.16, 0, 0.6, 0.32, d * 0.99, []], ["wheel_b", w * 0.32, 0.16, 0, 0.6, 0.32, d * 0.99, []]],
					[_hold("lid", "boot", w * 0.39, 0.8, 0, w * 0.18, 0.1, d * 0.8)] if opens else [], true)
		"cart", "hay cart":
			var parts := [["bed", 0, h * 0.55, 0, w, 0.08, d, ["axle"]], ["axle", 0, h * 0.28, 0, w * 0.5, h * 0.44, 0.1, []],
					["wheel_a", w * 0.2, h * 0.3, -d / 2 + 0.03, h * 0.6, h * 0.6, 0.06, ["axle"]], ["wheel_b", w * 0.2, h * 0.3, d / 2 - 0.03, h * 0.6, h * 0.6, 0.06, ["axle"]],
					["legs", -w * 0.4, h * 0.27, 0, 0.08, h * 0.5, d * 0.8, []],
					["side_a", 0, h * 0.78, -d / 2 + 0.02, w, h * 0.38, 0.04, ["bed"]], ["side_b", 0, h * 0.78, d / 2 - 0.02, w, h * 0.38, 0.04, ["bed"]],
					["end_a", -w / 2 + 0.02, h * 0.78, 0, 0.04, h * 0.38, d - 0.08, ["bed"]], ["end_b", w / 2 - 0.02, h * 0.78, 0, 0.04, h * 0.38, d - 0.08, ["bed"]]]
			if opens:
				parts.append(["cover", 0, h * 0.98, 0, w, 0.03, d, ["side_a", "side_b"], {"moves": {"hinge": [0, h * 0.98, -d / 2], "axis": [-1, 0, 0], "angle": 95}, "use": DOOR_USE}])
			else:
				parts.append(["hay", 0, h * 0.8, 0, w - 0.1, h * 0.4, d - 0.1, ["bed"], {"stuff": "plant", "loose": true}])
			return _facts(size, "wood", "wood", 70, parts, [_hold("cover", "bed", 0, h * 0.76, 0, w - 0.3, h * 0.3, d - 0.2)] if opens else [])
		"hay bales":
			return _facts(size, "plant", "plant", 60, [["low_a", -w / 4, h / 4, 0, w / 2 - 0.01, h / 2, d, []], ["low_b", w / 4, h / 4, 0, w / 2 - 0.01, h / 2, d, []],
					["high", 0, h * 0.75, 0, w * 0.6, h / 2 - 0.01, d * 0.95, ["low_a", "low_b"]]])
		"stack of pallets", "pallets", "stacked planks":
			return _stack(block, w, h, d)
		"wood pile", "firewood":
			return _logs(w, h, d)
		"lathe":
			return _facts(size, "metal", "green", 420, [["base_a", -w * 0.35, 0.35, 0, w * 0.25, 0.7, d * 0.8, []], ["base_b", w * 0.35, 0.35, 0, w * 0.25, 0.7, d * 0.8, []],
					["bed", 0, 0.78, 0, w, 0.16, d * 0.7, ["base_a", "base_b"]], ["head", -w * 0.32, 1.08, 0, w * 0.3, 0.44, d * 0.7, ["bed"]],
					["chuck", -w * 0.12, 1.08, 0, 0.1, 0.24, 0.24, ["head"]], ["tail", w * 0.36, 0.99, 0, w * 0.16, 0.26, 0.2, ["bed"]], ["wheel", w * 0.1, 0.98, d * 0.38, 0.2, 0.2, 0.05, ["bed"]]])
		"water barrel", "rain barrels":
			var parts := []
			var count := maxi(1, roundi(w / 0.75))
			for i in count:
				parts.append(["barrel_%d" % i, w * ((i + 0.5) / count - 0.5), h / 2, 0, minf(0.6, w / count - 0.04), h, minf(0.6, d), []])
			return _facts(size, "metal", "blue", 45 * count, parts)
		"cable drum":
			return _facts(size, "wood", "wood", 55, [["core", 0, h / 2, 0, h * 0.5, h * 0.5, d - 0.14, ["disc_a", "disc_b"]], ["disc_a", 0, h / 2, -d / 2 + 0.035, h, h, 0.07, []], ["disc_b", 0, h / 2, d / 2 - 0.035, h, h, 0.07, []]])
		"coal heap", "heap of bricks":
			var stuff := "coal" if block == "coal heap" else "bricks"
			return _facts(size, "metal", stuff, 600, [["low", 0, h * 0.17, 0, w, h * 0.34, d, []], ["middle", 0.03, h * 0.5, -0.02, w * 0.68, h * 0.32, d * 0.7, ["low"]], ["top", -0.04, h * 0.83, 0.02, w * 0.36, h * 0.34, d * 0.4, ["middle"]]], [], true)
		"potato bin":
			return _facts(size, "wood", "wood", 40, _chest(w, h, d), [_hold("lid", "bottom", 0, h * 0.45, 0, w - 0.12, h * 0.6, d - 0.12)])
		"wine rack":
			var parts := [["side_a", -w / 2 + 0.02, h / 2, 0, 0.04, h, d, []], ["side_b", w / 2 - 0.02, h / 2, 0, 0.04, h, d, []]]
			for i in 5:
				parts.append(["shelf_%d" % i, 0, 0.08 + (h - 0.12) * i / 4, 0, w - 0.08, 0.04, d, ["side_a", "side_b"]])
			parts.append(["flap", -w * 0.24, 0.08 + (h - 0.12) * 0.375, d / 2, w * 0.45, (h - 0.12) / 4 - 0.06, 0.03, ["shelf_1"], _hinge(-w / 2 + 0.05, 0.6, d / 2)])
			return _facts(size, "wood", "wood", 60, parts, [_hold("flap", "shelf_1", -w * 0.24, 0.12 + (h - 0.12) * 0.375, 0, w * 0.42, (h - 0.12) / 4 - 0.1, d - 0.1)])
		"stacked furniture": # three heights to climb: a chest, two on each other, three on each other
			var parts := []
			for i in 3:
				for j in i + 1:
					parts.append(["chest_%d_%d" % [i, j], 0, 0.7 * j + 0.35, d * (1 - i) / 3, w, 0.69, d / 3 - 0.01, ["chest_%d_%d" % [i, j - 1]] if j else []])
			return _facts(size, "wood", "wood", 160, parts, [], true)
		"delivery van":
			return _facts(size, "metal", "blue", 1500, [["frame", 0, 0.5, 0, w, 0.3, d * 0.94, []], ["cabin", -w * 0.36, 1.2, 0, w * 0.24, 1.1, d * 0.92, ["frame"]], ["box", w * 0.13, 1.4, 0, w * 0.7, 1.5, d * 0.96, ["frame"]],
					["windscreen", -w * 0.485, 1.4, 0, 0.02, 0.5, d * 0.8, ["cabin"], {"stuff": "glass"}], ["wheel_a", -w * 0.32, 0.18, 0, 0.7, 0.36, d, []], ["wheel_b", w * 0.3, 0.18, 0, 0.7, 0.36, d, []]], [], true)
		"truck": # low in the east, where one climbs up
			return _facts(size, "metal", "green", 3000, [["frame", 0, 0.55, 0, w, 0.3, d * 0.9, []], ["bonnet", w * 0.4, 0.62, 0, w * 0.2, 0.16, d * 0.8, ["frame"]], ["cabin", w * 0.215, 1.05, 0, w * 0.17, 0.7, d * 0.95, ["frame"]],
					["load", -w * 0.18, 1.4, 0, w * 0.62, 1.4, d, ["frame"]], ["wheel_a", w * 0.3, 0.2, 0, 0.8, 0.4, d, []], ["wheel_b", -w * 0.3, 0.2, 0, 0.8, 0.4, d, []]], [], true)
	push_error("There is no stand-in for \"%s\"" % block)
	return _facts(size, "wood", "wood", 20, [["body", 0, h / 2, 0, w, h, d, []]])


func _facts(size: Vector3, stuff: String, skin: String, mass: float, parts: Array, holds: Array = [], fixed := false) -> Dictionary:
	var all := []
	for part: Array in parts:
		var one := {"name": part[0], "solid": [part.slice(1, 7)], "on": part[7]}
		if part.size() > 8:
			one.merge(part[8])
		all.append(one)
	return {"size": [size.x, size.y, size.z], "stuff": stuff, "skin": skin, "mass": mass, "fixed": fixed, "parts": all, "holds": holds}


func _hinge(x: float, y: float, z: float) -> Dictionary:
	return {"moves": {"hinge": [x, y, z], "axis": [0, -1, 0], "angle": 100}, "use": DOOR_USE}


func _hold(behind: String, on: String, x: float, y: float, z: float, w: float, h: float, d: float) -> Dictionary:
	return {"behind": behind, "on": on, "box": [x, y, z, w, h, d]}


func _table(w: float, h: float, d: float) -> Array:
	var legs := ["leg_a", "leg_b", "leg_c", "leg_d"]
	var parts := []
	for i in 4:
		parts.append([legs[i], (w / 2 - 0.06) * (1 if i % 2 else -1), (h - 0.05) / 2, (d / 2 - 0.06) * (1 if i > 1 else -1), 0.07, h - 0.05, 0.07, []])
	parts.append(["shelf", 0, h * 0.25, 0, w - 0.1, 0.03, d - 0.1, legs])
	parts.append(["top", 0, h - 0.025, 0, w, 0.05, d, legs])
	return parts


## A bench or a counter with a cupboard under one half.
func _counter(w: float, h: float, d: float, opens: bool) -> Dictionary:
	if not opens:
		return _facts(Vector3(w, h, d), "wood", "wood", 45, _table(w, h, d))
	var wide := minf(w * 0.48, 0.95)
	var x := -w / 2 + wide / 2
	var parts := [["bottom", x, 0.06, 0, wide, 0.04, d - 0.06, ["side_a", "side_b"]], ["side_a", -w / 2 + 0.02, (h - 0.05) / 2, 0, 0.04, h - 0.05, d - 0.06, []],
			["side_b", -w / 2 + wide - 0.02, (h - 0.05) / 2, 0, 0.04, h - 0.05, d - 0.06, []], ["back", x, (h - 0.05) / 2, -d / 2 + 0.05, wide - 0.08, h - 0.07, 0.03, ["side_a", "side_b"]],
			["shelf", x, h * 0.5, 0, wide - 0.08, 0.03, d - 0.12, ["side_a", "side_b"]], ["leg", w / 2 - 0.04, (h - 0.05) / 2, 0, 0.07, h - 0.05, d - 0.1, []],
			["front", (w / 2 - w / 2 + wide) / 2, h * 0.62, -d / 2 + 0.05, w - wide - 0.08, h * 0.55, 0.03, ["side_b", "leg"]],
			["top", 0, h - 0.025, 0, w, 0.05, d, ["side_a", "side_b", "leg"]],
			["door", x, (h - 0.05) / 2 + 0.03, d / 2 - 0.015, wide - 0.02, h - 0.13, 0.03, ["side_a"], _hinge(-w / 2, h / 2, d / 2 - 0.015)]]
	return _facts(Vector3(w, h, d), "wood", "wood", 60, parts, [_hold("door", "shelf", x, h * 0.5 + 0.16, 0, wide - 0.12, 0.26, d - 0.16)])


func _chest(w: float, h: float, d: float) -> Array:
	return [["bottom", 0, 0.03, 0, w, 0.06, d, []], ["back", 0, h / 2, -d / 2 + 0.02, w, h - 0.1, 0.04, ["bottom"]], ["front", 0, h / 2, d / 2 - 0.02, w, h - 0.1, 0.04, ["bottom"]],
			["side_a", -w / 2 + 0.02, h / 2, 0, 0.04, h - 0.1, d - 0.08, ["bottom"]], ["side_b", w / 2 - 0.02, h / 2, 0, 0.04, h - 0.1, d - 0.08, ["bottom"]],
			["lid", 0, h - 0.02, 0, w, 0.04, d, ["back", "front"], {"moves": {"hinge": [0, h - 0.02, -d / 2], "axis": [-1, 0, 0], "angle": 95}, "use": DOOR_USE}]]


## Pallets or planks on each other. The pallets behind the bathhouse make three steps that lead up to its roof.
func _stack(block: String, w: float, h: float, d: float) -> Dictionary:
	var parts := []
	var columns := 3 if block == "pallets" else 1
	for i in columns:
		var tall := h * (i + 1) / columns
		var layers := roundi(tall / (0.14 if block != "stacked planks" else 0.2))
		for j in layers:
			var high := tall / layers
			parts.append(["layer_%d_%d" % [i, j], 0, high * (j + 0.5), d * ((columns - 1) / 2.0 - i) / columns, w * (1.0 if j % 2 == 0 else 0.96), high - 0.02, d / columns - 0.01, ["layer_%d_%d" % [i, j - 1]] if j else []])
	return _facts(Vector3(w, h, d), "wood", "wood", 25 * parts.size(), parts, [], block == "pallets")


func _logs(w: float, h: float, d: float) -> Dictionary:
	var parts := []
	var across := maxi(2, roundi(w / 0.45))
	var rows := maxi(2, roundi(h / 0.3))
	for j in rows:
		for i in across:
			parts.append(["log_%d_%d" % [j, i], w * ((i + 0.5) / across - 0.5), h / rows * (j + 0.5), 0.02 * ((i + j) % 2), w / across - 0.02, h / rows - 0.02, d * (0.92 + 0.08 * ((i * 2 + j) % 2)), ["log_%d_%d" % [j - 1, i]] if j else []])
	return _facts(Vector3(w, h, d), "wood", "wood", 12 * parts.size(), parts)
