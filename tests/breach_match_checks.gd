extends SceneTree
## Two Godot processes. Run tests/breach_match_checks.sh from the project root.
## Only the invite goes through a file. State comparisons use reliable Session messages.

var host: bool
var session
var play
var game
var received := {}
var failed := 0
var stage := "join"
var explosions := []
var stopped := {}


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		push_error(stage + " " + message)
		failed += 1


func frames(count: int) -> void:
	for i in count:
		await physics_frame


func compare(label: String, state: Array) -> void:
	stage = label
	session.tell(0, &"compare", [label, state])
	while not received.has(label):
		await process_frame
	check(state == received[label], "peer mismatch %s vs %s" % [state, received[label]])
	print("Compared ", label, " ", state)


func move(feet: Vector3) -> void:
	play.player.velocity = Vector3.ZERO
	play.player.global_position = feet
	await frames(12) # grounded, and the host has the guest's new pose


func center(panel: BreakablePanel) -> Vector3:
	return panel.to_global(Vector3(panel.columns, panel.rows, 0) * (0.5 * Kit.PIECE[panel.panel_material]))


func plant(panel: BreakablePanel, item: String, below: bool) -> void:
	stage = "plant " + item + " " + str(panel.name)
	var drop := 3.2 if panel.position.y < 1 else 3.55
	await move(center(panel) + Vector3.UP * (0.02 - (drop if below else 0.0)))
	var player = play.player
	check(player.is_on_floor(), "missing support")
	player.look(0, (1.55 if below else -1.55) - player.tilt())
	var hit: Dictionary = play._wall_ahead()
	check(hit.get("collider") == panel, "charge placement ray")
	if hit:
		check(hit.normal.y * (-1 if below else 1) > 0.99, "wrong face")
	if play.charge_hands.item != item:
		play.hold_charge(item)
	var before: int = game.charges()
	play.place_charge()
	await frames(28)
	check(game.charges() == before + 1, "host did not accept charge")


func verify_holes(which: String, slabs: Array) -> void:
	stage = which
	var state := []
	for slab: BreakablePanel in slabs:
		var top := center(slab) + Vector3.UP * 0.3
		var bottom := center(slab) + Vector3.DOWN * 0.5
		var ray := PhysicsRayQueryParameters3D.create(top, bottom, 1)
		check(slab.hole_area() > 0, "slab did not open")
		check(game.world.is_clear(top, bottom) and game.world.is_clear(bottom, top), "native path")
		check(game.world.get_world_3d().direct_space_state.intersect_ray(ray).is_empty(), "invisible collision")
		var down: int = game.world.fire(0, top, Vector3.DOWN)
		var up: int = game.world.fire(0, bottom, Vector3.UP)
		await frames(4)
		check(stopped.has(down) and stopped[down].y < bottom.y, "downward bullet blocked")
		check(stopped.has(up) and stopped[up].y > top.y, "upward bullet blocked")
		state.append([slab.hole_area(), hash(slab.mesh.get_faces())])
	await compare(which, state + [game.charges(), explosions.duplicate()])


func run() -> void:
	var args := OS.get_cmdline_user_args()
	host = args[0] == "host"
	create_timer(55).timeout.connect(func() -> void:
		push_error("Timeout during " + stage)
		quit(1))
	session = root.get_node("Session")
	session.only_here = true
	session.first_port = 32565
	session.round_begins.connect(func(round_info: Dictionary) -> void:
		# Same house and attacker loadout every run.
		round_info.dice = 782
		while Gear.roles_for(1, round_info.dice)[0] != "breacher":
			round_info.dice += 1)
	if host:
		if not session.host():
			quit(1)
			return
		var file := FileAccess.open(args[1], FileAccess.WRITE)
		file.store_string(session.code)
		file.close()
		while session.players.size() != 2 or session.players.values()[1].has("here"):
			await process_frame
		session.begin_round(false, true) # guest breacher, host defender
	else:
		check(session.join(FileAccess.get_file_as_string(args[1])), "loopback guest")
	for round_number in [1, 2]:
		stage = "new round " + str(round_number)
		while not session.match_node or session.round.number != round_number or session.match_node.phase < MatchRules.COUNTDOWN:
			await process_frame
		game = session.match_node
		play = game.get_parent()
		play.player.use_keyboard = false
		game.hears[&"compare"] = func(_id: int, args: Array) -> void: received[args[0]] = args[1]
		game.world.bullet_ended.connect(func(id: int, pos: Vector3) -> void: stopped[id] = pos)
		game.world.exploded.connect(func(_panel, at, _normal, heavy) -> void: explosions.append([at.snapped(Vector3.ONE * 0.001), heavy]))
		var cellar: BreakablePanel = game.world.get_node("Floors/DiningBay")
		var upstairs: BreakablePanel = game.world.get_node("Floors/GuestBay")
		var panes: Array = play.get_node("Windows").all()
		var overlay: MeshInstance3D = play.get_node("Windows/PreparationStripes")
		var pane: BreakablePanel = panes[0].pane
		var vertices: PackedVector3Array = overlay.mesh.get_faces()
		check(vertices.size() == panes.size() * 6, "two triangles per window")
		for one in panes:
			var bounds := AABB()
			for i in 6:
				var corner: Vector3 = one.pane.to_local(overlay.to_global(vertices[one.number * 6 + i]))
				bounds = AABB(corner, Vector3.ZERO) if i == 0 else bounds.expand(corner)
			check(bounds.position.length() < 0.01 and bounds.size.distance_to(Vector3(one.size.x, one.size.y, 0)) < 0.001, "full pane coverage")
		check(overlay.visible and panes.all(func(o): return o.pane.hole_area() == 0), "fresh, covered glass")
		check(game.charges() == 0 and cellar.hole_area() == 0 and upstairs.hole_area() == 0, "fresh floors")
		while game.phase < MatchRules.LOOTING:
			await physics_frame
		await frames(3)
		await compare("prep%d" % round_number, [panes.size(), overlay.visible, game.charges(), pane.hole_area(), cellar.hole_area()])
		if round_number == 2:
			break
		var safe: Vector3 = play.player.global_position
		if host:
			var spot := pane.to_global(Vector3(panes[0].size.x * 0.24, panes[0].size.y * 0.36, 0))
			var eye := spot + pane.global_basis.z * 0.9
			await move(eye - Vector3.UP * eye.y)
			game.strike(eye, -pane.global_basis.z, false)
		else:
			await plant(cellar, "strip", false)
			await plant(upstairs, "strip", true)
			await plant(cellar, "charge", true)
			await plant(upstairs, "charge", false)
			game.set_off("strip")
		await move(safe)
		await compare("ready", [game.phase])
		await frames(6)
		check(game.charges() == 4 and explosions.is_empty(), "pre-plants persist")
		check(overlay.visible and pane.hole_area() == Kit.solid_area(pane), "covered broken pane")
		await compare("planted", [game.charges(), pane.hole_area(), overlay.visible])
		if host:
			game._lead(game.time_left + 0.05)
		while game.phase == MatchRules.LOOTING:
			await physics_frame
		await frames(4)
		check(not overlay.visible and not play.barriers.is_up, "Fight removes overlay and barrier")
		check(pane.mesh.get_surface_count() == 0 and panes[1].pane.hole_area() == 0, "Fight glass")
		await compare("fight", [game.charges(), pane.hole_area(), panes[1].pane.hole_area()])
		for item in ["strip", "charge"]:
			var count := 2 if item == "strip" else 4
			if not host:
				game.set_off(item)
			stage = "detonate " + item
			while explosions.size() < count:
				await physics_frame
			await frames(5)
			await verify_holes(item, [cellar, upstairs])
		check(game.charges() == 0, "spent charges cleared")
		# Test the actual player controller. Each peer uses a different opening first.
		for i in 2:
			var down := host == (i == 0)
			var target := cellar if down else upstairs
			await move(center(target) + Vector3.UP * 0.03)
			await frames(50)
			var y: float = play.player.global_position.y
			check(play.player.is_on_floor() and absf(y - (-3.2 if down else 0.0)) < 0.08, "fall through %s ended at %f" % [target.name, y])
			print("Landed below ", target.name, " at ", y)
			await move(safe)
			await compare("drop%d" % i, [game.charges()])
		if host:
			session.next_round()
	print(args[0], " destruction checks ", "failed" if failed else "passed")
	await frames(10 if host else 5)
	session.changes_scene = false
	session.leave()
	play.queue_free()
	await frames(3)
	quit(int(failed > 0))
