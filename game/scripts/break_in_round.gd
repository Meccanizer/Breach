extends RefCounted
## What differs in the break-in house from round to round: which doors are locked or boarded up, which panels are out of
## their frames, which holes are open, how the furniture stands, whether the truck is there. One number decides it all, so
## every computer builds the same house. The rules are in docs/maps/break_in.json, "versions".


## What a number makes of the house: {dice, out: panels and holes that are open, barred: {door: "locked" or "boarded"}, setup: {room: number}, truck}.
static func pick(rules: Dictionary, number: int) -> Dictionary:
	var dice := RandomNumberGenerator.new()
	dice.seed = number
	var out := {}
	for panel: String in rules.panels:
		if dice.randf() < rules.panel_out:
			out[panel] = true
	for hole: String in rules.holes:
		if dice.randf() < rules.hole_open:
			out[hole] = true
	var ways: Array = rules.ways.filter(func(way: Array) -> bool: return not (way[2] in rules.panels or way[2] in rules.holes) or out.has(way[2]))
	var barred := {}
	var aim := dice.randi_range(rules.barred[0], rules.barred[1])
	for tries in 20: # an order of doors can get stuck too early; then another one
		barred = {}
		for door: String in _shuffled(rules.inner, dice):
			if barred.size() >= aim:
				break
			barred[door] = "boarded" if dice.randf() < 0.5 else "locked"
			if not _is_fine(rules, ways, barred):
				barred.erase(door)
		if barred.size() >= rules.barred[0]:
			break
	for door: String in _shuffled(rules.outer, dice).slice(0, dice.randi_range(0, rules.barred_outside)):
		barred[door] = "boarded" if dice.randf() < 0.5 else "locked"
	var setup := {}
	for room: String in rules.setups:
		setup[room] = dice.randi_range(0, rules.setups[room])
	return {"dice": number, "out": out, "barred": barred, "setup": setup, "truck": dice.randf() < 0.5}


static func _shuffled(all: Array, dice: RandomNumberGenerator) -> Array:
	var order := all.duplicate()
	for i in range(order.size() - 1, 0, -1):
		var other := dice.randi_range(0, i)
		var one: Variant = order[i]
		order[i] = order[other]
		order[other] = one
	return order


## Every room keeps its ways, as many as the rules say or as many as it had, and all rooms stay joined.
static func _is_fine(rules: Dictionary, ways: Array, barred: Dictionary) -> bool:
	var left := {}
	var had := {}
	var home := {rules.rooms[0]: true}
	for way: Array in ways:
		for room: String in way.slice(0, 2):
			had[room] = had.get(room, 0) + 1
			if not barred.has(way[2]):
				left[room] = left.get(room, 0) + 1
	for room: String in rules.rooms:
		if left.get(room, 0) < mini(rules.ways_kept, had.get(room, 0)):
			return false
	var more := true
	while more:
		more = false
		for way: Array in ways:
			if not barred.has(way[2]) and home.has(way[0]) != home.has(way[1]):
				home[way[0]] = true
				home[way[1]] = true
				more = true
	return home.size() == rules.rooms.size()


## Takes away what this round doesn't have and moves the furniture. The map must not be in the tree yet, or only its root.
static func apply(map: Node, version: Dictionary) -> void:
	for node: Variant in map.find_children("*", "Node3D", true, false):
		if not is_instance_valid(node): # went with what it was part of
			continue
		if node.has_meta("gone") and _is_gone(node.get_meta("gone"), version):
			node.get_parent().remove_child(node)
			node.free()
		elif node.has_meta("spots"): # [[where, turned], ...], the first is where it stands
			var spots: Dictionary = node.get_meta("spots")
			var spot: Array = spots.get(version.setup.get(node.get_meta("room"), 0), [])
			if spot:
				node.position = spot[0]
				node.rotation.y = spot[1]
		elif node.has_meta("lock") and version.barred.has(node.get_meta("lock")):
			_hold_shut(node)


static func _is_gone(when: Dictionary, version: Dictionary) -> bool:
	if when.has("out"):
		return version.out.has(when.out)
	if when.has("unless"):
		return version.barred.get(when.unless, "") != when.how
	return when.has("truck") and not version.truck


## A door that is locked or boarded up no longer turns; it is a piece of wall that looks like a door.
static func _hold_shut(door: BreakablePanel) -> void:
	var hinge := door.hinge
	door.hinge = 0
	door.start_angle = 0
	var tall := door.rows * float(Kit.PIECE[door.panel_material])
	var wide := door.columns * float(Kit.PIECE[door.panel_material])
	if door.panel_material == Kit.GLASS: # its wood, which Doors gives to those that turn
		var frame := MeshInstance3D.new()
		frame.name = "Frame"
		frame.mesh = Kit.glass_door_frame()
		frame.material_override = load("res://art/materials/white_paint.tres").duplicate()
		frame.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		door.add_child(frame)
	for front: bool in [true, false]:
		var handle := Furniture.make("door_handle")
		handle.position = Vector3(wide - Doors.HANDLE_FROM_EDGE if hinge == 1 else Doors.HANDLE_FROM_EDGE, minf(Doors.HANDLE_HEIGHT, tall / 2), 0.0 if front else -door.thickness)
		handle.rotation.y = 0.0 if front else PI
		door.add_child(handle)
