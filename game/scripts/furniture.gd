class_name Furniture
## Everything loose or built-in in the block that is not wall, floor or door. Made by tools/make_furniture.py.
## Things that stand on the floor have their origin at the floor under their middle, things on a wall at the middle of
## their back, lamps under a ceiling at the ceiling. The front faces +Z.

const DIR := "res://art/furniture/"
const SMALL_DIR := "res://art/small/" ## bottles, plates, books: made by tools/make_small_things.py
const HOUSE_DIR := "res://art/house/" ## van, boiler, counters: made by tools/make_house_things.py
const HOUSE_FACTS := "res://data/house_things.json"

static var _known := {} ## by file: what it says

const UNKNOWN := Vector3(0.5, 0.5, 0.5)

## Width, height and depth in meters.
const SIZES := {
	# living room
	"wall_unit": Vector3(2.8, 2.1, 0.45), "sofa_bed": Vector3(1.9, 0.85, 0.9), "armchair": Vector3(0.75, 0.85, 0.75),
	"coffee_table": Vector3(1.1, 0.55, 0.55), "tv_stand": Vector3(0.8, 1.1, 0.45), "bookshelf": Vector3(0.8, 1.9, 0.3),
	"floor_lamp": Vector3(0.35, 1.5, 0.35), "wall_carpet": Vector3(2.0, 1.4, 0.02), "rug": Vector3(2.0, 0.01, 1.4),
	"piano": Vector3(1.4, 1.25, 0.6), "telephone_table": Vector3(0.45, 0.75, 0.35),
	# bedroom
	"iron_bed": Vector3(0.85, 0.9, 1.9), "wardrobe": Vector3(1.2, 2.0, 0.55), "nightstand": Vector3(0.4, 0.5, 0.35),
	"sewing_machine_table": Vector3(0.8, 1.0, 0.45),
	# kitchen
	"stove": Vector3(0.5, 0.85, 0.55), "fridge": Vector3(0.6, 1.45, 0.6), "kitchen_cabinet": Vector3(0.8, 0.85, 0.5),
	"wall_cabinet": Vector3(0.8, 0.6, 0.3), "sink_unit": Vector3(0.6, 0.85, 0.5), "dining_table": Vector3(1.1, 0.75, 0.7),
	"stool": Vector3(0.35, 0.45, 0.35), "chair": Vector3(0.42, 0.9, 0.45),
	# bath
	"bathtub": Vector3(1.5, 0.6, 0.7), "toilet": Vector3(0.4, 0.85, 0.65), "wash_basin": Vector3(0.5, 0.3, 0.4),
	"water_heater": Vector3(0.35, 0.7, 0.3), "washing_machine": Vector3(0.6, 0.85, 0.45), "mirror": Vector3(0.45, 0.6, 0.03),
	# building
	"radiator": Vector3(1.0, 0.6, 0.14), "mailboxes": Vector3(1.2, 0.8, 0.18), "fuse_box": Vector3(0.5, 0.65, 0.16),
	"electric_meter": Vector3(0.25, 0.35, 0.12), "garbage_chute": Vector3(0.5, 1.2, 0.5), "notice_board": Vector3(0.95, 0.65, 0.04),
	"door_handle": Vector3(0.14, 0.2, 0.06), "doormat": Vector3(0.6, 0.01, 0.4), "stair_railing": Vector3(1.0, 0.95, 0.05),
	"ceiling_lamp": Vector3(0.3, 0.25, 0.3), "flat_lamp": Vector3(0.25, 0.12, 0.25),
	# loose things
	"bicycle": Vector3(1.7, 1.0, 0.5), "pram": Vector3(0.5, 0.95, 0.9), "cardboard_box": Vector3(0.5, 0.4, 0.4),
	"crate": Vector3(0.6, 0.56, 0.6), "bottle_crate": Vector3(0.42, 0.3, 0.32), "suitcase": Vector3(0.65, 0.45, 0.2),
	"potted_plant": Vector3(0.4, 0.8, 0.4), "radio": Vector3(0.35, 0.22, 0.12), "jars": Vector3(0.4, 0.2, 0.2),
	"shoes": Vector3(0.3, 0.12, 0.3), "coat_rack": Vector3(0.9, 0.4, 0.25), "curtain": Vector3(0.9, 1.7, 0.08),
	"bucket": Vector3(0.3, 0.3, 0.3),
	# yard
	"bench": Vector3(1.6, 0.8, 0.5), "street_lamp": Vector3(0.3, 4.0, 0.8), "garbage_bin": Vector3(0.9, 1.1, 0.8),
	"carpet_frame": Vector3(2.2, 1.9, 0.1), "swing": Vector3(1.8, 2.0, 1.2),
}

## Hang on a wall: origin at the middle of the back.
const ON_WALL: Array[String] = ["wall_carpet", "wall_cabinet", "wash_basin", "water_heater", "mirror", "radiator", "mailboxes",
	"fuse_box", "electric_meter", "notice_board", "door_handle", "coat_rack", "curtain"]
## Hang under a ceiling: origin at the top.
## These take any beating: they get knocked about but never break.
const STURDY: Array[String] = ["bucket", "garbage_bin", "bicycle", "pram", "enamel_mug", "enamel_pot", "frying_pan", "kettle", "samovar",
	"tin_can", "wash_bowl", "football", "toolbox", "paint_can", "slippers", "shoes", "brick", "radiator", "bathtub", "stair_railing",
	"garbage_chute", "carpet_frame", "swing", "street_lamp"]
const ON_CEILING: Array[String] = ["ceiling_lamp", "flat_lamp"]
## Too flat or too small to stop a foot or a bullet.
const FLAT: Array[String] = ["wall_carpet", "rug", "doormat", "door_handle", "curtain"]


## A piece of furniture, ready to place: a solid body, or a plain node for the flat things. Its mesh is the child "Mesh".
## Lamps also have the child "Bulb", which glows, and cabinets with glass doors the child "Glass".
static func make(name: String) -> Node3D:
	var facts := facts(name)
	if not SIZES.has(name) and not facts.has("size"):
		push_error("There is no furniture called \"%s\"" % name)
	var thing: Node3D = Node3D.new() if name in FLAT else RigidBody3D.new()
	thing.name = name
	var dir := _dir(name)
	var model := dir + name + ".obj"
	if not ResourceLoader.exists(model):
		facts = {}
	var mesh := _add_mesh(thing, "Mesh", load(model) if facts else _box_mesh(name), Vector3.ZERO if facts else middle_of(name))
	mesh.gi_mode = GeometryInstance3D.GI_MODE_STATIC
	if facts:
		mesh.material_override = load(dir + facts.look + ".tres")
	if facts.has("bulb"):
		_add_bulb(thing, facts.bulb)
	if facts.has("glass"):
		var pane := QuadMesh.new()
		pane.size = Vector2(facts.glass[3], facts.glass[4])
		_add_mesh(thing, "Glass", pane, _point(facts.glass), load("res://art/materials/glass.tres"))
	if name in ON_WALL and name != "door_handle":
		thing.add_to_group("hung", true) # wall_things.gd lets these fall when the wall behind them goes
	if name in ["wall_carpet", "rug", "doormat"]:
		thing.add_to_group("surface_covering", true)
	if thing is RigidBody3D:
		_make_body(thing, name)
	return thing


## Its weight, its boxes, and the parts that move on their own.
static func _make_body(thing: RigidBody3D, name: String) -> void:
	var facts := facts(name)
	thing.add_to_group("solid", true)
	thing.add_to_group("prop", true)
	thing.set_meta("kind", name)
	var middle := middle_of(name)
	var size := size_of(name)
	thing.mass = facts.get("mass", clampf(size.x * size.y * size.z * 120, 0.3, 80))
	thing.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	thing.freeze = is_fixed(name)
	thing.sleeping = true
	if not thing.freeze: # it may move, so it stays out of the baked light and is lit where it is, see props.gd
		(thing.get_node("Mesh") as MeshInstance3D).gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	thing.physics_material_override = load("res://data/prop_grip.tres")
	Props._set_layers(thing, maxf(size.x, maxf(size.y, size.z)))
	var all := parts(name)
	var shards: Array = facts.get("shatters", []) # solid as one until it breaks, see props.gd
	if shards:
		for box: Array in facts.solid:
			add_shape(thing, box, shards[0])
	for part: String in all:
		if part in shards:
			continue
		if all[part].has("moves") and part_path(name, part) != "":
			var mesh := _add_mesh(thing, part, part_mesh(name, part), Vector3.ZERO)
			mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			mesh.material_override = thing.get_node("Mesh").material_override
		var boxes: Array = all[part].get("solid", [])
		if boxes.is_empty() and all.size() == 1:
			boxes = facts.get("solid", [])
			if boxes.is_empty():
				boxes = [[middle.x, middle.y, middle.z, size.x, size.y, size.z]]
		for box: Array in boxes:
			add_shape(thing, box, part, facts.get("round", false))


static func add_shape(thing: RigidBody3D, box: Array, part: String, ball := false) -> CollisionShape3D:
	var shape := CollisionShape3D.new()
	shape.name = "Shape%d" % thing.get_child_count()
	shape.shape = SphereShape3D.new() if ball else BoxShape3D.new()
	if ball:
		shape.shape.radius = box[3] / 2
	else:
		shape.shape.size = Vector3(box[3], box[4], box[5])
	shape.position = _point(box)
	shape.set_meta("part", part)
	thing.add_child(shape, true)
	return shape


static func shape_size(shape: CollisionShape3D) -> Vector3:
	return shape.shape.size if shape.shape is BoxShape3D else Vector3.ONE * shape.shape.radius * 2


## Screwed on, built in or far too heavy to move.
static func is_fixed(name: String) -> bool:
	return name in ON_WALL or name in ON_CEILING or facts(name).get("fixed", false)


static func size_of(name: String) -> Vector3:
	var facts := facts(name)
	return _point(facts.size) if facts.has("size") else SIZES.get(name, UNKNOWN)


## By name, everything furniture.json says about each part. A thing without parts has one, called "body".
static func parts(name: String) -> Dictionary:
	var found := {}
	for part: Dictionary in facts(name).get("parts", []):
		found[part.name] = part
	return found if found else {"body": {"name": "body"}}


## Where the mesh of a single part lies, or "" when there is none.
static func part_path(name: String, part: String) -> String:
	var path := "%sparts/%s.%s.obj" % [_dir(name), name, part]
	return path if ResourceLoader.exists(path) else ""


static func part_mesh(name: String, part: String) -> Mesh:
	var path := part_path(name, part)
	return load(path) if path else null


## Where the middle of the thing lies, seen from its origin.
static func middle_of(name: String) -> Vector3:
	var size := size_of(name)
	if name in ON_WALL:
		return Vector3(0, 0, size.z / 2)
	return Vector3(0, size.y / 2 * (-1 if name in ON_CEILING else 1), 0)


static func _add_mesh(thing: Node3D, name: String, mesh: Mesh, at: Vector3, material: Material = null) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = name
	node.mesh = mesh
	node.position = at
	if material: # bulbs and panes, which neither take nor block baked light
		node.material_override = material
		node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	thing.add_child(node)
	return node


static func _add_bulb(thing: Node3D, bulb: Array) -> void:
	var ball := SphereMesh.new()
	ball.radius = bulb[3]
	ball.height = bulb[4]
	ball.radial_segments = 12
	ball.rings = 6
	_add_mesh(thing, "Bulb", ball, _point(bulb), load(bulb[5]))


## The lamp's glass is gone: from now on one sees the bulb that was behind it, just as bright.
static func bare_bulb(thing: Node3D) -> void:
	var bulb: Array = facts(thing.get_meta("kind")).get("bulb_bare", [])
	var old := thing.get_node_or_null("Bulb") as MeshInstance3D
	if bulb.is_empty() or old == null:
		return
	var shown := old.visible
	old.queue_free()
	thing.remove_child(old)
	_add_bulb(thing, bulb)
	(thing.get_node("Bulb") as MeshInstance3D).visible = shown


static func _box_mesh(name: String) -> BoxMesh:
	var box := BoxMesh.new()
	box.size = size_of(name)
	box.add_uv2 = true
	return box


static func _point(numbers: Array) -> Vector3:
	return Vector3(numbers[0], numbers[1], numbers[2])


## What the scripts that made the models know about them: pictures, weight, parts, and where they are solid.
static func facts(name: String) -> Dictionary:
	var house := _read(HOUSE_FACTS)
	if house.has(name):
		return house[name]
	var big := _read(DIR + "furniture.json")
	return big[name] if big.has(name) else _read(SMALL_DIR + "small.json").get(name, {})


static func small_kinds() -> Array:
	return _read(SMALL_DIR + "small.json").keys()


static func _dir(name: String) -> String:
	if _read(HOUSE_FACTS).has(name):
		return HOUSE_DIR
	return SMALL_DIR if not SIZES.has(name) else DIR


static func _read(file: String) -> Dictionary:
	if not _known.has(file):
		_known[file] = (load(file) as JSON).data if ResourceLoader.exists(file) else {}
	return _known[file]
