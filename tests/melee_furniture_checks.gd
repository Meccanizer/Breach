extends SceneTree
## Windows Godot: --headless --path game --script ../tests/melee_furniture_checks.gd
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func frames(count: int) -> void:
	for i in count:
		await physics_frame

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func run() -> void:
	for kind: String in ["chair", "bookshelf", "wardrobe"]:
		for butt: bool in [false, true]:
			await tip(kind, butt)
	print("Melee furniture checks: ", failures, " failures")
	quit(int(failures > 0))

func tip(kind: String, butt: bool) -> void:
	var world := GameWorld.new()
	var props = load("res://scripts/props.gd").new()
	var furniture = load("res://scripts/furniture.gd")
	props.world = world
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	floor_shape.shape = BoxShape3D.new()
	floor_shape.shape.size = Vector3(20, 0.2, 20)
	floor_shape.position.y = -0.1
	floor_body.add_child(floor_shape)
	world.add_child(floor_body)
	var thing := furniture.make(kind) as RigidBody3D
	world.add_child(thing)
	world.add_child(props)
	root.add_child(world)
	await frames(30)
	var struck: CollisionShape3D
	for shapes: Array in props.state_of(thing).shapes.values():
		for shape: CollisionShape3D in shapes:
			if struck == null or props._volume_of(shape) > props._volume_of(struck):
				struck = shape
	# Center-height hits used to produce mostly sliding, especially with fists.
	for swing in 2:
		if not is_instance_valid(thing) or not is_instance_valid(struck) or thing.global_basis.y.dot(Vector3.UP) < 0.5:
			break
		var target := struck.global_position
		var eye := target + Vector3(0, 0, furniture.shape_size(struck).z * 0.5 + 0.6)
		var hit := world.blow(eye, Vector3.FORWARD, butt, 0)
		check(not hit.is_empty(), "%s swing connects" % kind)
		await frames(36)
		if is_instance_valid(thing):
			print(kind, " butt=", butt, " swing=", swing, " upright=", thing.global_basis.y.dot(Vector3.UP), " spin=", thing.angular_velocity)
	check(not is_instance_valid(thing) or not is_instance_valid(struck) or thing.global_basis.y.dot(Vector3.UP) < 0.5,
		"%s tips within two %s swings" % [kind, "butt" if butt else "fist"])
	world.queue_free()
	await frames(3)
