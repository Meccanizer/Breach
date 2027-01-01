extends SceneTree
## Shots and blasts at the dead, and where blood flies and lands.
## godot --headless --fixed-fps 60 --path game --script ../tests/corpse_checks.gd
const FLOOR_Y := 2.0
const WAY := Vector3.RIGHT
var failed := false
var world: GameWorld
var gore
var particles
var made := 0


func _initialize() -> void:
	create_timer(80.0).timeout.connect(quit.bind(1)) # never hang on an error
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)


func add_block(size: Vector3, at: Vector3) -> StaticBody3D:
	var block := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	block.add_child(shape)
	block.position = at
	world.add_child(block)
	block.set_meta("box", world.add_box(AABB(at - size / 2, size)))
	return block


func drop_block(block: StaticBody3D) -> void:
	world.remove_box(block.get_meta("box"))
	block.queue_free()


func stand(z: float):
	var one = load("res://scripts/avatar.gd").new()
	made += 1
	one.number = made
	one.team = made % 2
	one.world = world
	world.add_child(one)
	one.take_state({"pos": Vector3(0, FLOOR_Y, z), "yaw": 0.4, "pitch": 0.0, "velocity": Vector3.ZERO, "height": one.STAND,
		"in_air": false, "gun": -1, "torch": false}, 0.0)
	return one


func corpse(z: float):
	var one = stand(z)
	await physics_frame
	await physics_frame
	one.die(WAY, 1, 0, one.body.middle())
	for frame in 240:
		await physics_frame
	return one


func part(one, piece: String) -> RigidBody3D:
	return one.body.ragdoll.get_node(piece)


## A bullet from 2 m away, through the world as in a round, from a side where nothing else of the body is in the way. Returns
## how fast the part was at most.
func shoot(one, piece: String, gun: int) -> float:
	var at: Vector3 = part(one, piece).global_position
	var from := Vector3.INF
	for i in 32:
		var out := Vector3(cos(i * 2.4), 0.25 + 0.05 * (i % 16), sin(i * 2.4)).normalized()
		if one.body.ragdoll.meets(at + out * 2, at - out * 0.3).get("piece") == piece:
			from = at + out * 2
			break
	check(from.is_finite(), "No clear way to " + piece)
	gore.note_shot(gun, from)
	world.fire(gun, from, at - from, 0.0, 7, 0)
	var most := 0.0
	for frame in 6:
		await physics_frame
		var body = one.body.ragdoll.get_node_or_null(piece)
		if body:
			most = maxf(most, body.linear_velocity.length())
	return most


func stained(within: AABB) -> float:
	var sum := 0.0
	for place: Dictionary in gore._places:
		if within.has_point(place.at):
			sum += place.wide * place.wide
	return sum


func run() -> void:
	world = GameWorld.new()
	root.add_child(world)
	add_block(Vector3(120, 1, 120), Vector3(0, FLOOR_Y - 0.5, 0))
	particles = load("res://scripts/particles.gd").new()
	particles.world = world
	root.add_child(particles)
	var debris = load("res://scripts/debris.gd").new()
	root.add_child(debris)
	var props = load("res://scripts/props.gd").new()
	props.world = world
	root.add_child(props)
	gore = load("res://scripts/gore.gd").new()
	gore.world = world
	gore.particles = particles
	gore.debris = debris
	gore.props = props
	root.add_child(gore)

	# a pistol pushes, wakes and wounds, and takes an arm off after enough hits
	var one = await corpse(0)
	for piece: RigidBody3D in one.body.ragdoll.find_children("*", "RigidBody3D", false, false):
		piece.sleeping = true
	await physics_frame
	var speed := await shoot(one, "LeftLowerLeg", 0)
	check(speed > 0.3, "A shot does not push a sleeping corpse: %s m/s" % speed)
	check(one.body._mask != null, "A shot corpse has no wound")
	check(not one.body.is_off("LeftKnee"), "One pistol shot took a leg off")
	check(world.blow(one.body.middle() + Vector3.UP, Vector3.DOWN, false, 0).get("body", 0) == 0, "A corpse takes a blow")
	for i in 2:
		if not one.body.is_off("LeftKnee"):
			await shoot(one, "LeftLowerLeg", 0)
	check(one.body.is_off("LeftKnee") and not one.body.is_off("LeftHip"), "Three pistol shots left the lower leg on")
	check(one.body.ragdoll.get_node_or_null("LeftLowerLeg") == null, "The lost leg is still simulated")

	# a heavy gun at once, and the next joint up afterwards
	await shoot(one, "RightLowerArm", 2)
	check(one.body.is_off("RightElbow"), "A rifle left the lower arm on")
	await shoot(one, "RightUpperArm", 4)
	check(one.body.is_off("RightShoulder"), "A sniper rifle left the upper arm on")
	await shoot(one, "Head", 2)
	check(one.body.is_off("Neck"), "A rifle left the head on")
	check(not one.body.is_off("LeftElbow"), "An arm that was not shot came off")
	check(part(one, "Torso").global_position.y > FLOOR_Y - 0.05, "The corpse fell through the floor")

	# a wall stops both the bullet and what it would do
	var behind = await corpse(6)
	var roof := add_block(Vector3(6, 0.04, 6), Vector3(0, FLOOR_Y + 0.47, 6))
	await physics_frame
	await shoot(behind, "RightLowerLeg", 4)
	check(not behind.body.is_off("RightKnee") and behind.body._mask == null, "A shot went through a wall into a corpse")
	gore._on_exploded(null, behind.body.middle() + Vector3.UP * 2, Vector3.UP, true)
	drop_block(roof)
	await shoot(behind, "RightLowerLeg", 4)
	check(behind.body.is_off("RightKnee"), "The same shot without the wall left the leg on")

	# blasts
	var near = await corpse(12)
	gore._on_exploded(null, near.body.middle() + Vector3(-1.9, 0.4, 0), Vector3.RIGHT, true)
	await physics_frame
	await physics_frame
	var push: Vector3 = part(near, "Torso").linear_velocity
	check(push.x > 1.0, "A blast does not push a corpse away: %s" % push)
	var off: Array = gore.LIMBS.filter(func(cut: String) -> bool: return near.body.is_off(cut))
	check(off.size() >= 2, "A blast took nothing off: %s" % [off])
	gore._on_exploded(null, near.body.middle() + Vector3(-0.3, 0.3, 0), Vector3.RIGHT, true)
	check(near.body.ragdoll.is_gone(), "A charge right beside a corpse left something whole")
	var fresh = stand(18)
	await physics_frame
	fresh.die(WAY, 1, -1, fresh.body.middle())
	gore._on_exploded(null, fresh.body.middle() + Vector3(-1, 0, 0), Vector3.RIGHT, true)
	check(not fresh.body.is_off("LeftElbow"), "The blast that killed somebody struck the corpse too")

	# most of it flies on with the bullet, out of the back of the head
	for frame in 130:
		await physics_frame
	particles._drops.clear()
	particles.blood(Vector3(0, FLOOR_Y + 1.7, 24), WAY, 60.0, false, 0.2)
	var ahead := 0
	var tight := 0
	for drop: Dictionary in particles._drops.values():
		ahead += int(drop.speed.dot(WAY) > 2.0 and drop.start.x > 0.15)
		tight += int(drop.speed.normalized().dot(WAY) > 0.85)
	var all: int = particles._drops.size()
	check(all > 30 and ahead > all * 0.8 and ahead < all and tight > all * 0.75, "Blood does not follow the shot: %d ahead, %d tight of %d" % [ahead, tight, all])
	for frame in 130:
		await physics_frame
	check(particles._drops.is_empty() and stained(AABB(Vector3(-4, FLOOR_Y - 0.1, 20), Vector3(14, 0.2, 8))) > 0.1, "The drops did not land on the floor")

	# the nearer the wall behind, and the heavier the gun, the more lands on it
	var walls := {}
	for about: Array in [[0.5, 2], [3.0, 2], [0.5, 0]]:
		var z := -40.0
		var x := walls.size() * 12.0
		var wall := add_block(Vector3(0.2, 4, 24), Vector3(x + about[0] + 0.1, FLOOR_Y + 2, z))
		await physics_frame
		for i in 6: # side by side, so chance evens out
			gore._bleed(Vector3(x, FLOOR_Y + 1.7, z - 9 + i * 3.6), WAY, 44.0 if about[1] == 2 else 24.0, about[1], 0)
		for frame in 100:
			await physics_frame
		walls[about] = stained(AABB(Vector3(x + about[0] - 0.05, FLOOR_Y + 0.05, z - 12), Vector3(0.1, 4, 24)))
		drop_block(wall)
	var sums: Array = walls.values()
	check(sums[0] > sums[1] * 1.3 and sums[1] > 0.0 and sums[0] > sums[2] * 1.3, "Expected more blood on a near wall and from a heavy gun: %s" % [walls])
	print("Stained m2: ", walls, "; blood ahead %d of %d" % [ahead, all])
	print("Corpse checks ", "failed" if failed else "passed")
	quit(int(failed))
