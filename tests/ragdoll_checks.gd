extends SceneTree
## godot --headless --fixed-fps 60 --path game --script ../tests/ragdoll_checks.gd

const FLOOR_Y := 2.0
const WAY := Vector3.RIGHT
var failed := false


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)


func bone_position(one: Node3D, bone: String) -> Vector3:
	var rig: Skeleton3D = one.body.skeleton
	return rig.global_transform * rig.get_bone_global_pose(rig.find_bone(bone)).origin


func run() -> void:
	var world := GameWorld.new()
	root.add_child(world)
	# A raised floor catches bodies that ignore map geometry or assume ground level.
	var platform := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40, 1, 40)
	shape.shape = box
	platform.position.y = FLOOR_Y - box.size.y / 2
	platform.add_child(shape)
	world.add_child(platform)
	var targets := {}
	for gun: int in [0, 4, 5]:
		var one = load("res://scripts/avatar.gd").new()
		one.number = targets.size() + 1
		one.team = targets.size() % 2
		one.is_host_side = true
		one.world = world
		world.add_child(one)
		one.take_state({"pos": Vector3(0, FLOOR_Y, targets.size() * 5), "yaw": 0.4,
			"pitch": 0.0, "velocity": Vector3.ZERO, "height": one.STAND,
			"in_air": false, "gun": -1, "torch": false}, 0.0)
		targets[gun] = one
	await physics_frame
	await physics_frame
	for gun: int in targets:
		var one = targets[gun]
		var at := bone_position(one, "Chest")
		var from := at - WAY
		check(world.blow(from, WAY, false, 0).get("body") == one.number, "Missing live hitbox")
		one.die(WAY, 1, gun, at)
		check(one.is_dead and one.collision_layer == 0 and one.collision_mask == 0, "Dead character still collides")
		check(world.blow(from, WAY, false, 0).is_empty(), "Dead character still takes hits")
		check(one.body.find_children("*", "Joint3D", true, false).size() >= 6, "Missing ragdoll joints")
	await physics_frame
	await physics_frame
	# Measure the whole unarmed body's momentum in the direction of the shot.
	var momentum := {}
	for gun: int in targets:
		var one = targets[gun]
		var push := 0.0
		for part: RigidBody3D in one.body.find_children("*", "RigidBody3D", true, false):
			push += part.mass * part.linear_velocity.dot(WAY)
		momentum[gun] = push
	check(momentum[0] > 0 and minf(momentum[4], momentum[5]) > 2 * momentum[0],
		"Expected sniper and shotgun to push much harder than pistol, got %s" % [momentum])
	for frame in 180:
		await physics_frame
	for gun: int in targets:
		var one = targets[gun]
		for bone: String in ["Head", "Chest", "Hips"]:
			var pos := bone_position(one, bone)
			check(pos.is_finite() and pos.y >= FLOOR_Y - 0.05 and pos.y < FLOOR_Y + 0.6,
				"Gun %d left %s off the floor at %s" % [gun, bone, pos])
	world.queue_free()
	await process_frame
	await process_frame
	print("Ragdoll checks ", "failed" if failed else "passed")
	quit(int(failed))
