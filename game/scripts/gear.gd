class_name Gear
## Everything a player can carry, which role brings what, and how much one person can hold. Only data: loot.gd puts the
## things into the house, the round hands them out.

const MOST_GUNS := 2
const MOST_KINDS := 2 ## of items, any number of each

const HANDS := ["", "strip", "charge", "detonator", "smoke"]
const HANDS_BITS := 7 << 4 ## where that stands in the flags of a player's state
const GUNS: Array[String] = ["pistol", "smg", "rifle", "sniper", "shotgun", "carbine"]
const ITEMS := {
	"pistol": {"title": "Pistol", "stats": "res://data/pistol.tres", "magazine": 15},
	"smg": {"title": "SMG", "stats": "res://data/smg.tres", "magazine": 25},
	"rifle": {"title": "AKM", "stats": "res://data/rifle.tres", "magazine": 30},
	"sniper": {"title": "Sniper rifle", "stats": "res://data/sniper.tres", "magazine": 5},
	"shotgun": {"title": "Shotgun", "stats": "res://data/shotgun.tres", "magazine": 6},
	"carbine": {"title": "M4A1", "stats": "res://data/m4a1.tres", "magazine": 30},
	"ammo_pistol": {"title": "Magazine, pistol", "gun": "pistol"},
	"ammo_smg": {"title": "Magazine, SMG", "gun": "smg"},
	"ammo_rifle": {"title": "Magazine, AKM", "gun": "rifle"},
	"ammo_sniper": {"title": "Magazine, sniper rifle", "gun": "sniper"},
	"ammo_shotgun": {"title": "Shells", "gun": "shotgun"}, # a carton takes the room of a magazine
	"ammo_carbine": {"title": "Magazine, M4A1", "gun": "carbine"},
	"helmet": {"title": "Helmet"},
	"vest_light": {"title": "Light vest", "vest": 1}, # as Vitals.vest_kind counts
	"vest_heavy": {"title": "Heavy vest", "vest": 2},
	"medkit": {"title": "Medkit"},
	"smoke": {"title": "Smoke grenade"},
	"strip": {"title": "Small charge"},
	"charge": {"title": "Heavy charge"},
	"plank": {"title": "Plank"},
}

## How many spare magazines fit: into the pockets, a light vest, a heavy one.
const POUCHES: Array[int] = [2, 4, 6]
## magazines counts the one in the gun too.
const ROLES := {
	"leader": {"title": "Leader", "gun": "carbine", "magazines": 6, "helmet": true, "vest": 2, "items": {"smoke": 2, "strip": 1}},
	"breacher": {"title": "Breacher", "gun": "shotgun", "magazines": 6, "helmet": true, "vest": 1, "items": {"strip": 5, "charge": 2}},
	"marksman": {"title": "Marksman", "gun": "sniper", "magazines": 6, "helmet": false, "vest": 1, "items": {"smoke": 1}},
	"rifleman": {"title": "Rifleman", "gun": "carbine", "magazines": 6, "helmet": true, "vest": 1, "items": {}},
	"point": {"title": "Point trooper", "gun": "smg", "magazines": 6, "helmet": false, "vest": 1, "items": {}},
}
const FILL_UP: Array[String] = ["leader", "point", "breacher", "rifleman", "marksman"]
const THEN: Array[String] = ["rifleman", "point"] ## over and over


static func in_hand(flags: int) -> String:
	var number := (flags & HANDS_BITS) >> 4
	return HANDS[number] if number < HANDS.size() else ""


static func title_of(item: String) -> String:
	return ITEMS[item].title if ITEMS.has(item) else ""


## The gun this ammunition is for, or "" when it is no ammunition.
static func gun_of(item: String) -> String:
	return ITEMS.get(item, {}).get("gun", "")


static func is_gun(item: String) -> bool:
	return item in GUNS


## Null as long as the gun has no numbers of its own.
static func stats_of(gun: String) -> WeaponStats:
	var path: String = ITEMS.get(gun, {}).get("stats", "")
	return load(path) as WeaponStats if path and ResourceLoader.exists(path) else null


## How many rounds one magazine of it holds.
static func magazine_of(gun: String) -> int:
	var stats := stats_of(gun)
	return stats.magazine if stats else ITEMS.get(gun, {}).get("magazine", 0)


## Changes a gun's magazine for the fullest spare one. spares: rounds in each, fullest first; it is changed. The old one goes
## back among them unless it is empty, then it is thrown away. Returns the rounds now in the gun, the same as before when no
## spare one is better. wanted: takes the one with this many rounds, if there is one, even when it is a worse one.
static func swap(rounds: int, spares: Array, chamber: int, wanted := -1) -> int:
	var stays := mini(rounds, chamber)
	if not wanted in spares and (spares.is_empty() or spares[0] <= rounds - stays):
		return rounds
	var fresh: int = spares.pop_at(maxi(0, spares.find(wanted)))
	if rounds > stays:
		add_to(spares, rounds - stays)
	return fresh + stays


## Puts one loose shell into a gun that has room for so many, from the carton with the fewest. The rounds now in it.
static func load_one(rounds: int, room: int, cartons: Array) -> int:
	if rounds >= room or cartons.is_empty():
		return rounds
	cartons[-1] -= 1
	if cartons[-1] <= 0:
		cartons.pop_back()
	return rounds + 1


static func add_to(spares: Array, rounds: int) -> void:
	var at := 0
	while at < spares.size() and spares[at] >= rounds:
		at += 1
	spares.insert(at, rounds)


## The same seed gives the same roles in the same order on every computer.
static func roles_for(count: int, dice_seed: int) -> Array[String]:
	var dice := RandomNumberGenerator.new()
	dice.seed = dice_seed
	var roles: Array[String] = []
	if count == 1:
		roles.append(ROLES.keys()[dice.randi_range(0, ROLES.size() - 1)])
		return roles
	for i in count:
		roles.append(FILL_UP[i] if i < FILL_UP.size() else THEN[(i - FILL_UP.size()) % THEN.size()])
	for i in range(count - 1, 0, -1): # Array.shuffle would use everybody's own dice
		var other := dice.randi_range(0, i)
		var one := roles[i]
		roles[i] = roles[other]
		roles[other] = one
	return roles


## What one player carries. How worn helmet and vest are is in Vitals, not here.
class Pack:
	var guns: Array[String] = [] ## in the order they were taken
	var rounds := {} ## by gun: how many are in it
	var magazines := {} ## by gun: the rounds in each spare one, fullest first; also for guns one doesn't have yet
	var has_medkit_slot := false ## Attacker rigs can carry first aid alongside two utility types.
	var pouches := 0 ## the best vest one has worn: what is left of it still holds magazines
	var helmet := false
	var vest := 0 ## 0 none, 1 light, 2 heavy
	var items := {} ## how many of each: medkit, smoke, strip, charge, plank


	static func of_role(role: String) -> Pack:
		var pack := Pack.new()
		var about: Dictionary = ROLES[role]
		pack.take(about.gun)
		pack.helmet = about.helmet
		pack.vest = about.vest
		pack.has_medkit_slot = true
		pack.pouches = POUCHES.size() - 1 # Attackers bring a six-mag rig.
		for i in about.magazines - 1:
			pack.take("ammo_" + about.gun)
		pack.items = about.items.duplicate()
		pack.items["medkit"] = 1
		return pack


	func speed_multiplier() -> float:
		var weight := guns.size() * 4 + vest * 3 + count_magazines()
		if helmet:
			weight += 2
		for item: String in items:
			weight += int(items[item]) * (2 if item == "charge" else 1)
		return maxf(0.80, 1.10 - weight * 0.01)


	func is_empty() -> bool:
		return guns.is_empty() and magazines.is_empty() and items.is_empty() and not helmet and vest == 0


	func pickup(item: String) -> String:
		return "ammo_" + item if item in guns else item


	func can_take(item: String) -> bool:
		if not ITEMS.has(item):
			return false
		if Gear.is_gun(item):
			return guns.size() < MOST_GUNS and not item in guns
		if Gear.gun_of(item):
			return count_magazines() < room()
		if item == "helmet":
			return not helmet
		if ITEMS[item].has("vest"):
			return ITEMS[item].vest > vest
		if has_medkit_slot and item == "medkit":
			return true
		var used := items.size() - int(has_medkit_slot and items.has("medkit"))
		return items.has(item) or used < MOST_KINDS


	func count_magazines() -> int:
		var all := 0
		for some: Array in magazines.values():
			all += some.size()
		return all


	## Spare magazines that fit.
	func room() -> int:
		return POUCHES[maxi(vest, pouches)]


	## Why it can't be taken, in words for the player; "" when it can.
	func why_not(item: String) -> String:
		if can_take(item) or not ITEMS.has(item):
			return ""
		if Gear.is_gun(item):
			return "You have this gun already" if item in guns else ""
		if Gear.gun_of(item):
			return "No room for more " + ("shells" if item == "ammo_shotgun" else "magazines")
		if item == "helmet":
			return "You wear a helmet already"
		return "Your vest is as good" if ITEMS[item].has("vest") else "No room for another kind of item"


	## Changes the magazine of a gun for the best spare one, or for the one with this many rounds; a gun with loose shells
	## gets one more. The rounds now in it.
	func reload(gun: String, wanted := -1) -> int:
		var stats := Gear.stats_of(gun)
		var spares: Array = magazines.get(gun, [])
		rounds[gun] = Gear.load_one(rounds[gun], stats.magazine, spares) if stats and stats.loose else Gear.swap(rounds[gun], spares, stats.chamber if stats else 1, wanted)
		if spares.is_empty():
			magazines.erase(gun)
		return rounds[gun]


	## Takes out a magazine with this many rounds, or anything else. False when there is none.
	func lay_down(item: String, loaded := -1) -> bool:
		var gun := Gear.gun_of(item)
		if gun == "":
			return spend(item)
		if not loaded in magazines.get(gun, []):
			return false
		magazines[gun].erase(loaded)
		if magazines[gun].is_empty():
			magazines.erase(gun)
		return true


	## rounds: how many are in a gun or a magazine; left out, its magazine is full. False when there is no room for it.
	func take(item: String, loaded := -1) -> bool:
		if not can_take(item):
			return false
		if Gear.is_gun(item):
			guns.append(item)
			rounds[item] = loaded if loaded >= 0 else Gear.magazine_of(item)
		elif Gear.gun_of(item):
			var gun := Gear.gun_of(item)
			if not magazines.has(gun):
				magazines[gun] = []
			Gear.add_to(magazines[gun], loaded if loaded >= 0 else Gear.magazine_of(gun))
		elif item == "helmet":
			helmet = true
		elif ITEMS[item].has("vest"):
			vest = ITEMS[item].vest
			pouches = maxi(pouches, vest)
		else:
			items[item] = items.get(item, 0) + 1
		return true


	## One of these is used up or laid down, for magazines see lay_down. False when there was none.
	func spend(item: String) -> bool:
		if Gear.is_gun(item):
			if not item in guns:
				return false
			guns.erase(item)
			rounds.erase(item)
			return true
		if item == "helmet":
			var had := helmet
			helmet = false
			return had
		if ITEMS.get(item, {}).has("vest"):
			if vest != ITEMS[item].vest:
				return false
			vest = 0
			return true
		if items.get(item, 0) <= 0:
			return false
		items[item] -= 1
		if items[item] == 0:
			items.erase(item)
		return true


	## Everything one by one as [item, rounds], for Loot.drop. rounds is -1 for all but guns and magazines.
	func contents() -> Array[Array]:
		var all: Array[Array] = []
		for gun in guns:
			all.append([gun, rounds[gun]])
		for gun: String in magazines:
			for left: int in magazines[gun]:
				all.append(["ammo_" + gun, left])
		if helmet:
			all.append(["helmet", -1])
		if vest > 0:
			all.append(["vest_light" if vest == 1 else "vest_heavy", -1])
		for item: String in items:
			for i in items[item]:
				all.append([item, -1])
		return all


	## Visual types only. One bit per item, plus three bits per magazine count.
	## A change in rounds within a magazine never needs to cross the wire.
	func appearance() -> int:
		var bits := 0
		var names := ITEMS.keys()
		for i in names.size():
			var item: String = names[i]
			if item in guns or items.get(item, 0) > 0 or item == "helmet" and helmet or vest and ITEMS[item].get("vest") == vest:
				bits |= 1 << i
		for i in GUNS.size():
			bits |= mini(7, magazines.get(GUNS[i], []).size()) << (ITEMS.size() + i * 3)
		return bits


	## Plain values, for sending.
	func to_data() -> Dictionary:
		return {"guns": Array(guns), "rounds": rounds.duplicate(), "magazines": magazines.duplicate(true), "helmet": helmet, "vest": vest, "pouches": pouches, "has_medkit_slot": has_medkit_slot, "items": items.duplicate()}


	## Leaves out whatever makes no sense.
	static func from_data(data: Variant) -> Pack:
		var pack := Pack.new()
		if not data is Dictionary:
			return pack
		var loaded := _counts(data.get("rounds"))
		if data.get("guns") is Array:
			for gun: Variant in data.guns:
				if gun is String and Gear.is_gun(gun):
					pack.take(gun, loaded.get(gun, 0))
		var spare: Variant = data.get("magazines")
		if spare is Dictionary:
			for gun: Variant in spare:
				if gun is String and Gear.is_gun(gun) and spare[gun] is Array and spare[gun].all(func(left: Variant) -> bool: return left is int and left > 0):
					pack.magazines[gun] = spare[gun].duplicate()
		pack.pouches = clampi(data.pouches, 0, 2) if data.get("pouches") is int else 0
		pack.has_medkit_slot = data.get("has_medkit_slot", false) == true
		pack.items = _counts(data.get("items"))
		pack.helmet = data.get("helmet") is bool and data.helmet
		pack.vest = clampi(data.vest, 0, 2) if data.get("vest") is int else 0
		return pack


	static func _counts(list: Variant) -> Dictionary:
		var found := {}
		if list is Dictionary:
			for item: Variant in list:
				if item is String and ITEMS.has(item) and list[item] is int and list[item] >= 0:
					found[item] = list[item]
		return found
