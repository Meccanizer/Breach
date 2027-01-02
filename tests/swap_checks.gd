extends SceneTree
## godot --headless --path game --script ../tests/swap_checks.gd
## A gun that leaves takes its spare magazines with it, and a picked up one takes the place of the one of its kind:
## primary or sidearm.

var failed := 0
var game
var scene


func _initialize() -> void:
	create_timer(60.0).timeout.connect(quit.bind(1))
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	if not ok:
		failed += 1
		push_error(what)


func steps(count := 4) -> void:
	for i in count:
		await physics_frame


## Lays a thing at my feet and takes it.
func take(item: String, rounds := -1) -> void:
	game.want(scene.loot.drop(item, rounds, scene.player.global_position + Vector3.UP * 0.5))
	await steps()


func lying(item: String) -> int:
	var count := 0
	for number: int in scene.loot.numbers():
		count += 1 if scene.loot.item_of(number) == item else 0
	return count


func both(what: String, guns: Array, magazines: Dictionary) -> void:
	for pack in [game.pack, game._packs[1]]:
		var have := {}
		for gun: String in pack.magazines:
			have[gun] = pack.magazines[gun].size()
		var held: Array = pack.guns.duplicate()
		check(held.size() < 2 or not held[0] in Gear.SIDEARMS, "%s: the primary comes first, not %s" % [what, held])
		held.sort()
		guns.sort()
		check(held == guns and have == magazines, "%s: carries %s %s, should %s %s" % [what, held, have, guns, magazines])
	var in_hands: Array = game.rifle.guns.map(func(gun) -> String: return game.gun_name(gun.gun))
	check(in_hands == Array(game.pack.guns), "%s: the number keys go %s, the pack %s" % [what, in_hands, game.pack.guns])


func run() -> void:
	var session := root.get_node("Session")
	session.practice(1)
	while not session.match_node or session.match_node.phase != MatchRules.LOOTING or current_scene.has_node("WarmUp"):
		await process_frame
	game = session.match_node
	scene = game.get_parent()
	scene.player.use_keyboard = false
	await steps(10)

	await take("vest_heavy") # room for the magazines
	await take("rifle")
	await take("ammo_rifle")
	await take("ammo_rifle", 12)
	await take("pistol")
	await take("ammo_pistol")
	both("filled", ["rifle", "pistol"], {"rifle": 2, "pistol": 1})

	var before := [lying("rifle"), lying("ammo_rifle")]
	check(game.lay_down("rifle"), "the rifle can be dropped")
	await steps()
	both("dropped the rifle", ["pistol"], {"pistol": 1})
	check(lying("rifle") == before[0] + 1 and lying("ammo_rifle") == before[1] + 2, "it lies there with both magazines")
	check(game.rifle.spares(Gear.stats_of("rifle")).is_empty(), "the gun in my hands forgot them too")

	await take("sniper")
	await take("ammo_sniper")
	both("a primary beside the sidearm", ["sniper", "pistol"], {"sniper": 1, "pistol": 1})
	game.rifle.switch_to(game.rifle.guns.find(Gear.stats_of("pistol")))
	await steps(90)
	before = [lying("sniper"), lying("ammo_sniper")]
	await take("carbine")
	both("a primary for a primary, whatever is in hand", ["carbine", "pistol"], {"pistol": 1})
	check(lying("sniper") == before[0] + 1 and lying("ammo_sniper") == before[1] + 1, "the old primary lies there with its magazine")
	check(game.rifle.stats == Gear.stats_of("pistol"), "the sidearm stays in hand")

	game.rifle.switch_to(game.rifle.guns.find(Gear.stats_of("carbine")))
	await steps(90)
	before = [lying("pistol"), lying("ammo_pistol")]
	await take("glock")
	both("a sidearm for a sidearm", ["carbine", "glock"], {})
	check(lying("pistol") == before[0] + 1 and lying("ammo_pistol") == before[1] + 1, "the old sidearm lies there with its magazine")

	await steps(90)
	await take("shotgun")
	await steps(90)
	both("swapping the gun in hand", ["shotgun", "glock"], {})
	check(game.rifle.stats == Gear.stats_of("shotgun"), "the new one is in hand instead")

	game.lay_down("shotgun")
	await steps()
	await take("deagle")
	both("one sidearm only, even with the other place empty", ["deagle"], {})
	await take("rifle")
	both("a primary taken after the sidearm", ["rifle", "deagle"], {})
	print("Swap checks: failed %d" % failed)
	quit(mini(failed, 1))
