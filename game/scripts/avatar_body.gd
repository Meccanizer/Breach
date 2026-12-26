class_name AvatarBody
extends Node3D
## The figure of another player: its clips in layers, the gun in its hands, and how it falls. Avatar tells it what to do.
##
## From bottom to top: standing, walking and running by the direction of movement; jump and landing; the back and head bent
## up or down; a shot and a reload as differences. The arms come last: the right one lifts the gun to where the player
## looks, and the left one reaches for its place on the gun. So both hands hold it in every mixture of clips.

const FOLDER := "res://art/characters/"
const WHO: Array[String] = ["attacker", "defender"]
const SPEED := {"walk": 2.5, "run": 4.5, "sprint": 6.3, "crouch_walk": 2.0} ## m/s at which the feet of a clip stand still
const WAYS: Array[String] = ["", "_left", "_right", "_back"]
const STILL: Array[String] = ["idle", "crouch_idle", "air"]
const RUN_FROM := 3.2 ## m/s; slower is a walk
const SPRINT_FROM := 1.2 ## times the running speed with this gun
const LOOK := 75.0 ## degrees up and down the back and arms can follow
const BACK_UP := 24.0 / 75.0 ## share of that done by the back, as in the clips
const BACK_DOWN := 34.0 / 75.0
const BACK_CROUCHED := 0.45 ## crouched, it is bent forward already
const TILT := deg_to_rad(82.0) ## how far somebody lying is tipped over: the back slopes up a little towards the head
const KNEELING := deg_to_rad(45.0) ## the thighs lean back that much on the way down
const FOLD := deg_to_rad(55.0) ## the knees fold that much further while the thighs swing back, or one would stand up for it
const LYING_ARMS := deg_to_rad(90.0) ## further up than when standing the arms can point then
const LEAN_STANDING := 0.55 ## radians the back bends to the side
const LEAN_LYING := 0.35 ## and turns onto one side
const CRAWL_PAIR := 1.3 ## meters per pair of pulls
const KNEE_OUT := 1.0 ## radians a leg is drawn up while crawling
const KNEE_BENT := 1.9
const WRIGGLE := 0.10
const TOES_BACK := 1.1
const LYING_GUN := Vector3(0, 0.04, -0.03) ## how much further along and up than when standing the gun is held then, seen from the body
const LYING_ELBOW := Vector3(0.9, 0.1, -0.45)
const HEAD: Array[String] = ["Neck", "Head"]
const UPPER: Array[String] = ["Spine", "Chest", "Neck", "Head"]
const ARMS: Array[String] = ["Shoulder", "UpperArm", "LowerArm", "Hand", "Fingers", "Thumb"]
const MAGAZINE_OUT := 0.44 ## seconds into the reload clip
const MAGAZINE_IN := 1.52
const LOWER_TIME := 0.16 ## seconds to take one gun down before the next comes up
const LOWERED := 0.8 ## radians
const DEFAULT_GUN := "res://art/rifle/rifle.glb"
## By the core's number: the model, the values for the player's own gun, and where the left hand goes, seen from its place on the rifle.
const GUNS := {
	0: ["res://art/pistol/pistol.glb", "res://data/pistol.tres", Vector3(0.0, -0.05, 0.27)],
	1: ["res://art/smg/smg.glb", "res://data/smg.tres", Vector3(0.0, -0.01, 0.05)],
	2: ["res://art/rifle/rifle.glb", "res://data/rifle.tres", Vector3.ZERO],
	4: ["res://art/sniper/sniper.glb", "res://data/sniper.tres", Vector3.ZERO],
	5: ["res://art/shotgun/shotgun.glb", "res://data/shotgun.tres", Vector3.ZERO],
}
## The spots the capsules hang between. SKULL is a place on the head, not a bone.
const JOINTS: Array[String] = ["Hips", "Spine", "Chest", "Neck", "Head", "Skull",
	"LeftUpperArm", "LeftLowerArm", "LeftHand", "LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "LeftToes",
	"RightUpperArm", "RightLowerArm", "RightHand", "RightUpperLeg", "RightLowerLeg", "RightFoot", "RightToes", "LeftFingers", "RightFingers"]
const SKULL := Vector3(0, 0.125, 0.0)
const LEFT_ARM: Array[int] = [6, 7, 8, 20]
const RIGHT_ARM: Array[int] = [13, 14, 15, 21]
const LEG_JOINTS: Array[int] = [9, 10, 11, 12, 16, 17, 18, 19]
const CHEST := 2
const PHASES := 12 ## moments of a step that are measured
const PITCHES := 7 ## and angles from all the way down to all the way up
## Armband: where it is in the picture, and the two colors.
const BAND := [Rect2i(448, 928, 200, 40), Rect2i(288, 464, 224, 48)]
const BLUE := Color(0.18, 0.34, 0.60)
const RED := Color(0.60, 0.16, 0.13)
const FALL_TIME := 0.8 ## seconds

## Where it can come apart: the piece above, the piece below. Each side has a hidden wound, "Cap_Neck_Upper" is the head's.
const CUTS := {
	"Neck": ["Head", "Torso"], "Waist": ["Torso", "Pelvis"],
	"LeftShoulder": ["Torso", "LeftUpperArm"], "LeftElbow": ["LeftUpperArm", "LeftLowerArm"], "LeftHip": ["Pelvis", "LeftUpperLeg"], "LeftKnee": ["LeftUpperLeg", "LeftLowerLeg"],
	"RightShoulder": ["Torso", "RightUpperArm"], "RightElbow": ["RightUpperArm", "RightLowerArm"], "RightHip": ["Pelvis", "RightUpperLeg"], "RightKnee": ["RightUpperLeg", "RightLowerLeg"],
}
## The bone each piece hangs on, where its name is another, and what it weighs in kilograms.
const PIECE_BONE := {"Torso": "Chest", "Pelvis": "Hips"}
const PIECE_MASS := {"Head": 5.0, "Torso": 26.0, "Pelvis": 12.0, "UpperArm": 2.5, "LowerArm": 2.0, "UpperLeg": 8.0, "LowerLeg": 4.5}
const HEADGEAR := {"Helmet": "metal", "FlatCap": "cloth"} ## what falls off with the head, and what it is made of
const JOINT_OF := {"LeftElbow": "LeftLowerArm", "RightElbow": "RightLowerArm", "LeftKnee": "LeftLowerLeg", "RightKnee": "RightLowerLeg"}
const MASK := 256 ## pixels across the picture of its wounds

static var _skins := {} ## by team: by bone, the triangles on it: [corners seen from the bone, their places in the picture]
static var _looks := {} ## by team and color of the band: material
static var _gun_looks := {} ## by path
static var _tables := {} ## by team: Table

var team := 0
var gait: Gait
var pitch := 0.0 ## radians, up is positive
var crouch := 0.0 ## 0 standing, 1 crouched
var lie := 0.0 ## 1 flat on the ground, face down
var lean := 0.0 ## -1 to the left, 1 to the right
var twist := 0.0 ## radians the legs of somebody lying point to the left of where they look
var gun := -2 ## the core's number, -1 for none
var skeleton: Skeleton3D
var flash: GunFlash
var torch: Flashlight
var meshes: Array[MeshInstance3D] = [] ## all that has to be lit

var _tree: AnimationTree
var _mixes: Array[StringName] = []
var _seeks: Array[StringName] = []
var _set := {} ## parameter: what it is now
var _bones := {}
var _hold: Transform3D ## the gun, seen from the right hand
var _hold_node: Node3D
var _belt_node: Node3D
var _gun_node: Node3D
var _muzzle := Transform3D()
var _magazine: Node3D
var _magazine_gone := false
var _unarmed := 1.0
var _wanted_gun := -2
var _dip := 0.0
var _reach := Vector3.ZERO
var _ready_hand: Transform3D ## the left hand, seen from the right one
var _reload_hand: Array[Transform3D] = [] ## and during the reload, 30 times a second
var _length := {}
var _reload := INF
var _reload_rate := 1.0
var _reload_share := 0.0
var _blow := 9.0 ## seconds since it hit out
var _shot := INF
var _jump := INF
var _land := INF
var _hang := {} ## how the bones of the arms are turned when they hang straight down
var _own_rest: Array[Transform3D] = [] ## before the skeleton was told to rest with a gun
var _fall: Fall
var _pieces := {} ## by name
var _caps := {}
var _mask: Image ## where it bleeds; made with the first wound
var _mask_picture: ImageTexture
var _jerk_axis := Vector3.RIGHT
var _jerk := 0.0
var _jerk_time := INF
var _jerk_head := false
var _vest := 0.0 ## what the pouches of the attackers' vest add when they lie on it


## Which clips play, how much of each, and where in the step the feet are. Used twice: for the picture and for the newest state.
class Gait:
	const FADE := 13.0 ## per second
	const QUICKEST := 3.0 ## pairs of steps per second
	const CLIPS: Array[String] = ["idle", "crouch_idle", "air", "walk", "walk_left", "walk_right", "walk_back", "run", "run_left", "run_right", "run_back",
		"crouch_walk", "crouch_walk_left", "crouch_walk_right", "crouch_walk_back", "sprint"]
	const WALK := 3
	const RUN := 7
	const CROUCH := 11
	const SPRINT := 15

	const TO_SIDE := 1.0 ## radians from straight ahead or back where the sideways clips take over

	var share := PackedFloat32Array()
	var phase := 0.0
	var turn := 0.0 ## the legs are turned by this much to the left, so that they step exactly the way one moves
	var sideways := false
	var run_speed := 4.5
	var running := false
	var stride := PackedFloat32Array() ## meters per pair of steps
	var crawl := 0.0 ## how much of a crawl it is
	var pull := 0.0 ## where in it

	func _init(lengths: Dictionary) -> void:
		for clip in CLIPS:
			share.append(0.0)
			var speed := 0.0
			for start: String in SPEED:
				if clip.begins_with(start):
					speed = SPEED[start]
			stride.append(speed * lengths[clip])
		share[0] = 1.0

	## way: velocity seen from the body.
	func advance(delta: float, way: Vector3, crouched: float, in_air: bool, lying := 0.0) -> void:
		var crawls := lying * smoothstep(0.1, 0.5, Vector2(way.x, way.z).length())
		crawl = lerpf(crawl, crawls, 1.0 - exp(-FADE * 0.6 * delta))
		pull = fposmod(pull + (way.length() / CRAWL_PAIR * (1.0 if way.z <= 0.1 else -1.0)) * delta, 1.0) if crawls > 0.0 else pull if crawl > 0.01 else 0.0
		way *= 1.0 - lying
		var speed := Vector2(way.x, way.z).length()
		var goal := PackedFloat32Array()
		goal.resize(share.size())
		var turn_goal := 0.0
		if in_air:
			goal[2] = 1.0
		else:
			var moving := smoothstep(0.15, 0.9, speed)
			goal[0] = (1.0 - moving) * (1.0 - crouched)
			goal[1] = (1.0 - moving) * crouched
			if moving > 0.0:
				running = speed > RUN_FROM - (0.3 if running else 0.0)
				var off := atan2(absf(way.x), absf(way.z))
				sideways = off > TO_SIDE - (0.1 if sideways else 0.0)
				var side := (1 if way.x < 0.0 else 2) if sideways else (0 if way.z <= 0.0 else 3)
				var straight: Vector3 = [Vector3.FORWARD, Vector3.LEFT, Vector3.RIGHT, Vector3.BACK][side]
				turn_goal = straight.signed_angle_to(Vector3(way.x, 0, way.z), Vector3.UP)
				var first := RUN if running else WALK
				goal[SPRINT if running and side == 0 and speed > run_speed * SPRINT_FROM else first + side] += moving * (1.0 - crouched)
				goal[CROUCH + side] += moving * crouched
		var ease_in := 1.0 - exp(-FADE * delta)
		turn += (turn_goal - turn) * ease_in
		var sum := 0.0
		for i in share.size():
			var now := lerpf(share[i], goal[i], ease_in)
			if absf(now - goal[i]) < 0.004:
				now = goal[i]
			share[i] = now
			sum += now
		var length := 0.0
		for i in share.size():
			share[i] /= sum
			length += share[i] * stride[i]
		if speed < 0.15 and length < 0.05:
			phase = 0.0 # everybody starts with the same foot, so the host's body and all pictures of it step alike
		elif length > 0.0:
			phase = fposmod(phase + minf(speed / length, QUICKEST) * delta, 1.0)


## Where the joints are for every clip and pitch, measured once on the figure itself.
class Table:
	var clips: Array = [] ## by clip, by moment: joints
	var looks: Array = [[], []] ## standing and crouched, by pitch: how far each joint is moved
	var hanging: Array = [] ## standing and crouched: arms without a gun
	var lying: Array = [] ## by pitch, then once more without a gun: joints before the figure is tipped over


class Fall:
	var time := 0.0
	var length := FALL_TIME
	var from: Array[Quaternion] = []
	var to: Array[Quaternion] = []
	var knees: Array[Quaternion] = [] ## a crouch it goes through
	var hips: Vector3
	var hips_after: Vector3
	var basis: Basis ## how it lies
	var slide: Vector3
	var began: Transform3D ## how the figure was turned, if it lay already
	var gap := 0.0 ## between the lowest joint and the ground at the start


func _ready() -> void:
	var model: Node3D = (load(FOLDER + WHO[team] + ".glb") as PackedScene).instantiate()
	add_child(model)
	skeleton = model.find_children("*", "Skeleton3D", true, false)[0]
	_hold_node = model.find_child("Hold_Rifle", true, false)
	_belt_node = model.find_child("Hold_Magazine", true, false)
	_hold = _hold_node.transform
	for i in skeleton.get_bone_count():
		_bones[skeleton.get_bone_name(i)] = i
		_own_rest.append(skeleton.get_bone_rest(i))
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if part.name.begins_with("Cap_"):
			part.hide()
			_caps[String(part.name)] = part
		else:
			_pieces[String(part.name).trim_prefix("Piece_")] = part
		_dress(part)
	wear_band(team == 0)
	_measure_arms()
	var clips: AnimationPlayer = model.find_child("AnimationPlayer", true, false)
	for clip in clips.get_animation_list():
		_length[String(clip)] = clips.get_animation(clip).length
	_prepare_clips(clips)
	gait = Gait.new(_length)
	_tree = AnimationTree.new()
	_tree.tree_root = _layers(clips)
	_tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	model.add_child(_tree)
	_tree.anim_player = _tree.get_path_to(clips)
	_tree.active = true
	flash = GunFlash.new()
	torch = Flashlight.new()
	torch.visible = false
	_hold_node.add_child(flash)
	_hold_node.add_child(torch)
	advance(0.0)


# --- what it does ---

func shoot() -> void:
	_shot = 0.0
	if gun >= 0:
		flash.fire()


## Hits with the gun butt, or the fist.
func strike() -> void:
	_blow = 0.06 # it was on its way when the message came


func reload(seconds: float) -> void:
	if gun < 0:
		return
	_reload = 0.0
	_reload_rate = _length["reload"] / maxf(seconds, 0.05)


func jump() -> void:
	_jump = 0.0
	_land = INF


func land() -> void:
	_land = 0.0
	_jump = INF


## The clip one sees most of.
func clip() -> String:
	if _mix_of("land") > 0.5:
		return "land"
	if _mix_of("jump") > 0.5:
		return "jump"
	var most := 0
	for i in gait.share.size():
		if gait.share[i] > gait.share[most]:
			most = i
	return Gait.CLIPS[most]


## Takes this gun in hand: the old one goes down first.
func take_gun(number: int, at_once := false) -> void:
	_wanted_gun = number
	if at_once:
		_change_gun()
		_unarmed = 0.0 if gun >= 0 else 1.0


func muzzle() -> Transform3D:
	return skeleton.global_transform * skeleton.get_bone_global_pose(_bones["RightHand"]) * _hold * _muzzle


## Moves everything on by this many seconds. delta 0 only shows the pose for the values set.
func advance(delta: float) -> void:
	_change_guns(delta)
	_shot += delta
	_jump += delta
	_land += delta
	_reload += delta * _reload_rate
	_move_magazine()
	var sum := 0.0
	for i in gait.share.size():
		var share := gait.share[i]
		sum += share
		if i > 0:
			_put(_mixes[i], share / sum if share > 0.0 else 0.0)
		if share > 0.0 and i >= Gait.WALK:
			_tree.set(_seeks[i], gait.phase * _length[Gait.CLIPS[i]])
	_once("jump", _jump, 0.05, 0.12)
	_once("land", _land, 0.04, 0.22, 1.0 - 0.6 * _moving())
	_once("fire", _shot)
	_once("reload", _reload)
	_put(&"parameters/aim/blend_position", clampf(rad_to_deg(_look_up()), -LOOK, LOOK))
	_put(&"parameters/aim_mix/add_amount", 1.0)
	_tree.advance(delta)
	_turn_back()
	_flinch(delta)
	_strike(delta)
	_move_arms()
	if _blow < 0.55 and gun < 0:
		_turn_all("RightUpperArm", Quaternion(Vector3.RIGHT, 1.5 * _reach_out()))
		_turn_all("RightLowerArm", Quaternion(Vector3.RIGHT, 0.3 * _reach_out()))
	_settle()


## Leans, and lies down: the legs work, the back bends towards where one looks, and the whole figure is tipped over.
func _settle() -> void:
	if lean != 0.0 or lie > 0.0:
		_turn_all("Spine", _bend(gait, lie, lean, twist).get_rotation_quaternion())
	if lie <= 0.0:
		transform = Transform3D()
		return
	for side: int in 2:
		var name_: String = ["Left", "Right"][side]
		var out := _leg_out(gait, side)
		var knees := _on_knees(lie)
		for part: String in ["UpperLeg", "LowerLeg", "Foot"]:
			var bone: int = _bones[name_ + part]
			var above := skeleton.get_bone_global_pose(skeleton.get_bone_parent(bone)).basis if part == "UpperLeg" else Basis()
			var straight := _own_rest[bone].basis if part != "UpperLeg" else above.inverse() * skeleton.get_bone_global_rest(_bones["Hips"]).basis * _own_rest[bone].basis
			skeleton.set_bone_pose_rotation(bone, skeleton.get_bone_pose_rotation(bone).slerp(straight.get_rotation_quaternion(), _off_feet(lie)[0 if part == "UpperLeg" else 1]))
		_swing_bone(name_ + "UpperLeg", Vector3.RIGHT, knees.x)
		_swing_bone(name_ + "LowerLeg", Vector3.RIGHT, knees.y)
		_swing_bone(name_ + "UpperLeg", Vector3.BACK, out.x)
		_swing_bone(name_ + "LowerLeg", Vector3.BACK, out.y)
		_swing_bone(name_ + "Foot", Vector3.RIGHT, -TOES_BACK * _off_feet(lie).y)
	transform = _lying_place(_joints_now(), lie, lean, twist)


## What the upper body does around the lowest joint of the spine.
static func _bend(of: Gait, flat: float, side: float, twisted: float) -> Basis:
	var share := _tipped(flat)
	return Basis(Vector3.BACK, -side * LEAN_STANDING * (1.0 - share) - twisted * share + WRIGGLE * of.crawl * sin(of.pull * TAU)) * Basis(Vector3.UP, side * LEAN_LYING * share)


## How far the figure is tipped over: the upper body goes ahead of the legs.
static func _tipped(flat: float) -> float:
	return smoothstep(0.0, 1.0, pow(flat, 0.8))


## Going down one gets off the feet onto the knees first; from there the thighs sink back until everything lies.
## x: the thigh, y: the knee and the foot, which unbend only once the thigh is on its way, or one would stand up for it.
static func _off_feet(flat: float) -> Vector2:
	return Vector2(smoothstep(0.0, 0.3, flat), smoothstep(0.15, 0.5, flat))


## How far the straight legs are bent for it: at the hip, at the knee. The shins stay on the ground.
static func _on_knees(flat: float) -> Vector2:
	var thigh := lerpf(KNEELING, TILT, smoothstep(0.1, 1.0, flat))
	var off := _off_feet(flat)
	return Vector2(TILT * _tipped(flat) - thigh, thigh - TILT) * off - Vector2(0, FOLD * sin(off.x * PI))


## How far a leg is drawn up beside the body: at the hip, at the knee.
static func _leg_out(of: Gait, side: int) -> Vector2:
	var up := of.crawl * (0.5 - 0.5 * cos((of.pull + 0.5 * side) * TAU)) * (1.0 if side else -1.0)
	return Vector2(KNEE_OUT, -KNEE_BENT) * up


## Face down with the head where the player's eyes are and the legs behind, resting on the ground.
static func _lying_place(all: PackedVector3Array, flat: float, side: float, twisted: float) -> Transform3D:
	var share := _tipped(flat)
	var turned := Basis(Vector3.UP, twisted * share) * Basis(Vector3.RIGHT, -TILT * share)
	var low := INF
	for i in all.size():
		low = minf(low, (turned * all[i]).y - LYING[i])
	var head := turned * all[5]
	return Transform3D(turned, Vector3((side * Player.LEAN_OUT[2] - head.x) * share, -low * minf(flat * 10.0, 1.0), -head.z * share))


## Where the eyes look, seen from the body.
func _look_up() -> float:
	return pitch + TILT * _tipped(lie)


## Somebody was struck: the back and head give way for a moment. way: where the bullet went, seen from the body.
func flinch(way: Vector3, zone: int, lost: float) -> void:
	_jerk_axis = Vector3.UP.cross(way).normalized() if Vector2(way.x, way.z).length() > 0.1 else Vector3.RIGHT
	_jerk = clampf(0.10 + lost * 0.005, 0.10, 0.34) * (1.0 if zone < 3 else 0.5)
	_jerk_head = zone == 0
	_jerk_time = 0.0


func _flinch(delta: float) -> void:
	_jerk_time += delta
	if _jerk_time > 0.7:
		return
	var now := _jerk * smoothstep(0.0, 0.045, _jerk_time) * exp(-7.0 * _jerk_time)
	_turn_all("Spine", Quaternion(_jerk_axis, now * (0.4 if _jerk_head else 1.0)))
	_turn_all("Neck", Quaternion(_jerk_axis, now * (1.8 if _jerk_head else -0.4)))


## The whole trunk turns into a blow: back a little, then quickly forward.
func _strike(delta: float) -> void:
	_blow += delta
	if _blow > 0.55:
		return
	var out := _reach_out()
	_turn_all("Spine", Quaternion(Vector3.UP, 0.75 * out - 0.35 * _blow / 0.09 * (1.0 - smoothstep(0.05, 0.12, _blow))))
	_turn_all("Spine", Quaternion(Vector3.RIGHT, -0.28 * out))


## 0 with the arms at rest, 1 when a blow lands.
func _reach_out() -> float:
	return smoothstep(0.07, 0.19, _blow) * (1.0 - smoothstep(0.24, 0.55, _blow))


func _moving() -> float:
	return 1.0 - gait.share[0] - gait.share[1] - gait.share[2]


func _put(parameter: StringName, value: float) -> void:
	if _set.get(parameter, NAN) != value:
		_set[parameter] = value
		_tree.set(parameter, value)


func _mix_of(what: String) -> float:
	return _set.get(StringName("parameters/%s_mix/blend_amount" % what), 0.0)


## A clip that plays once over everything below.
func _once(what: String, time: float, fade_in := 0.0, fade_out := 0.0, most := 1.0) -> void:
	var length: float = _length[what]
	var share := 1.0 if time < length else 0.0
	if share > 0.0:
		_tree.set(StringName("parameters/%s_at/seek_request" % what), time)
		if fade_in > 0.0:
			share = most * smoothstep(0.0, fade_in, time) * smoothstep(0.0, fade_out, length - time)
	_put(StringName("parameters/%s_mix/%s" % [what, "blend_amount" if fade_in > 0.0 else "add_amount"]), share)


## The legs turn towards the way one walks, and the back bends towards where one looks.
func _turn_back() -> void:
	var hips := skeleton.get_bone_global_pose(_bones["Hips"]).basis
	var spine := skeleton.get_bone_global_pose(_bones["Spine"]).basis
	var chest := skeleton.get_bone_global_pose(_bones["Chest"]).basis
	if gait.turn != 0.0:
		hips = Basis(Vector3.UP, gait.turn) * hips
		skeleton.set_bone_pose_rotation(_bones["Hips"], hips.get_rotation_quaternion())
		spine = Basis(Vector3.UP, gait.turn * 0.5) * spine
	var back := _back()
	spine = Basis(Vector3.RIGHT, back * 0.5) * spine
	_turn_bone("Spine", hips, spine)
	_turn_bone("Chest", spine, Basis(Vector3.RIGHT, back) * chest)


## How far the back is bent by looking up or down, in radians.
func _back() -> float:
	var up := _look_up()
	return clampf(up, -deg_to_rad(LOOK), deg_to_rad(LOOK)) * (BACK_UP if up > 0.0 else BACK_DOWN * lerpf(1.0, BACK_CROUCHED, crouch))


# --- arms ---

## The right arm turns at the shoulder until the gun points where the player looks; the left hand goes to its place on the gun.
func _move_arms() -> void:
	var with_gun := 1.0 - smoothstep(0.0, 1.0, _unarmed)
	var shoulder := skeleton.get_bone_global_pose(_bones["RightShoulder"])
	var left_shoulder := skeleton.get_bone_global_pose(_bones["LeftShoulder"])
	if with_gun > 0.0:
		var up := clampf(_look_up(), -deg_to_rad(LOOK + 5), deg_to_rad(LOOK + 5) + LYING_ARMS * lie)
		var tasks := lerpf(1.0, 0.5, _reload_share) * (1.0 - gait.share[Gait.SPRINT])
		var turn := Basis(Vector3.RIGHT, (up - _back()) * tasks - LOWERED * smoothstep(0.0, 1.0, _dip))
		var right := skeleton.get_bone_global_pose(_bones["RightUpperArm"]).basis
		var elbow := skeleton.get_bone_global_pose(_bones["LeftLowerArm"])
		var arm := skeleton.get_bone_global_pose(_bones["LeftUpperArm"])
		var wrist := skeleton.get_bone_global_pose(_bones["LeftHand"]).origin
		_turn_bone("RightUpperArm", shoulder.basis, turn * right)
		var hand := skeleton.get_bone_global_pose(_bones["RightHand"])
		var goal := hand * _left_hand()
		goal.origin += hand.basis * _hold.basis * _reach
		if lie > 0.0: # elbows out to the sides, on the ground, and the gun up in front of the face
			var flat := _tipped(lie)
			hand.origin += LYING_GUN * flat
			var bones := _bent_arm("Right", hand.origin, LYING_ELBOW, flat)
			_turn_bone("RightUpperArm", shoulder.basis, bones[0])
			_turn_bone("RightLowerArm", bones[0], bones[1])
			_turn_bone("RightHand", bones[1], hand.basis)
			hand = skeleton.get_bone_global_pose(_bones["RightHand"])
			goal = hand * _left_hand()
			goal.origin += hand.basis * _hold.basis * _reach
		# two bones reach for it, with the elbow on the side where it was
		var to := goal.origin - arm.origin
		var l1 := elbow.origin.distance_to(arm.origin)
		var l2 := wrist.distance_to(elbow.origin)
		if to.length() > (l1 + l2) * 0.998: # too far: it holds the gun further back
			var back := (hand.basis * _hold.basis).z.normalized()
			var along_gun := to.dot(back)
			var room := along_gun * along_gun - to.length_squared() + pow((l1 + l2) * 0.998, 2.0)
			to += back * (-along_gun - sqrt(maxf(room, 0.0)))
		var far := clampf(to.length(), absf(l1 - l2) + 0.02, (l1 + l2) * 0.999)
		to = to.normalized()
		var pole := (turn * (elbow.origin - arm.origin)).lerp(LYING_ELBOW * Vector3(-1, 1, 1), _tipped(lie))
		pole = (pole - to * pole.dot(to)).normalized()
		var along := (l1 * l1 + far * far - l2 * l2) / (2.0 * far)
		var bent := to * along + pole * sqrt(maxf(l1 * l1 - along * along, 0.0))
		var upper := Basis(Quaternion((elbow.origin - arm.origin).normalized(), bent.normalized())) * arm.basis
		var lower := Basis(Quaternion((wrist - elbow.origin).normalized(), (to * far - bent).normalized())) * elbow.basis
		_turn_bone("LeftUpperArm", left_shoulder.basis, upper)
		_turn_bone("LeftLowerArm", upper, lower)
		_turn_bone("LeftHand", lower, goal.basis)
	if with_gun < 1.0:
		_hang_arms(1.0 - with_gun)


## The upper and the lower arm when the hand is there and the elbow points this way. share: how much, compared with where it is.
func _bent_arm(side: String, hand: Vector3, elbow_way: Vector3, share: float) -> Array[Basis]:
	var arm := skeleton.get_bone_global_pose(_bones[side + "UpperArm"])
	var elbow := skeleton.get_bone_global_pose(_bones[side + "LowerArm"])
	var wrist := skeleton.get_bone_global_pose(_bones[side + "Hand"]).origin
	var l1 := elbow.origin.distance_to(arm.origin)
	var l2 := wrist.distance_to(elbow.origin)
	var to := hand - arm.origin
	var far := clampf(to.length(), absf(l1 - l2) + 0.02, (l1 + l2) * 0.999)
	to = to.normalized()
	var pole := (elbow.origin - arm.origin).lerp(elbow_way, share)
	pole = (pole - to * pole.dot(to)).normalized()
	var along := (l1 * l1 + far * far - l2 * l2) / (2.0 * far)
	var bent := to * along + pole * sqrt(maxf(l1 * l1 - along * along, 0.0))
	return [Basis(Quaternion((elbow.origin - arm.origin).normalized(), bent.normalized())) * arm.basis,
			Basis(Quaternion((wrist - elbow.origin).normalized(), (to * far - bent).normalized())) * elbow.basis]


func _turn_bone(bone: String, above: Basis, wanted: Basis) -> void:
	skeleton.set_bone_pose_rotation(_bones[bone], (above.inverse() * wanted).get_rotation_quaternion())


func _left_hand() -> Transform3D:
	if _reload >= _length["reload"]:
		return _ready_hand
	var at := clampf(_reload * 30.0, 0.0, _reload_hand.size() - 1.001)
	return _reload_hand[int(at)].interpolate_with(_reload_hand[int(at) + 1], at - int(at))


## Arms without a gun: straight down and swinging against the legs, or on the knees when crouched.
func _hang_arms(amount: float) -> void:
	for sign_: int in [-1, 1]:
		var side := "Left" if sign_ < 0 else "Right"
		var above := skeleton.get_bone_global_pose(_bones[side + "Shoulder"]).basis
		var swing := cos(gait.phase * TAU) * sign_ * -0.42 * _moving() # the left leg is in front at the start of a step
		var upper_way := Vector3(sign_ * 0.13, -1, 0.04).rotated(Vector3.RIGHT, swing).lerp(Vector3(sign_ * 0.22, -1, -0.25), crouch).lerp(Vector3(sign_ * 0.35, 0.5, -0.8), lie).normalized()
		var lower_way := Vector3(sign_ * 0.02, -1, -0.16).rotated(Vector3.RIGHT, swing * 1.2 + 0.25 * _moving()).lerp(Vector3(sign_ * -0.18, -0.5, -0.8), crouch).lerp(Vector3(sign_ * -0.25, 1, -0.05), lie).normalized()
		var upper := Basis(Quaternion(_hang[side + "UpperArm"][0], upper_way)) * (_hang[side + "UpperArm"][1] as Basis)
		var lower := Basis(Quaternion(_hang[side + "LowerArm"][0], lower_way)) * (_hang[side + "LowerArm"][1] as Basis)
		for step: Array in [["UpperArm", above.inverse() * upper], ["LowerArm", upper.inverse() * lower], ["Hand", _own_rest[_bones[side + "Hand"]].basis],
				["Fingers", _own_rest[_bones[side + "Fingers"]].basis], ["Thumb", _own_rest[_bones[side + "Thumb"]].basis]]:
			var bone: int = _bones[side + step[0]]
			skeleton.set_bone_pose_rotation(bone, skeleton.get_bone_pose_rotation(bone).slerp((step[1] as Basis).get_rotation_quaternion(), amount))


## The directions of the arm bones as the figure was made, before anything else rests on them.
func _measure_arms() -> void:
	for side in ["Left", "Right"]:
		for pair: Array in [["UpperArm", "LowerArm"], ["LowerArm", "Hand"]]:
			var one := skeleton.get_bone_global_rest(_bones[side + pair[0]])
			var next := skeleton.get_bone_global_rest(_bones[side + pair[1]])
			_hang[side + pair[0]] = [(next.origin - one.origin).normalized(), one.basis.orthonormalized()]


# --- gun ---

func _change_guns(delta: float) -> void:
	if _wanted_gun != gun and gun != -2:
		_dip = 1.0 if gun < 0 else move_toward(_dip, 1.0, delta / LOWER_TIME)
		if _dip >= 1.0:
			_change_gun()
	else:
		_dip = move_toward(_dip, 0.0, delta / LOWER_TIME)
	_unarmed = move_toward(_unarmed, 0.0 if gun >= 0 else 1.0, delta / LOWER_TIME)
	_reload_share = move_toward(_reload_share, 1.0 if _reload < _length["reload"] - 0.2 else 0.0, delta / 0.15)


func _change_gun() -> void:
	gun = _wanted_gun
	_reload = INF
	_magazine_gone = false
	if _gun_node:
		for mesh: Node in [_magazine] + _gun_node.find_children("*", "MeshInstance3D", true, false):
			meshes.erase(mesh)
		if _magazine:
			_magazine.free()
		_gun_node.free()
	_gun_node = null
	_magazine = null
	gait.run_speed = 4.5
	if gun < 0:
		return
	var path := gun_path(gun)
	_gun_node = make_gun(path)
	_hold_node.add_child(_gun_node)
	for mesh: MeshInstance3D in _gun_node.find_children("*", "MeshInstance3D", true, false):
		meshes.append(mesh)
	_magazine = _gun_node.find_child("Magazine", true, false)
	_reach = GUNS[gun][2] if GUNS.has(gun) and GUNS[gun][0] == path else Vector3.ZERO
	if GUNS.has(gun) and ResourceLoader.exists(GUNS[gun][1]):
		gait.run_speed = (load(GUNS[gun][1]) as WeaponStats).run_speed
	var end := _gun_node.find_child("Muzzle", true, false) as Node3D
	var lamp := _gun_node.find_child("Torch", true, false) as Node3D
	_muzzle = _gun_node.transform * end.transform if end else Transform3D(Basis(), Vector3(0, 0, -0.66))
	flash.transform = _muzzle
	torch.transform = (_gun_node.transform * lamp.transform if lamp else _muzzle).translated_local(Vector3(0, 0, -0.03))


static func gun_path(number: int) -> String:
	return GUNS[number][0] if GUNS.has(number) and ResourceLoader.exists(GUNS[number][0]) else DEFAULT_GUN


## The gun out of a first-person model, without the arms.
static func make_gun(path: String) -> Node3D:
	var scene: PackedScene = load(path)
	if scene == null: # not imported yet
		path = DEFAULT_GUN
		scene = load(path)
	var model: Node3D = scene.instantiate()
	var part: Node3D = model.find_child("Rifle", true, false)
	var whole: Node3D = part.get_parent() if part.get_parent() != model else model
	if whole != model:
		whole.get_parent().remove_child(whole)
		whole.owner = null
		model.free()
	else:
		for other: Node in model.get_children():
			if other is AnimationPlayer or other.find_children("*", "Skeleton3D", true, false):
				other.free()
	if not _gun_looks.has(path):
		_gun_looks[path] = _paint(path.get_basename(), 0.5, 0.55)
	for mesh: MeshInstance3D in whole.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = _gun_looks[path]
		_draw_as_moving(mesh)
	return whole


## In the left hand from the moment it leaves the gun until the full one is in.
func _move_magazine() -> void:
	if _magazine == null:
		return
	var gone := _reload >= MAGAZINE_OUT and _reload < MAGAZINE_IN
	if gone == _magazine_gone:
		return
	_magazine_gone = gone
	var own := _magazine.transform
	_magazine.get_parent().remove_child(_magazine)
	(_belt_node if gone else _gun_node).add_child(_magazine)
	_magazine.transform = own # both nodes are where the gun would be


## The gun leaves the hand and drops. It is left to physics; people don't bump into it.
func drop_gun(velocity: Vector3) -> void:
	torch.hide()
	if _gun_node == null:
		return
	_reload = INF
	_move_magazine()
	var body := RigidBody3D.new()
	body.name = "DroppedGun"
	body.mass = 3.5
	body.collision_layer = 0
	body.top_level = true
	body.angular_damp = 1.5
	var at := skeleton.global_transform * skeleton.get_bone_global_pose(_bones["RightHand"]) * _hold
	var box := AABB()
	for mesh: MeshInstance3D in _gun_node.find_children("*", "MeshInstance3D", true, false):
		var one := mesh.transform * mesh.get_aabb()
		box = one if box.size == Vector3.ZERO else box.merge(one)
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = box.size
	body.add_child(shape)
	add_child(body)
	body.global_transform = at.orthonormalized() * Transform3D(Basis(), box.get_center())
	_gun_node.get_parent().remove_child(_gun_node)
	body.add_child(_gun_node)
	_gun_node.position -= box.get_center()
	body.linear_velocity = velocity + Vector3.UP * 0.6
	body.angular_velocity = at.basis.z * 2.5 + at.basis.x * -0.6
	_gun_node = null
	_magazine = null


# --- capsules ---

## Where the joints are for a gait and a look, seen from the feet.
func joints(of: Gait, look: float, low: float, with_gun := true, flat := 0.0, side := 0.0, twisted := 0.0) -> PackedVector3Array:
	look += TILT * _tipped(flat)
	var table := _table()
	var found := PackedVector3Array()
	found.resize(JOINTS.size())
	for i in of.share.size():
		var share := of.share[i]
		if share <= 0.0:
			continue
		var moments: Array = table.clips[i]
		var at := of.phase * moments.size()
		var a: PackedVector3Array = moments[int(at) % moments.size()]
		if moments.size() == 1:
			for k in found.size():
				found[k] += a[k] * share
			continue
		var b: PackedVector3Array = moments[(int(at) + 1) % moments.size()]
		var second := share * (at - int(at))
		var first := share - second
		for k in found.size():
			found[k] += a[k] * first + b[k] * second
	if of.turn != 0.0:
		var turned := Basis(Vector3.UP, of.turn)
		for k in LEG_JOINTS:
			found[k] = found[0] + turned * (found[k] - found[0])
	var tilt := (clampf(rad_to_deg(look), -LOOK, LOOK) / LOOK * 0.5 + 0.5) * (PITCHES - 1)
	var under := mini(int(tilt), PITCHES - 2)
	var rest := tilt - under
	for stance in 2:
		var amount := low if stance else 1.0 - low
		if amount <= 0.0 or absf(look) < 0.01:
			continue
		var a: PackedVector3Array = table.looks[stance][under]
		var b: PackedVector3Array = table.looks[stance][under + 1]
		for k in found.size():
			found[k] += (a[k] * (1.0 - rest) + b[k] * rest) * amount
	if not with_gun:
		for arm: Array[int] in [LEFT_ARM, RIGHT_ARM]:
			for k in arm.slice(1):
				found[k] = found[arm[0]] + (table.hanging[0][k] as Vector3).lerp(table.hanging[1][k], low)
	if flat > 0.0:
		var where := clampf(inverse_lerp(Player.LYING_LOOK.x, Player.LYING_LOOK.y, look - TILT * _tipped(flat)), 0.0, 1.0) * (PITCHES - 1)
		var first := mini(int(where), PITCHES - 2)
		var stood := found.duplicate()
		var lain := PackedVector3Array()
		for k in found.size():
			var there := (table.lying[first][k] as Vector3).lerp(table.lying[first + 1][k], where - first)
			if not with_gun:
				there = table.lying[PITCHES][k]
			found[k] = found[k].lerp(there, smoothstep(0.45, 1.0, flat))
			lain.append(there)
		var knees := _on_knees(flat)
		for leg in 2:
			var hip := LEG_JOINTS[leg * 4]
			var turns := [Quaternion(), Quaternion()] # each joint turns against the one above it
			for k in range(hip + 1, hip + 4):
				var one: Vector3 = turns[0] * (stood[k] - stood[k - 1])
				var other: Vector3 = turns[1] * (lain[k] - lain[k - 1])
				var way := one.normalized().slerp(other.normalized(), _off_feet(flat)[0 if k == hip + 1 else 1])
				turns = [Quaternion(one.normalized(), way) * turns[0], Quaternion(other.normalized(), way) * turns[1]]
				found[k] = found[k - 1] + way * other.length()
			for step in 2:
				for k in range(hip + step + 1, hip + 4):
					found[k] = found[hip + step] + Basis(Vector3.RIGHT, knees[step]) * (found[k] - found[hip + step])
	if side != 0.0 or flat > 0.0:
		var bend := _bend(of, flat, side, twisted)
		for k in found.size():
			if k > 1 and not k in LEG_JOINTS:
				found[k] = found[1] + bend * (found[k] - found[1])
	if flat <= 0.0:
		return found
	for leg in 2:
		var hip := LEG_JOINTS[leg * 4]
		var out := _leg_out(of, leg)
		for step: Array in [[0, Basis(Vector3.BACK, out.x)], [1, Basis(Vector3.BACK, out.y)]]:
			for k in range(hip + step[0] + 1, hip + 4):
				found[k] = found[hip + step[0]] + (step[1] as Basis) * (found[k] - found[hip + step[0]])
	var place := _lying_place(found, flat, side, twisted)
	for k in found.size():
		found[k] = place * found[k]
	return found


func _table() -> Table:
	if not _tables.has(team):
		_tables[team] = _measure()
	return _tables[team]


func measure_once() -> void:
	_table()


## Puts the figure in every pose and notes where its joints are. Leaves it as it was.
func _measure() -> Table:
	var kept := [gait, pitch, crouch, _unarmed, _dip, gun, _wanted_gun, _reload_share, _shot, _jump, _land, _reload, lie, lean, twist]
	lie = 0.0
	lean = 0.0
	twist = 0.0
	var table := Table.new()
	gait = Gait.new(_length)
	_unarmed = 0.0
	_dip = 0.0
	_reload_share = 0.0
	_shot = INF
	_jump = INF
	_land = INF
	_reload = INF
	for i in Gait.CLIPS.size():
		var moments := []
		crouch = 1.0 if Gait.CLIPS[i].begins_with("crouch") else 0.0
		for k in PHASES if i >= Gait.WALK else 1:
			moments.append(_joints_at(i, float(k) / PHASES))
		table.clips.append(moments)
	for stance in 2:
		crouch = stance
		for k in PITCHES:
			pitch = deg_to_rad(lerpf(-LOOK, LOOK, float(k) / (PITCHES - 1)))
			var moved := _joints_at(stance, 0.0)
			for j in moved.size():
				moved[j] -= table.clips[stance][0][j]
			table.looks[stance].append(moved)
		pitch = 0.0
		_unarmed = 1.0
		var arms := _joints_at(stance, 0.0)
		for arm: Array[int] in [LEFT_ARM, RIGHT_ARM]:
			for k in arm.slice(1):
				arms[k] -= arms[arm[0]] # seen from the shoulder
		table.hanging.append(arms)
		_unarmed = 0.0
	crouch = 0.0
	lie = 1.0
	for k in PITCHES + 1:
		_unarmed = 1.0 if k == PITCHES else 0.0
		pitch = lerpf(Player.LYING_LOOK.x, Player.LYING_LOOK.y, float(k) / (PITCHES - 1)) if k < PITCHES else 0.0
		table.lying.append(_joints_at(0, 0.0))
	gait = kept[0]
	pitch = kept[1]
	crouch = kept[2]
	_unarmed = kept[3]
	_dip = kept[4]
	gun = kept[5]
	_wanted_gun = kept[6]
	_reload_share = kept[7]
	_shot = kept[8]
	_jump = kept[9]
	_land = kept[10]
	_reload = kept[11]
	lie = kept[12]
	lean = kept[13]
	twist = kept[14]
	advance(0.0)
	return table


func _joints_at(only: int, phase: float) -> PackedVector3Array:
	gait.share.fill(0.0)
	gait.share[only] = 1.0
	gait.phase = phase
	advance(0.0)
	return _joints_now()


func _joints_now() -> PackedVector3Array:
	var found := PackedVector3Array()
	for joint in JOINTS:
		found.append(skeleton.get_bone_global_pose(_bones["Head"]) * SKULL if joint == "Skull" else skeleton.get_bone_global_pose(_bones[joint]).origin)
	return found


# --- falling ---

## Goes down with the head toward `way`, a level direction seen from the body. rise: how much higher the ground is there, per meter.
## aside: how far it is pushed away from something it would lie against.
func fall(way: Vector3, zone: int, rise := 0.0, aside := Vector3.ZERO) -> void:
	_tree.active = false
	_fall = Fall.new()
	_fall.length = FALL_TIME * (0.85 if zone == 0 else (1.1 if zone == 4 else 1.0))
	var on_back := way.z >= -0.05
	_vest = 0.03 if team == 0 and not on_back else 0.0
	var along := (way.normalized() + Vector3.UP * rise).normalized()
	var under := (Vector3.DOWN - along * Vector3.DOWN.dot(along)).normalized() # the way down, square to the body
	var back := under if on_back else -under
	_fall.basis = Basis(along.cross(back), along, back)
	_fall.slide = -way.normalized() * 0.5 + aside if lie < 0.5 else Vector3(position.x, 0, position.z)
	var hips: int = _bones["Hips"]
	_fall.hips = skeleton.get_bone_pose_position(hips)
	_fall.hips_after = _own_rest[hips].origin
	var low := _low_pose()
	for i in skeleton.get_bone_count():
		_fall.from.append(skeleton.get_bone_pose_rotation(i))
		_fall.knees.append(low.get(i, _fall.from[i]))
	_fall.began = transform
	_fall.gap = position.y + _lowest(basis)
	_lie(on_back)
	for i in skeleton.get_bone_count():
		_fall.to.append(skeleton.get_bone_pose_rotation(i))
		skeleton.set_bone_pose_rotation(i, _fall.from[i])
	skeleton.set_bone_pose_position(hips, _fall.hips)


## Goes on falling. False once it lies still.
func fall_on(delta: float) -> bool:
	_fall.time += delta
	var u := minf(_fall.time / _fall.length, 1.0)
	var limp := smoothstep(0.05, 0.95, u)
	var sag := sin(PI * minf(u * 1.15, 1.0)) * 0.45
	for i in _fall.from.size():
		var turn := _fall.from[i].slerp(_fall.to[i], limp)
		skeleton.set_bone_pose_rotation(i, turn.slerp(_fall.knees[i], sag) if _fall.knees[i] != _fall.from[i] else turn)
	skeleton.set_bone_pose_position(_bones["Hips"], _fall.hips.lerp(_fall.hips_after, limp))
	basis = Basis(_fall.began.basis.get_rotation_quaternion().slerp(_fall.basis.get_rotation_quaternion(), u * u))
	position = _fall.began.origin.lerp(_fall.slide, smoothstep(0.0, 1.0, u))
	position.y = -_lowest(basis) + _fall.gap * (1.0 - u)
	return u < 1.0


## How far the lowest part of the body is from the feet's level, for a body turned like this.
func _lowest(turned: Basis) -> float:
	var low := INF
	var all := _joints_now()
	for i in all.size():
		low = minf(low, (turned * all[i]).y - LYING[i] - (_vest if i == CHEST else 0.0))
	return low


## By joint: how thick the body is around it when it lies on it.
const LYING: Array[float] = [0.125, 0.135, 0.16, 0.09, 0.07, 0.10, 0.07, 0.05, 0.06, 0.09, 0.065, 0.095, 0.06, 0.07, 0.05, 0.06, 0.09, 0.065, 0.095, 0.06, 0.045, 0.045]


## Bones of the legs in a crouch, by number.
func _low_pose() -> Dictionary:
	var found := {}
	var clips := _tree.get_node(_tree.anim_player) as AnimationPlayer
	var low := clips.get_animation("crouch_idle")
	for track in low.get_track_count():
		var bone := String(low.track_get_path(track).get_concatenated_subnames())
		if low.track_get_type(track) == Animation.TYPE_ROTATION_3D and (bone.contains("Leg") or bone.contains("Foot")):
			found[_bones[bone]] = low.rotation_track_interpolate(track, 0.0)
	return found


## The pose of somebody lying on their back or face: loose, and every limb down on the ground.
func _lie(on_back: bool) -> void:
	for i in skeleton.get_bone_count():
		skeleton.set_bone_pose_rotation(i, _own_rest[i].basis.get_rotation_quaternion())
	skeleton.set_bone_pose_position(_bones["Hips"], _own_rest[_bones["Hips"]].origin)
	# turned within the plane it lies in, so nothing leaves the ground
	_swing_bone("LeftUpperArm", Vector3.BACK, 0.15)
	_swing_bone("LeftLowerArm", Vector3.BACK, -0.35)
	_swing_bone("RightUpperArm", Vector3.BACK, -0.3)
	_swing_bone("RightLowerArm", Vector3.BACK, 0.35)
	_swing_bone("RightUpperLeg", Vector3.BACK, 0.20)
	_swing_bone("RightLowerLeg", Vector3.BACK, -0.38)
	_swing_bone("LeftUpperLeg", Vector3.BACK, -0.06)
	_swing_bone("Neck", Vector3.RIGHT, 0.32 if on_back else -0.36 - _vest * 3.0)
	_swing_bone("Head", Vector3.UP, 0.5 if on_back else 1.15)
	var down := Vector3.BACK if on_back else Vector3.FORWARD
	var all := _joints_now()
	var ground := -INF
	for i in 6:
		ground = maxf(ground, all[i].dot(down) + LYING[i] + (_vest if i == CHEST else 0.0))
	for limb: Array in [["LeftUpperArm", 6, 8], ["RightUpperArm", 13, 15], ["LeftUpperLeg", 9, 11], ["RightUpperLeg", 16, 18]]:
		var root: Vector3 = all[limb[1]]
		var old: Vector3 = all[limb[2]] - root
		var length := old.length()
		var deep := clampf(ground - LYING[limb[2]] - root.dot(down), -0.6 * length, 0.6 * length)
		var flat := (old - down * old.dot(down)).normalized()
		_turn_all(limb[0], Quaternion(old.normalized(), (flat * sqrt(length * length - deep * deep) + down * deep).normalized()))
	for side in ["Left", "Right"]: # feet fall outward, and stretch when they lie on their toes
		if on_back:
			_swing_bone(side + "Foot", Vector3.UP, 0.7 if side == "Left" else -0.7)
			_swing_bone(side + "Foot", Vector3.RIGHT, -0.35)
		else:
			_swing_bone(side + "Foot", Vector3.RIGHT, -1.1)


## Turns a bone and all it carries around an axis of the whole body.
func _swing_bone(bone: String, axis: Vector3, angle: float) -> void:
	_turn_all(bone, Quaternion(axis, angle))


func _turn_all(bone: String, turn: Quaternion) -> void:
	var i: int = _bones[bone]
	var above := skeleton.get_bone_global_pose(skeleton.get_bone_parent(i)).basis
	_turn_bone(bone, above, Basis(turn) * skeleton.get_bone_global_pose(i).basis)


# --- wounds ---

## The middle of the body, wherever it lies.
func middle() -> Vector3:
	return skeleton.global_transform * skeleton.get_bone_global_pose(_bones["Chest"]).origin


## Which arm or leg would come off, and where, when it is struck here.
func nearest_cut(at: Vector3) -> String:
	var best := ""
	var nearest := INF
	for cut: String in JOINT_OF:
		var far := at.distance_to(skeleton.global_transform * skeleton.get_bone_global_pose(_bones[JOINT_OF[cut]]).origin)
		if far < nearest:
			nearest = far
			best = cut
	return best


## A place in an open wound that blood comes out of, along its -z.
func marker(cut: String) -> Node3D:
	return skeleton.find_child("Blood_" + cut, true, false) as Node3D


## Takes off all that these cuts separate from the chest; with the waist among them nothing stays. Each piece as {name,
## meshes: with its wounds, at: where they are now, mass, stuff}.
func take_apart(cuts: Array[String]) -> Array[Dictionary]:
	var stays := {} if "Waist" in cuts else {"Torso": true}
	for round in CUTS.size():
		for cut: String in CUTS:
			if not cut in cuts and CUTS[cut].any(func(piece: String) -> bool: return stays.has(piece)):
				for piece: String in CUTS[cut]:
					if stays:
						stays[piece] = true
	var loose := {}
	for cut: String in CUTS:
		for side in 2:
			var piece: String = CUTS[cut][side]
			var cap: MeshInstance3D = _caps["Cap_%s_%s" % [cut, ["Upper", "Lower"][side]]]
			if not stays.has(piece):
				if not loose.has(piece):
					loose[piece] = [_pieces[piece]]
				loose[piece].append(cap)
			elif cut in cuts:
				cap.show()
	var found: Array[Dictionary] = []
	for piece: String in loose:
		if not _pieces[piece].visible: # gone already
			continue
		var kind := piece.trim_prefix("Left").trim_prefix("Right")
		found.append({"name": piece, "meshes": loose[piece], "at": _place_of(loose[piece][0], PIECE_BONE.get(piece, piece)), "mass": PIECE_MASS[kind], "stuff": "flesh"})
		_pieces[piece].hide()
		if piece == "Head":
			for gear: String in HEADGEAR:
				if _pieces.has(gear):
					var all := [_pieces[gear]]
					if gear == "Helmet" and _pieces.has("Visor"):
						all.append(_pieces["Visor"])
					found.append({"name": gear, "meshes": all, "at": _place_of(_pieces[gear], "Head"), "mass": 1.2 if gear == "Helmet" else 0.2, "stuff": HEADGEAR[gear]})
					for one: MeshInstance3D in all:
						one.hide()
	for cap: MeshInstance3D in _caps.values(): # a piece that is gone takes its wounds along
		var parts := String(cap.name).split("_")
		if loose.has(CUTS[parts[1]][0 if parts[2] == "Upper" else 1]):
			cap.hide()
	return found


## Where a mesh would be without its skeleton if it moved with this bone alone.
func _place_of(mesh: MeshInstance3D, bone: String) -> Transform3D:
	return skeleton.global_transform * skeleton.get_bone_global_pose(_bones[bone]) * _bind(mesh.skin, bone)


func _bind(skin: Skin, bone: String) -> Transform3D:
	for i in skin.get_bind_count():
		if skin.get_bind_name(i) == bone or skin.get_bind_name(i) == &"" and skin.get_bind_bone(i) == _bones[bone]:
			return skin.get_bind_pose(i)
	return _own_global_rest(_bones[bone]).affine_inverse()


func _own_global_rest(bone: int) -> Transform3D:
	var up := skeleton.get_bone_parent(bone)
	return _own_rest[bone] if up < 0 else _own_global_rest(up) * _own_rest[bone]


## The clothes get bloody around the spot nearest to this one.
func wound(at: Vector3, wide: float) -> void:
	_read_skin()
	var middle := Vector3.ZERO
	var nearest := INF
	var reach := {} ## by bone: how it sees the wound
	for bone: int in _skins[team]:
		var here := (skeleton.global_transform * skeleton.get_bone_global_pose(bone)).affine_inverse() * at
		reach[bone] = here
		for corner: Vector3 in _skins[team][bone][0]:
			var far := corner.distance_squared_to(here)
			if far < nearest:
				nearest = far
				middle = skeleton.global_transform * skeleton.get_bone_global_pose(bone) * corner
	if nearest > 0.25 * 0.25:
		return
	if _mask == null:
		_mask = Image.create(MASK, MASK, false, Image.FORMAT_R8)
	for bone: int in reach:
		var here := (skeleton.global_transform * skeleton.get_bone_global_pose(bone)).affine_inverse() * middle
		var corners: PackedVector3Array = _skins[team][bone][0]
		var spots: PackedVector2Array = _skins[team][bone][1]
		for i in range(0, corners.size(), 3):
			if (corners[i] + corners[i + 1] + corners[i + 2]).distance_to(here * 3.0) < 3.0 * (wide + corners[i].distance_to(corners[i + 1]) + corners[i].distance_to(corners[i + 2])):
				_paint_wound(here, wide, corners.slice(i, i + 3), spots.slice(i, i + 3))
	if _mask_picture == null:
		_mask_picture = ImageTexture.create_from_image(_mask)
		_show_wounds()
	else:
		_mask_picture.update(_mask)


func _paint_wound(middle: Vector3, wide: float, corners: PackedVector3Array, spots: PackedVector2Array) -> void:
	var a := spots[0] * MASK
	var ab := spots[1] * MASK - a
	var ac := spots[2] * MASK - a
	var area := ab.cross(ac)
	if absf(area) < 0.0001:
		return
	var low := a.min(a + ab).min(a + ac).floor().max(Vector2.ZERO)
	var high := a.max(a + ab).max(a + ac).ceil().min(Vector2.ONE * MASK)
	for y in range(int(low.y), int(high.y)):
		for x in range(int(low.x), int(high.x)):
			var p := Vector2(x + 0.5, y + 0.5) - a
			var u := p.cross(ac) / area
			var v := ab.cross(p) / area
			if u < -0.2 or v < -0.2 or u + v > 1.2:
				continue
			var far := (corners[0] + (corners[1] - corners[0]) * u + (corners[2] - corners[0]) * v).distance_to(middle) / wide + randf_range(-0.22, 0.22)
			if far < 1.0:
				_mask.set_pixel(x, y, Color(maxf(_mask.get_pixel(x, y).r, 1.0 if far < 0.62 else 0.5), 0, 0))


func _show_wounds() -> void:
	if _mask_picture == null:
		return
	var own: ShaderMaterial = _pieces["Torso"].material_override.duplicate()
	own.set_shader_parameter("wounds", _mask_picture)
	for mesh: MeshInstance3D in _pieces.values() + _caps.values():
		mesh.material_override = own


## Every triangle, by the bone it moves with. Once for each figure.
func _read_skin() -> void:
	if _skins.has(team):
		return
	var found := {}
	for mesh: MeshInstance3D in _pieces.values():
		var arrays := mesh.mesh.surface_get_arrays(0)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var spots: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var each := bones.size() / points.size()
		for i in range(0, index.size(), 3):
			var most := index[i] * each
			for k in range(most, index[i] * each + each):
				if weights[k] > weights[most]:
					most = k
			var bind := bones[most]
			var bone := skeleton.find_bone(mesh.skin.get_bind_name(bind)) if mesh.skin.get_bind_name(bind) else mesh.skin.get_bind_bone(bind)
			if not found.has(bone):
				found[bone] = [PackedVector3Array(), PackedVector2Array()]
			for k in 3:
				found[bone][0].append(mesh.skin.get_bind_pose(bind) * points[index[i + k]])
				found[bone][1].append(spots[index[i + k]])
	_skins[team] = found


# --- looks ---

## Blue or red around the arm.
func wear_band(blue: bool) -> void:
	var key := [team, blue]
	if not _looks.has(key):
		var look := _paint(FOLDER + WHO[team], 0.16, 0.6)
		if blue != (team == 0): # the band is painted on, blue for attackers and red for defenders
			look.set_shader_parameter("picture", _repainted(look.get_shader_parameter("picture"), blue))
		_looks[key] = look
	for mesh: MeshInstance3D in _pieces.values() + _caps.values(): # not the gun
		mesh.material_override = _looks[key]
	_show_wounds()


func _repainted(picture: Texture2D, blue: bool) -> Texture2D:
	var image := picture.get_image().duplicate() as Image
	if image.is_compressed():
		image.decompress()
	image.clear_mipmaps()
	var area: Rect2i = BAND[team]
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var old := image.get_pixel(x, y)
			if (old.r > 0.25 and old.r > 2.2 * old.b) if blue else (old.b > 0.3 and old.b > 1.75 * old.r):
				if blue and old.g > 0.3 * old.r: # leather, not the band
					continue
				image.set_pixel(x, y, (BLUE if blue else RED) * (maxf(old.r, old.b) / 0.56))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


static func _paint(file: String, shine: float, bumps: float) -> ShaderMaterial:
	var look := ShaderMaterial.new()
	look.shader = load("res://shaders/weapon.gdshader")
	for pair: Array in [["picture", "_color.png"], ["bumps", "_normal.png"], ["surface", "_orm.png"]]:
		if ResourceLoader.exists(file + pair[1]):
			look.set_shader_parameter(pair[0], load(file + pair[1]))
	look.set_shader_parameter("shine", shine)
	look.set_shader_parameter("bump_strength", bumps)
	return look


func _dress(part: MeshInstance3D) -> void:
	_draw_as_moving(part)
	meshes.append(part)


static func _draw_as_moving(mesh: MeshInstance3D) -> void:
	mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mesh.layers = 1 # not MovingLights.LAYER: those lamps shine by what the viewer has in sight, not by where this one stands


## The light around it, as BakedLight.around() gives it.
func light(color: Color, way: Vector3) -> void:
	var around := Vector3(color.r, color.g, color.b)
	for mesh in meshes:
		mesh.set_instance_shader_parameter(&"around", around)
		mesh.set_instance_shader_parameter(&"around_way", way)


# --- layers ---

## Differences are taken from how the skeleton rests. The figure was made with its arms spread, so it is told to rest
## with the gun raised instead: the first moment of the reload.
func _prepare_clips(clips: AnimationPlayer) -> void:
	var reload_clip := clips.get_animation("reload")
	var still := Animation.new()
	still.length = 0.1
	for track in reload_clip.get_track_count():
		var bone: int = _bones[String(reload_clip.track_get_path(track).get_concatenated_subnames())]
		var rest := skeleton.get_bone_rest(bone)
		var copy := still.add_track(reload_clip.track_get_type(track))
		still.track_set_path(copy, reload_clip.track_get_path(track))
		if reload_clip.track_get_type(track) == Animation.TYPE_ROTATION_3D:
			var turn := reload_clip.rotation_track_interpolate(track, 0.0)
			still.rotation_track_insert_key(copy, 0.0, turn)
			rest.basis = Basis(turn)
		else:
			rest.origin = reload_clip.position_track_interpolate(track, 0.0)
			still.position_track_insert_key(copy, 0.0, rest.origin)
		skeleton.set_bone_rest(bone, rest)
	var made := AnimationLibrary.new()
	made.add_animation("ready", still)
	clips.add_animation_library("made", made)
	# where the left hand is on the gun, all through the reload
	clips.play("reload")
	for i in roundi(_length["reload"] * 30.0) + 1:
		clips.seek(minf(i / 30.0, _length["reload"]), true)
		_reload_hand.append(skeleton.get_bone_global_pose(_bones["RightHand"]).affine_inverse() * skeleton.get_bone_global_pose(_bones["LeftHand"]))
	clips.stop()
	clips.active = false
	_ready_hand = _reload_hand[0]


## Each clip gets a node that jumps to a given time, and one that mixes it over everything before it.
func _layers(clips: AnimationPlayer) -> AnimationNodeBlendTree:
	var tree := AnimationNodeBlendTree.new()
	var below := ""
	for clip in Gait.CLIPS + (["jump", "land", "aim", "fire", "reload"] as Array[String]):
		var top := clip
		if clip == "aim":
			tree.add_node(clip, _aims())
		else:
			var animation := AnimationNodeAnimation.new()
			animation.animation = clip
			tree.add_node(clip, animation)
			if not clip in STILL:
				top = clip + "_at"
				tree.add_node(top, AnimationNodeTimeSeek.new())
				tree.connect_node(top, 0, clip)
		_mixes.append(StringName("parameters/%s_mix/blend_amount" % clip))
		_seeks.append(StringName("parameters/%s_at/seek_request" % clip))
		if below == "":
			below = top
			continue
		var adds := clip in ["aim", "fire", "reload"]
		var mix: AnimationNode = AnimationNodeAdd2.new() if adds else AnimationNodeBlend2.new()
		if adds: # hips and legs go on with what they do
			mix.filter_enabled = true
			var all := clips.get_animation("reload")
			for track in all.get_track_count():
				var bone := String(all.track_get_path(track).get_concatenated_subnames())
				if bone in (HEAD if clip == "aim" else UPPER) or (clip != "aim" and ARMS.any(func(part: String) -> bool: return bone.ends_with(part))):
					mix.set_filter_path(all.track_get_path(track), true)
		tree.add_node(clip + "_mix", mix)
		tree.connect_node(clip + "_mix", 0, below)
		tree.connect_node(clip + "_mix", 1, top)
		below = clip + "_mix"
	tree.connect_node("output", 0, below)
	return tree


func _aims() -> AnimationNodeBlendSpace1D:
	var space := AnimationNodeBlendSpace1D.new()
	space.min_space = -LOOK
	space.max_space = LOOK
	for pair: Array in [["aim_down", -LOOK], ["aim_down_half", -LOOK / 2], ["made/ready", 0.0], ["aim_up_half", LOOK / 2], ["aim_up", LOOK]]:
		var animation := AnimationNodeAnimation.new()
		animation.animation = pair[0]
		space.add_blend_point(animation, pair[1], -1, String(pair[0]).get_file())
	return space
