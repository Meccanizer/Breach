class_name Gear
## Everything a player can carry, which role brings what, and how much one person can hold. Only data: loot.gd puts the
## things into the house, the round hands them out.

const MOST_GUNS := 2
const MOST_KINDS := 2 ## of items, any number of each

const HANDS := ["", "strip", "charge", "detonator", "smoke", "frag", "flash"]
const GRENADES := ["smoke", "frag", "flash"]
const HANDS_BITS := 7 << 4 ## where that stands in the flags of a player's state
const GUNS: Array[String] = ["pistol", "smg", "rifle", "sniper", "shotgun", "carbine", "glock", "deagle", "mp5", "dmr", "lmg", "launcher", "rpk", "bizon", "g36c"]
const SIDEARMS: Array[String] = ["pistol", "glock", "deagle"]
const ITEMS := {
	"pistol": {"title": "M1911", "stats": "res://data/pistol.tres", "magazine": 8},
	"smg": {"title": "UZI", "stats": "res://data/smg.tres", "magazine": 32},
	"rifle": {"title": "AKM", "stats": "res://data/rifle.tres", "magazine": 30},
	"sniper": {"title": "M24", "stats": "res://data/sniper.tres", "magazine": 5},
	"shotgun": {"title": "Remington 870", "stats": "res://data/shotgun.tres", "magazine": 6},
	"carbine": {"title": "M4A1", "stats": "res://data/m4a1.tres", "magazine": 30},
	"glock": {"title": "Glock 20", "stats": "res://data/glock.tres", "magazine": 15},
	"deagle": {"title": "Desert Eagle", "stats": "res://data/deagle.tres", "magazine": 7},
	"mp5": {"title": "MP5", "stats": "res://data/mp5.tres", "magazine": 30},
	"dmr": {"title": "SVD", "stats": "res://data/dmr.tres", "magazine": 10},
	"lmg": {"title": "M249", "stats": "res://data/lmg.tres", "magazine": 100},
	"launcher": {"title": "M79", "stats": "res://data/launcher.tres", "magazine": 1},
	"rpk": {"title": "RPK", "stats": "res://data/rpk.tres", "magazine": 40},
	"bizon": {"title": "PP-19 Bizon", "stats": "res://data/bizon.tres", "magazine": 64},
	"g36c": {"title": "G36C", "stats": "res://data/g36c.tres", "magazine": 30},
	"ammo_pistol": {"title": "Magazine, M1911", "gun": "pistol"},
	"ammo_smg": {"title": "Magazine, UZI", "gun": "smg"},
	"ammo_rifle": {"title": "Magazine, AKM", "gun": "rifle"},
	"ammo_sniper": {"title": "Rounds, M24", "gun": "sniper"},
	"ammo_shotgun": {"title": "Shells", "gun": "shotgun"}, # a carton takes the room of a magazine
	"ammo_carbine": {"title": "Magazine, M4A1", "gun": "carbine"},
	"ammo_glock": {"title": "Magazine, Glock", "gun": "glock"},
	"ammo_deagle": {"title": "Magazine, Desert Eagle", "gun": "deagle"},
	"ammo_mp5": {"title": "Magazine, MP5", "gun": "mp5"},
	"ammo_dmr": {"title": "Magazine, SVD", "gun": "dmr"},
	"ammo_lmg": {"title": "Belt box, M249", "gun": "lmg"},
	"ammo_launcher": {"title": "40 mm grenade", "gun": "launcher"},
	"ammo_rpk": {"title": "Magazine, RPK", "gun": "rpk"},
	"ammo_bizon": {"title": "Magazine, Bizon", "gun": "bizon"},
	"ammo_g36c": {"title": "Magazine, G36C", "gun": "g36c"},
	"helmet": {"title": "Helmet"},
	"vest_light": {"title": "Light vest", "vest": 1}, # as Vitals.vest_kind counts
	"vest_heavy": {"title": "Heavy vest", "vest": 2},
	"medkit": {"title": "Medkit"},
	"smoke": {"title": "Smoke grenade"},
	"strip": {"title": "Small charge"},
	"charge": {"title": "Heavy charge"},
	"frag": {"title": "Frag grenade"},
	"flash": {"title": "Flash grenade"},
}

## How many spare magazines fit: into the pockets, a light vest, a heavy one.
const POUCHES: Array[int] = [2, 4, 6, 12] ## by the vest; the last is the rig attackers come with
## magazines counts the one in the gun too. Every attacker brings a primary, a sidearm, utilities and armor.
const ROLES := {
	"leader": {"title": "Leader", "gun": "carbine", "magazines": 7, "sidearm": "glock", "sidearm_magazines": 3, "helmet": true, "vest": 2, "items": {"smoke": 2, "strip": 1}},
	"breacher": {"title": "Breacher", "gun": "shotgun", "magazines": 7, "sidearm": "glock", "sidearm_magazines": 3, "helmet": true, "vest": 2, "items": {"strip": 5, "charge": 2}},
	"marksman": {"title": "Marksman", "gun": "dmr", "magazines": 7, "sidearm": "glock", "sidearm_magazines": 3, "helmet": false, "vest": 1, "items": {"smoke": 1}},
	"rifleman": {"title": "Rifleman", "gun": "g36c", "magazines": 7, "sidearm": "glock", "sidearm_magazines": 3, "helmet": true, "vest": 1, "items": {"smoke": 1, "frag": 2}},
	"point": {"title": "Point trooper", "gun": "mp5", "magazines": 7, "sidearm": "glock", "sidearm_magazines": 3, "helmet": false, "vest": 1, "items": {"strip": 2, "flash": 2}},
}
## Rare: a round has at most one of these, and most have none.
const SPECIALS := {
	"gunner": {"title": "Machine gunner", "gun": "lmg", "magazines": 3, "sidearm": "deagle", "sidearm_magazines": 4, "helmet": true, "vest": 2, "items": {}},
	"automatic": {"title": "Automatic rifleman", "gun": "rpk", "magazines": 6, "sidearm": "glock", "sidearm_magazines": 3, "helmet": true, "vest": 2, "items": {"smoke": 1}},
	"sharpshooter": {"title": "Sharpshooter", "gun": "sniper", "magazines": 8, "sidearm": "deagle", "sidearm_magazines": 4, "helmet": false, "vest": 1, "items": {"smoke": 1}},
	"grenadier": {"title": "Grenadier", "gun": "launcher", "magazines": 8, "sidearm": "glock", "sidearm_magazines": 4, "helmet": true, "vest": 2, "items": {}},
}
const SPECIAL_CHANCE := 0.3 ## that the attackers have a special, per round
const FILL_UP: Array[String] = ["leader", "point", "breacher", "rifleman", "marksman"]
const THEN: Array[String] = ["rifleman", "point"] ## over and over


## What a role brings, {} for none. Only attackers have roles for now.
static func role_of(role: String) -> Dictionary:
	for roles: Dictionary in [ROLES, SPECIALS]:
		if roles.has(role):
			return roles[role]
	return {}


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
	var regular: Array = ROLES.keys()
	var special: Array = SPECIALS.keys()
	if count == 1:
		var from := special if dice.randf() < SPECIAL_CHANCE else regular
		roles.append(from[dice.randi_range(0, from.size() - 1)])
		return roles
	for i in count:
		roles.append(FILL_UP[i] if i < FILL_UP.size() else THEN[(i - FILL_UP.size()) % THEN.size()])
	if count > 2 and dice.randf() < SPECIAL_CHANCE: # never the leader's place
		roles[dice.randi_range(1, count - 1)] = special[dice.randi_range(0, special.size() - 1)]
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
	var items := {} ## how many of each: medkit, smoke, strip, charge


	static func of_role(role: String) -> Pack:
		var pack := Pack.new()
		var about := Gear.role_of(role)
		pack.helmet = about.helmet
		pack.vest = about.vest
		pack.has_medkit_slot = true
		pack.pouches = POUCHES.size() - 1 # Attackers bring a big rig.
		for slot: Array in [["gun", "magazines"], ["sidearm", "sidearm_magazines"]]:
			var gun: String = about[slot[0]]
			pack.take(gun)
			for i in about[slot[1]] - 1:
				pack.take("ammo_" + gun)
		pack.items = about.items.duplicate()
		pack.items["medkit"] = 1
		return pack


	func speed_multiplier() -> float:
		if guns.size() > MOST_GUNS: # free play, carrying everything to try it out
			return 1.0
		var weight := vest * 3 + mini(count_magazines(), 5) # a deep load of ammunition slows nobody further
		for gun in guns:
			weight += 2 if gun in SIDEARMS else 4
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


	## A gun and every spare magazine for it, as [item, rounds] to drop: they leave together.
	func with_magazines(gun: String) -> Array[Array]:
		var all: Array[Array] = [[gun, rounds[gun]]]
		for left: int in magazines.get(gun, []):
			all.append(["ammo_" + gun, left])
		return all


	## Lets go of a gun and its magazines, and says what that was. Nothing when one doesn't have it.
	func part_with(gun: String) -> Array[Array]:
		if not gun in guns:
			return []
		var all := with_magazines(gun)
		magazines.erase(gun)
		spend(gun)
		return all


	## The gun that goes when this one is picked up: the one in the same place, primary or sidearm, or "" while that is
	## empty. With both places taken by the other kind, or everything carried as in free play, the one in hand.
	func makes_room(item: String, in_hand: String) -> String:
		if not Gear.is_gun(item) or item in guns:
			return ""
		if guns.size() <= MOST_GUNS:
			for gun in guns:
				if (gun in SIDEARMS) == (item in SIDEARMS):
					return gun
		# Never a different one than was named, should the named one be gone by now.
		return in_hand if guns.size() >= MOST_GUNS and in_hand in guns else ""


	## Takes out a magazine with this many rounds, or anything else, a gun with all its magazines. False when there is none.
	func lay_down(item: String, loaded := -1) -> bool:
		if Gear.is_gun(item):
			return not part_with(item).is_empty()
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
			var at := guns.size()
			if not item in SIDEARMS: # the primary stays first, on key 1, however late it was picked up
				while at > 0 and guns[at - 1] in SIDEARMS:
					at -= 1
			guns.insert(at, item)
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
	## Two numbers: which things are worn or carried, and three bits of spare magazines for every gun.
	func appearance() -> PackedInt64Array:
		var bits := 0
		var names := ITEMS.keys()
		for i in names.size():
			var item: String = names[i]
			if item in guns or items.get(item, 0) > 0 or item == "helmet" and helmet or vest and ITEMS[item].get("vest") == vest:
				bits |= 1 << i
		var spare := 0
		for i in GUNS.size():
			spare |= mini(7, magazines.get(GUNS[i], []).size()) << (i * 3)
		return PackedInt64Array([bits, spare])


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
		pack.pouches = clampi(data.pouches, 0, POUCHES.size() - 1) if data.get("pouches") is int else 0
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
