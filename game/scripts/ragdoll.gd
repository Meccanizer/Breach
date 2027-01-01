extends Node3D
## Local physics for a dead avatar. The host sends the hit once. No simulated
## bones are player hitboxes, pickups, or part of the network state.

const BlastEffects := preload("res://scripts/blast_effects.gd")

## Impulse in N·s, in the core's gun order. A shotgun gets one kick on the
## lethal pellet, even if more pellets cross the body in the same tick.
const IMPULSE := {
	0: 18.0, # pistol
	1: 36.0, # SMG
	2: 78.0, # rifle
	3: 74.0, # carbine
	4: 190.0, # sniper
	5: 215.0, # shotgun
	6: 20.0, # Glock
	7: 60.0, # Deagle
	8: 36.0, # MP5
	9: 130.0, # DMR
	10: 90.0, # LMG
	11: 110.0, # a grenade that did not go off
	12: 88.0, # RPK
	13: 32.0, # Bizon
	14: 70.0, # G36C
}
const MELEE := 44.0

class Part:
	var body: RigidBody3D
	var bone: int
	var offset: Transform3D
	var joint: Joint3D
	var zone: int
	var radius: float
	var half: float ## from the middle to the centre of a cap
	var hurt := 0.0 ## damage it took since it died

var _skeleton: Skeleton3D
var _parts: Dictionary[String, Part] = {}
var _mass := 0.0


func start(rig: Skeleton3D, masses: Dictionary, velocity: Vector3, way: Vector3, zone: int, gun: int, at: Vector3, damage := 60.0) -> void:
	_skeleton = rig
	# Make joints in the current pose, including the avatar's yaw, lean and stance.
	# Parents precede children so each bone can be posed in its parent's frame.
	_add("Pelvis", "Hips", "Spine", masses.Pelvis, 0.14, 2)
	_add("Torso", "Spine", "Neck", masses.Torso, 0.17, 1, "Pelvis", 32.0)
	_add("Head", "Neck", "Head", masses.Head, 0.115, 0, "Torso", 42.0, 0.14)
	for side: String in ["Left", "Right"]:
		_add(side + "UpperArm", side + "UpperArm", side + "LowerArm", masses.UpperArm, 0.065, 3, "Torso", 105.0)
		_add(side + "LowerArm", side + "LowerArm", side + "Hand", masses.LowerArm, 0.055, 3, side + "UpperArm", 0.0, 0.10)
		_add(side + "UpperLeg", side + "UpperLeg", side + "LowerLeg", masses.UpperLeg, 0.092, 4, "Pelvis", 65.0)
		_add(side + "LowerLeg", side + "LowerLeg", side + "Foot", masses.LowerLeg, 0.078, 4, side + "UpperLeg", 0.0, 0.04)

	# Spread most of the momentum across the body. Keep a local push at the
	# wound to turn the struck part, limiting the kick on light limbs.
	var people := get_tree().get_nodes_in_group(&"players") + get_tree().get_nodes_in_group(&"avatars")
	var struck := _parts["Torso"].body
	var nearest := INF
	for part: Part in _parts.values():
		for person: PhysicsBody3D in people:
			part.body.add_collision_exception_with(person)
		part.body.linear_velocity = velocity
		var distance := part.body.global_position.distance_squared_to(at)
		if part.zone == zone and distance < nearest:
			nearest = distance
			struck = part.body
	# Both hands release the weapon instead of staying crossed on the chest.
	var across := _parts["LeftUpperArm"].body.global_position.direction_to(_parts["RightUpperArm"].body.global_position)
	_parts["LeftLowerArm"].body.apply_central_impulse(-across * 2.0)
	_parts["RightLowerArm"].body.apply_central_impulse(across * 2.0)
	var impulse := BlastEffects.velocity(way, damage) * _mass if gun < 0 else way.normalized() * float(IMPULSE.get(gun, MELEE))
	_kick(struck, impulse, at)


func _kick(struck: RigidBody3D, impulse: Vector3, at: Vector3) -> void:
	var local_share := minf(0.40, struck.mass / 16.0)
	for part: Part in _parts.values():
		part.body.sleeping = false
		part.body.apply_central_impulse(impulse * (1.0 - local_share) * part.body.mass / _mass)
	struck.apply_impulse(impulse * local_share, (at - struck.global_position).limit_length(0.10))


func _add(piece: String, first: String, last: String, mass: float, radius: float, zone: int,
		parent := "", swing := 0.0, extra := 0.0) -> void:
	var part := Part.new()
	part.bone = _skeleton.find_bone(first)
	part.zone = zone
	var start_pose := _skeleton.global_transform * _skeleton.get_bone_global_pose(part.bone)
	var end_pose := _skeleton.global_transform * _skeleton.get_bone_global_pose(_skeleton.find_bone(last))
	var length := start_pose.origin.distance_to(end_pose.origin) + extra
	var axis := start_pose.origin.direction_to(end_pose.origin)
	var body := RigidBody3D.new()
	body.name = piece
	body.mass = mass
	body.collision_layer = 0
	body.collision_mask = 1
	body.angular_damp = 3.0
	body.linear_damp = 0.35
	body.continuous_cd = true
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = radius
	capsule.height = maxf(2.0 * radius, length + 0.6 * radius)
	shape.shape = capsule
	part.radius = radius
	part.half = capsule.height / 2.0 - radius
	body.add_child(shape)
	add_child(body)
	body.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, axis)), start_pose.origin + axis * length * 0.5)
	part.body = body
	part.offset = body.global_transform.affine_inverse() * start_pose
	_parts[piece] = part
	_mass += mass
	if parent.is_empty():
		return
	var above := _parts[parent].body
	var frame: Basis
	if swing > 0.0:
		var cone := ConeTwistJoint3D.new()
		cone.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, deg_to_rad(swing))
		cone.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, deg_to_rad(minf(swing, 55.0)))
		frame = Basis(Quaternion(Vector3.RIGHT, axis))
		part.joint = cone
	else:
		# Elbows and knees only bend in one plane. Deduct the bend already
		# present in e.g. a crouch from the available range of motion.
		var upper := above.global_basis.y
		var bend := upper.angle_to(axis)
		var hinge_axis := upper.cross(axis).normalized() if sin(bend) > 0.01 else -start_pose.basis.x.normalized()
		var hinge := HingeJoint3D.new()
		hinge.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
		hinge.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, -bend)
		hinge.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, deg_to_rad(145.0) - bend)
		frame = Basis(Quaternion(Vector3.BACK, hinge_axis))
		part.joint = hinge
	add_child(part.joint)
	part.joint.global_transform = Transform3D(frame, start_pose.origin)
	part.joint.node_a = part.joint.get_path_to(above)
	part.joint.node_b = part.joint.get_path_to(body)


## Gore gives detached pieces to the existing debris simulation.
func remove_piece(piece: String) -> void:
	if not _parts.has(piece):
		return
	var part := _parts[piece]
	if part.joint:
		part.joint.queue_free()
	part.body.queue_free()
	_mass -= part.body.mass
	_parts.erase(piece)


## Blown to bits: nothing is left to fall.
func is_gone() -> bool:
	return _parts.is_empty()


# --- what still strikes it. Only on this computer, and only for show ---

## The first part on a bullet's way, as {piece, zone, at, far: meters from the start}. Empty when it passes by.
func meets(from: Vector3, to: Vector3) -> Dictionary:
	var found := {}
	var way := from.direction_to(to)
	for piece: String in _parts:
		var part := _parts[piece]
		var middle := part.body.global_position
		var half := part.body.global_basis.y * part.half
		var near := Geometry3D.get_closest_points_between_segments(from, to, middle - half, middle + half)
		var gap := near[0].distance_to(near[1])
		if gap > part.radius:
			continue
		var far := maxf((near[0] - from).dot(way) - sqrt(part.radius * part.radius - gap * gap), 0.0)
		if found.is_empty() or far < found.far:
			found = {"piece": piece, "zone": part.zone, "at": from + way * far, "far": far}
	return found


## share: of the gun's whole kick, for one pellet of several. Returns all the damage this part has taken by now.
func shoot(piece: String, way: Vector3, gun: int, at: Vector3, damage: float, share := 1.0) -> float:
	var part := _parts[piece]
	_kick(part.body, way.normalized() * float(IMPULSE.get(gun, MELEE)) * share, at)
	part.hurt += damage
	return part.hurt


func heal(piece: String) -> void:
	if _parts.has(piece):
		_parts[piece].hurt = 0.0


## Everything flies away from the explosion, and turns, for what is nearer goes faster.
func blast(from: Vector3, damage: float) -> void:
	for part: Part in _parts.values():
		part.body.sleeping = false
		var out := part.body.global_position - from
		var push := BlastEffects.velocity(out, damage) * clampf(1.3 - out.length() * 0.15, 0.5, 1.2)
		part.body.apply_central_impulse(push * part.body.mass)
		part.body.apply_torque_impulse(Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * part.body.mass * 0.05)


func pelvis() -> Vector3:
	return _parts["Pelvis"].body.global_position


func sync_pose() -> bool:
	if _parts.is_empty() or _parts["Pelvis"].body.sleeping:
		return false
	var to_rig := _skeleton.global_transform.affine_inverse()
	for part: Part in _parts.values():
		var pose := to_rig * part.body.global_transform * part.offset
		_skeleton.set_bone_global_pose(part.bone, pose)
	return true
