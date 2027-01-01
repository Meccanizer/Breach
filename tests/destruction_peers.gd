extends SceneTree
## Run Windows Godot twice with -- host <invite-file> and -- guest <invite-file>.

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
	check(state == received[label], "different host and guest state")
	print(label, " ", state)


func run() -> void:
	var args := OS.get_cmdline_user_args()
	host = args[0] == "host"
	create_timer(45).timeout.connect(func() -> void:
		push_error("Timeout during " + stage)
		quit(1))
	session = root.get_node("Session")
	session.only_here = true
	session.first_port = 32567
	session.round_begins.connect(func(round_info: Dictionary) -> void: round_info.dice = 782)
	if host:
		check(session.host(), "host started")
		var invite := FileAccess.open(args[1], FileAccess.WRITE)
		invite.store_string(session.code)
		invite.close()
		while session.players.size() != 2 or session.players.values()[1].has("here"):
			await process_frame
		session.begin_round(false, true)
	else:
		check(session.join(FileAccess.get_file_as_string(args[1])), "guest joined")

	for number in [1, 2]:
		stage = "round %d setup" % number
		while not session.match_node or session.round.number != number or session.match_node.phase < MatchRules.COUNTDOWN:
			await process_frame
		game = session.match_node
		game.get_parent().player.use_keyboard = false
		game.hears[&"compare"] = func(_id: int, args: Array) -> void: received[args[0]] = args[1]
		while game.phase < MatchRules.LOOTING:
			await physics_frame
		var world: GameWorld = game.world
		var frame: MeshInstance3D = world.get_node("GroundWalls/HallStudyFrame")
		var leaf: BreakablePanel = world.get_node("GroundWalls/HallStudyDoor")
		check(leaf.hole_area() == 0, "fresh door")
		var jamb := frame.find_children("*", "CollisionShape3D", true, false)[0] as CollisionShape3D
		var body := jamb.get_parent() as StaticBody3D
		var rid := body.get_rid()
		var from := jamb.global_position + frame.global_basis.z * 0.06
		var ray := PhysicsRayQueryParameters3D.create(from, jamb.global_position)
		var space := world.get_world_3d().direct_space_state
		check(space.intersect_ray(ray).get("rid") == rid, "fresh frame collision")
		await compare("fresh %d" % number, [world.panel_number(leaf), leaf.hole_area(), leaf.mesh.get_surface_count()])
		await physics_frame
		if number == 2:
			break
		if host:
			for shot in 5:
				world.fire(2, from, -frame.global_basis.z, 0, 701 + shot)
		stage = "frame destruction"
		for i in 90:
			if not is_instance_valid(frame):
				break
			await physics_frame
		await physics_frame
		check(not is_instance_valid(frame), "host frame destruction was applied")
		check(leaf.hole_area() == Kit.solid_area(leaf), "unsupported door removed")
		check(space.intersect_ray(ray).get("rid") != rid, "frame collision removed")
		await compare("broken frame", [is_instance_valid(frame), leaf.hole_area(), leaf.mesh.get_surface_count()])
		if host:
			session.next_round()

	print(args[0], " frame destruction and round reset ", "passed" if failures == 0 else "failed")
	for i in 10:
		await physics_frame
	session.changes_scene = false
	session.leave()
	quit(int(failures > 0))
