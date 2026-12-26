extends RefCounted
## What differs in the break-in house from round to round: which doors are locked or boarded up, how the furniture
## stands, whether the truck is there. One number decides it all, so every computer builds the same house. The rules are in docs/maps/break_in.json, "versions".


## What a number makes of the house: {dice, barred: {door: "locked" or "boarded"}, setup: {room: number}, truck}.
static func pick(rules: Dictionary, number: int) -> Dictionary:
	var dice := RandomNumberGenerator.new()
	dice.seed = number
	var barred := {}
	var aim := dice.randi_range(rules.barred[0], rules.barred[1])
	for tries in 20: # an order of doors can get stuck too early; then another one
		barred = {}
		for door: String in _shuffled(rules.inner, dice):
			if barred.size() >= aim:
				break
			barred[door] = "boarded" if dice.randf() < 0.5 else "locked"
			if not _is_fine(rules, rules.ways, barred):
				barred.erase(door)
		if barred.size() >= rules.barred[0]:
			break
	for door: String in _shuffled(rules.outer, dice).slice(0, dice.randi_range(0, rules.barred_outside)):
		barred[door] = "boarded" if dice.randf() < 0.5 else "locked"
	var setup := {}
	for room: String in rules.setups:
		setup[room] = dice.randi_range(0, rules.setups[room])
	return {"dice": number, "barred": barred, "setup": setup, "truck": dice.randf() < 0.5}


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


## What is in front of it, or on it, keeps it shut: Doors sees to that. Here it is only closed.
static func _hold_shut(door: BreakablePanel) -> void:
	door.start_angle = 0
