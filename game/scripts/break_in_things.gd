extends RefCounted
## The things in the break-in house that have no model yet: plain blocks put together out of parts, which break, fall over,
## open and hold loot like all other furniture. builders/break_in_things.gd writes what they are made of into this file;
## here Furniture learns it. When one of them gets a model of its own in furniture.json, that one is used after the next build.

const FILE := "res://data/break_in_things.json"


static func make_known() -> void:
	if not ResourceLoader.exists(FILE):
		return
	Furniture.facts("crate") # so that the list is there
	var list: Dictionary = Furniture._known[Furniture.DIR + "furniture.json"]
	var mine: Dictionary = (load(FILE) as JSON).data
	for kind: String in mine:
		if not list.has(kind):
			list[kind] = mine[kind]
