extends SceneTree
## Run Godot twice with -- host <invite-file> and -- guest <invite-file>. The guest fires a grenade at the host: the host
## decides, both see the same explosion and the same holes.

const LAUNCHER := 11
const AT := Vector3(50, 6, 50)
var host := false
var session
var game
var received := {}
var failures := 0
var stage := "join"


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(stage + " " + label)


func compare(label: String, state: Array) -> void:
	stage = label
	while not received.has(label):
		session.tell(0, &"compare", [label, state])
		await create_timer(0.15).timeout
	session.tell(0, &"compare", [label, state])
	check(state == received[label], "different host and guest state: %s %s" % [state, received[label]])
	print(label, " ", state)


func run() -> void:
	var args := OS.get_cmdline_user_args()
	host = args[0] == "host"
	create_timer(70).timeout.connect(func() -> void:
		push_error("Timeout during " + stage)
		quit(1))
	session = root.get_node("Session")
	session.only_here = true
	session.changes_scene = false
	session.first_port = 32667
	if host:
		check(session.host(), "host started")
		var invite := FileAccess.open(args[1], FileAccess.WRITE)
		invite.store_string(session.code)
		invite.close()
		while session.players.size() != 2 or session.players.values()[1].has("here"):
			await process_frame
		session.begin_round()
	else:
		while not FileAccess.file_exists(args[1]) or FileAccess.get_file_as_string(args[1]).is_empty():
			await process_frame
		check(session.join(FileAccess.get_file_as_string(args[1])), "guest joined")
		while not session.round:
			await process_frame
	var play = load("res://scenes/play.tscn").instantiate()
	game = play.get_node("Match")
	game.times = [0.3, 0.3, 60]
	root.add_child(play)
	game.hears[&"compare"] = func(_id: int, about: Array) -> void: received[about[0]] = about[1]
	stage = "fight"
	while game.phase != MatchRules.FIGHT:
		await physics_frame
	play.player.set_physics_process(false)
	play.set_physics_process(false)
	play.player.global_position = AT + Vector3(0, 0, 0.0 if host else -12.0)
	var world: GameWorld = game.world
	var bursts := []
	world.exploded.connect(func(panel, at, _normal, heavy) -> void:
		bursts.append([world.panel_number(panel) if panel else 0, at.snapped(Vector3.ONE * 0.01), heavy, world.grenade_owner()]))
	var hurts := []
	game.was_hurt.connect(func(id: int, lost: float, _zone, _at, _way) -> void: hurts.append([id, snappedf(lost, 0.1)]))
	var guest: int = session.me() if not host else session.multiplayer.get_peers()[0]
	if host:
		game._packs[guest].guns.append(game.gun_name(LAUNCHER))
		game._packs[guest].rounds[game.gun_name(LAUNCHER)] = 9
	await compare("ready", [])
	for i in 40:
		await physics_frame
	# into a wall of the house first, far from everybody
	var house: BreakablePanel
	var panels := world.find_children("*", "BreakablePanel", true, false).filter(func(one) -> bool:
		return one.panel_material == Kit.BRICK and absf(one.global_basis.z.y) < 0.1 and one.get_aabb().size.x > 2.0)
	house = panels[0]
	var spot: Vector3 = house.to_global(Vector3(house.get_aabb().get_center().x, 1.2, 0))
	if not host:
		play.player.global_position = spot + house.global_basis.z * 4.0
		for i in 30:
			await physics_frame
		game._ask(&"shot", [LAUNCHER, spot + house.global_basis.z * 4.0, -house.global_basis.z, 77])
	var left := 240
	while bursts.is_empty() and left > 0:
		left -= 1
		await physics_frame
	check(bursts.size() == 1, "one explosion at the wall")
	for i in 40:
		await physics_frame
	await compare("wall", [bursts.duplicate(), world.find_children("*", "BreakablePanel", true, false).map(func(one) -> float: return snappedf(one.hole_area(), 0.001)).hash()])
	check(bursts and bursts[0][3] == guest, "the shooter is known")
	var struck = world.panel_by_number(bursts[0][0]) if bursts else null # something may stand in front of the wall
	check(struck and struck.hole_area() > 0.5, "a hole: %s" % [[struck.name, struck.panel_material, struck.hole_area()] if struck else []])
	print("struck ", struck.name if struck else "nothing", " material ", struck.panel_material if struck else -1, " hole ", struck.hole_area() if struck else 0.0, ", aimed at ", house.name, " ", spot)
	bursts.clear()
	hurts.clear()
	# and at the host
	if not host:
		play.player.global_position = AT + Vector3(0, 0, -12)
		for i in 30:
			await physics_frame
		game._ask(&"shot", [LAUNCHER, AT + Vector3(0, 1.3, -12), Vector3.BACK, 78])
	left = 240
	while bursts.is_empty() and left > 0:
		left -= 1
		await physics_frame
	for i in 40:
		await physics_frame
	await compare("person", [bursts.duplicate(), hurts.duplicate()])
	check(bursts.size() == 1, "one explosion at the host")
	check(hurts.size() == 2, "hit, then blown up")
	check(game.is_dead(1), "nobody survives that")
	print("Grenade peers ", "failed" if failures else "passed")
	await create_timer(0.5).timeout
	quit(int(failures > 0))
