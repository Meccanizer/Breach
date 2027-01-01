class_name GunModel
extends Node3D
## The gun in hand and the arms holding it, as the player sees them. show_gun() changes to another gun; prepare() loads it ahead of that.
## Plays the clips of the gun's file, all named as in rifle.glb, in layers: standing, walking and sprinting at the bottom, shots on top of that,
## and above all whatever the hands are busy with. Its owner moves the whole gun; this moves hands, fingers and gun parts.
##
## A rule for every weapon: only a shot and the reload of an empty gun may move the bolt (or slide). With a round still in
## the chamber a reload is just a magazine swap. The rule is enforced here: a clip that breaks it has no effect on the bolt.
## The one exception is a gun worked by hand: rounds go in through its open bolt, so every reload opens it.
## A gun whose bolt stays open after the last round has a clip named "locked" that shows it; one without it closes again.
## A gun whose bolt is worked by hand has a clip named "work_bolt". It is played after every shot that leaves a round in the
## magazine, and the gun is not ready before it is over: see needs_bolt. After the last round the bolt waits for the reload.
##
## Hands do not move by themselves in idle, walk and sprint: they stay where they hold the gun, and the first finger lies
## along the guard. It goes to the trigger for aiming and shooting, as a layer of its own.

signal magazine_dropped(at: Transform3D) ## the old magazine leaves the hand
signal case_out(at: Transform3D) ## the bolt is back: a case flies along -Z
signal door_pushed ## the left hand has the lever down

const ARMS := "res://art/rifle/arms" ## pictures of the arms, the same for every gun
const LOOPS: Array[String] = ["idle", "walk", "sprint"]
const TAPS: Array[String] = ["fire", "dry_fire"] ## added on top of what is going on
const WORK := "work_bolt" ## only guns with a hand-worked bolt have it
const LOADS: Array[String] = ["load_start", "load_shell", "load_end", "load_end_empty"] ## only guns that take loose shells have them
const TASKS: Array[String] = [WORK, "reload", "reload_empty", "load_start", "load_shell", "load_end", "load_end_empty", "push_door", "butt", "punch", "lower", "raise"] ## take over from everything below
const ONE_HANDED: Array[String] = [WORK, "reload", "reload_empty", "load_start", "load_shell", "load_end", "load_end_empty", "push_door", "butt", "punch"] ## one hand is off the gun meanwhile
const RACKS := "reload_empty"
const MOVE_BOLT: Array[String] = [RACKS, WORK, "load_end_empty"] ## the only tasks that may move the bolt
const BOLT := "Bolt" ## name of that part in every gun, bolt or slide
const FINGER := "right_index" ## the bones of the finger that shoots
const TO_TRIGGER := 0.045 ## seconds it takes from the guard to the trigger
const OFF_TRIGGER := 0.22 ## and back
const READY := 0.7 ## seconds it stays on the trigger after a shot
const FADE := 0.07 ## seconds for a task to take over
const LET_GO := 0.16 ## and to hand back
const STEADY := 0.95 ## how much of the idle and walking movement aiming takes away. The rest keeps the hands alive

const BRIGHTER := 3.0 ## than loose things in the same light, so that dark steel and sleeves can be read in a dim corridor

var walking := 0.0 ## 0 to 1: share of full walking speed
var sprinting := 0.0 ## 0 to 1
var aim := 0.0 ## 0 to 1
var stride := 0.0 ## full strides walked so far
var head_turn: Vector3: ## how the hands' work turns the head, in radians like a rotation; never more than two degrees. For the camera
	get: return _now.head.basis.get_euler() if _now else Vector3.ZERO
var hand_away: bool: ## a hand is busy with something else than holding the gun: no shooting
	get: return needs_bolt or ONE_HANDED.any(func(clip: String) -> bool: return _tasks[clip].running)
var needs_bolt: bool: ## the bolt still has to be worked after a shot, or is being worked
	get: return _now != null and _now.unworked

var gun: Node3D: ## the model in view
	get: return _now.model if _now else null
var muzzle: Node3D:
	get: return _now.muzzle if _now else null
var torch: Node3D:
	get: return _now.torch if _now else null
var ejector: Node3D:
	get: return _now.ejector if _now else null

var _guns := {} ## WeaponStats: Gun, for every gun shown or prepared so far
var _now: Gun
var _first: WeaponStats ## to show once it is in the tree
var _around := [] ## the last light it was given
var _finger := 0.0 ## 0 along the guard, 1 on the trigger
var _since_shot := INF
var _clock := 0.0
var _tap := {} ## clip: seconds since it began
var _tasks := {} ## clip: Task
var _last_shot := false


## One gun's model with everything needed to play its clips. It stays in the tree when another is in hand, only hidden,
## so changing back costs nothing. Its bolt stays as it was left.
class Gun:
	var stats: WeaponStats
	var model: Node3D
	var tree: AnimationTree
	var head: Node3D
	var muzzle: Node3D
	var torch: Node3D
	var ejector: Node3D
	var magazine: Node3D
	var meshes: Array[MeshInstance3D] = []
	var length := {} ## of each clip, in seconds
	var can_lock := false ## the bolt stays open after the last round
	var by_hand := false ## the bolt is worked by hand after every shot
	var locked := false
	var unworked := false ## and that has not been done yet


class Task:
	var time := 0.0
	var rate := 1.0
	var share := 0.0 ## how much of the picture it has
	var running := false


func _init() -> void:
	for clip in TASKS:
		_tasks[clip] = Task.new()


func _ready() -> void:
	show_gun(_first if _first else WeaponStats.new()) # the rifle, if nobody says anything else


## Puts another gun in the hands. Whatever they were doing is over.
func show_gun(stats: WeaponStats) -> void:
	if not is_node_ready() and not is_inside_tree():
		_first = stats
		return
	prepare(stats)
	if _now == _guns[stats]:
		return
	if _now:
		_now.model.hide()
	_now = _guns[stats]
	_now.model.show()
	move_child(_now.model, 0) # who looks for a part by name finds this gun's
	_tap.clear()
	_since_shot = INF
	_finger = 0.0
	for clip in TASKS:
		_tasks[clip].running = false
		_tasks[clip].share = 0.0
	if _around:
		light(_around)
	advance(0.0)


## Loads a gun's model, so that show_gun() doesn't have to in the middle of a fight.
func prepare(stats: WeaponStats) -> void:
	if _guns.has(stats):
		return
	var made := Gun.new()
	_guns[stats] = made
	made.stats = stats
	made.model = _load_model(stats)
	made.model.hide()
	add_child(made.model)
	_dress(made)
	made.muzzle = made.model.find_child("Muzzle", true, false)
	made.torch = made.model.find_child("Torch", true, false)
	made.ejector = made.model.find_child("Ejector", true, false)
	made.head = made.model.find_child("Head", true, false)
	made.magazine = made.model.find_child("Magazine", true, false)
	var clips: AnimationPlayer = made.model.find_child("AnimationPlayer", true, false)
	for clip in LOOPS + TAPS + TASKS:
		if clips.has_animation(clip):
			made.length[clip] = clips.get_animation(clip).length
	made.can_lock = clips.has_animation("locked")
	made.by_hand = clips.has_animation(WORK)
	_rest_on_the_gun(made.model.find_children("*", "Skeleton3D", true, false)[0], clips)
	made.tree = AnimationTree.new()
	made.tree.tree_root = _layers(made, clips)
	made.tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	made.model.add_child(made.tree)
	made.tree.anim_player = made.tree.get_path_to(clips)
	made.tree.active = true
	made.tree.advance(0.0) # the first time takes long, so it is done here


func _load_model(stats: WeaponStats) -> Node3D:
	return (load(stats.model) as PackedScene).instantiate()


func _process(delta: float) -> void:
	advance(delta)


## was_last: the magazine and the chamber are empty now.
func shoot(was_last := false) -> void:
	_tap["fire"] = 0.0
	_since_shot = 0.0
	_last_shot = was_last
	_now.unworked = _now.by_hand and not was_last


func dry_fire() -> void:
	_tap["dry_fire"] = 0.0
	_since_shot = 0.0


## was_empty: no round in the chamber. Then, and only then, the gun is racked at the end.
func reload(seconds: float, was_empty: bool) -> void:
	_start(RACKS if was_empty else "reload", seconds)


## One step of putting in loose shells: one of LOADS. A gun without these movements works its bolt at the end, if it has one.
func load_shells(clip: String, seconds: float) -> void:
	if _now.length.has(clip):
		_start(clip, seconds)
	elif clip == "load_end_empty" and _now.by_hand:
		_start(WORK, seconds)


## How long a reload takes at the speed it was made for.
func reload_length(was_empty: bool) -> float:
	return _now.length[RACKS if was_empty else "reload"]


func stop_reload() -> void:
	_tasks["reload"].running = false
	_tasks[RACKS].running = false


## The left hand presses a door's lever down and pushes. Does nothing while that hand is busy.
func push_door() -> void:
	if not hand_away:
		_start("push_door", _now.length["push_door"])


## A blow with the butt, or a punch. False when the model has no movement for it.
func strike(clip: String, seconds: float) -> bool:
	if _now.length.has(clip):
		_start(clip, seconds)
		return true
	return false


## Brings the gun up from below.
func raise(seconds: float) -> void:
	_start("raise", seconds)
	_tasks["raise"].share = 1.0


## Drops the gun out of view. It stays there until raised.
func lower(seconds: float) -> void:
	_start("lower", seconds)


func advance(delta: float) -> void:
	if _now == null:
		return
	_clock += delta
	_seek("idle", fposmod(_clock, _now.length["idle"]))
	for clip: String in ["walk", "sprint"]:
		_seek(clip, fposmod(stride, 1.0) * _now.length[clip])
	_mix("walk", clampf(walking, 0.0, 1.0))
	_mix("sprint", clampf(sprinting, 0.0, 1.0))
	_mix("RESET", STEADY * smoothstep(0.0, 1.0, aim))
	_since_shot += delta
	var wanted := aim > 0.3 or _since_shot < READY
	_finger = move_toward(_finger, 1.0 if wanted else 0.0, delta / (TO_TRIGGER if wanted else OFF_TRIGGER))
	_mix("finger", smoothstep(0.0, 1.0, _finger))
	var news: Array[String] = []
	for clip in TAPS:
		var before: float = _tap.get(clip, INF)
		var now := before + delta
		_tap[clip] = now
		_seek(clip, minf(now, _now.length[clip]))
		_mix(clip, 1.0 if now < _now.length[clip] else 0.0)
		news.append_array(_news(clip, before, now))
	if _now.can_lock:
		_now.locked = _now.locked or _last_shot and news.has("case_out")
		_mix("locked", 1.0 if _now.locked else 0.0)
	if _now.unworked and not TASKS.any(func(clip: String) -> bool: return _tasks[clip].running):
		_start(WORK, minf(_now.length[WORK], 60.0 / _now.stats.rounds_per_minute)) # in time for the next shot
	for clip in TASKS:
		if not _now.length.has(clip):
			continue
		var task: Task = _tasks[clip]
		if task.running:
			var before := task.time
			task.time += delta * task.rate
			news.append_array(_news(clip, before, task.time))
			if task.time >= _now.length[clip] and clip != "lower":
				task.running = false
				if clip == RACKS:
					_now.locked = false
				if clip == WORK:
					_now.unworked = false
		task.share = move_toward(task.share, 1.0 if task.running else 0.0, delta / (FADE if task.running else LET_GO))
		_seek(clip, minf(task.time, _now.length[clip]))
		_mix(clip, smoothstep(0.0, 1.0, task.share))
	_now.tree.advance(delta)
	for what in news:
		match what:
			"case_out": case_out.emit(ejector.global_transform)
			"magazine_dropped": magazine_dropped.emit(_now.magazine.global_transform)
			_: emit_signal(what)


## What a clip has to tell between two times, as WeaponStats.moments has it.
func _news(clip: String, before: float, now: float) -> Array[String]:
	var out: Array[String] = []
	var moments: Dictionary = _now.stats.moments.get(clip, {})
	for what: String in moments:
		if before < moments[what] and now >= moments[what]:
			out.append(what)
	return out


func _start(clip: String, seconds: float) -> void:
	for other in TASKS:
		_tasks[other].running = false
	var task: Task = _tasks[clip]
	task.time = 0.0
	task.rate = _now.length[clip] / maxf(seconds, 0.01)
	task.running = true


func _seek(clip: String, time: float) -> void:
	_now.tree.set("parameters/%s_at/seek_request" % clip, time)


func _mix(clip: String, share: float) -> void:
	_now.tree.set("parameters/%s_mix/%s" % [clip, "add_amount" if clip in TAPS else "blend_amount"], share)


## Each clip gets a node that jumps to a given time, and one that mixes it over everything before it.
func _layers(made: Gun, clips: AnimationPlayer) -> AnimationNodeBlendTree:
	var tree := AnimationNodeBlendTree.new()
	var below := ""
	for clip in LOOPS + ["RESET", "finger"] + TAPS + (["locked"] if made.can_lock else []) + TASKS.filter(func(task: String) -> bool: return made.length.has(task)):
		var animation := AnimationNodeAnimation.new()
		animation.animation = "RESET" if clip == "finger" else clip
		tree.add_node(clip, animation)
		var top: String = clip
		if not clip in ["RESET", "finger", "locked"]: # these are single poses
			top = clip + "_at"
			tree.add_node(top, AnimationNodeTimeSeek.new())
			tree.connect_node(top, 0, clip)
		if below == "":
			below = top
			continue
		var mix: AnimationNode = AnimationNodeAdd2.new() if clip in TAPS else AnimationNodeBlend2.new()
		if clip == "locked":
			_limit(mix, clips.get_animation(clip), _is_bolt)
		elif clip == "finger":
			_limit(mix, clips.get_animation("RESET"), func(path: NodePath) -> bool: return path.get_concatenated_subnames().begins_with(FINGER))
		elif clip in TASKS and not clip in MOVE_BOLT and not (clip == "reload" and made.by_hand):
			_limit(mix, clips.get_animation(clip), func(path: NodePath) -> bool: return not _is_bolt(path))
		tree.add_node(clip + "_mix", mix)
		tree.connect_node(clip + "_mix", 0, below)
		tree.connect_node(clip + "_mix", 1, top)
		below = clip + "_mix"
	tree.connect_node("output", 0, below)
	return tree


## Lets a clip move only some of its bones and parts.
func _limit(mix: AnimationNode, clip: Animation, may_move: Callable) -> void:
	mix.filter_enabled = true
	for track in clip.get_track_count():
		var path := clip.track_get_path(track)
		mix.set_filter_path(path, may_move.call(path))


func _is_bolt(path: NodePath) -> bool:
	return path.get_subname_count() == 0 and path.get_name(path.get_name_count() - 1) == BOLT


## Shots are added as a difference to the skeleton's rest pose. The mesh was made with open hands, so without this
## every shot would close the fingers a second time.
func _rest_on_the_gun(skeleton: Skeleton3D, clips: AnimationPlayer) -> void:
	var hold := clips.get_animation("RESET")
	for track in hold.get_track_count():
		var bone := skeleton.find_bone(hold.track_get_path(track).get_concatenated_subnames())
		if bone < 0:
			continue
		var rest := skeleton.get_bone_rest(bone)
		if hold.track_get_type(track) == Animation.TYPE_ROTATION_3D:
			rest.basis = Basis(hold.rotation_track_interpolate(track, 0.0))
		elif hold.track_get_type(track) == Animation.TYPE_POSITION_3D:
			rest.origin = hold.position_track_interpolate(track, 0.0)
		skeleton.set_bone_rest(bone, rest)


## The light around it, as BakedLight.around() gives it. The lamps in sight come on top, see MovingLights.
func light(around: Array) -> void:
	_around = around
	var color: Color = around[0]
	for mesh in _now.meshes:
		mesh.set_instance_shader_parameter("around", Vector3(color.r, color.g, color.b) * BRIGHTER)
		mesh.set_instance_shader_parameter("around_way", around[1])


func _dress(made: Gun) -> void:
	var looks := {}
	for part: String in ["Rifle", "Arms"]:
		var file := ARMS if part == "Arms" else made.stats.model.get_basename()
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/weapon.gdshader")
		m.set_shader_parameter("picture", load(file + "_color.png"))
		m.set_shader_parameter("bumps", load(file + "_normal.png"))
		m.set_shader_parameter("surface", load(file + "_orm.png"))
		m.set_shader_parameter("shine", 0.5 if part == "Rifle" else 0.12)
		m.set_shader_parameter("bump_strength", 0.55)
		looks[part] = m if part == "Arms" or made.stats.gun < 0 else preload("res://scripts/gun_look.gd").of(made.stats.model)
	for mesh: MeshInstance3D in made.model.find_children("*", "MeshInstance3D", true, false):
		if made.stats.gun < 0 and mesh.name != "Arms": # bare hands
			mesh.hide()
			continue
		made.meshes.append(mesh)
		mesh.material_override = looks["Arms" if mesh.name == "Arms" else "Rifle"]
		mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED # see light()
		mesh.layers = MovingLights.LAYER
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # it would shade the player's own view
