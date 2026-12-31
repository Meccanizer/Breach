class_name PropEffects
extends Node3D
## What happens when a prop is used: water runs, gas burns, the television shows a test card, a piano sounds.
## Parts of furniture name their effect, see docs/props.md. To add one, give it a line in KINDS.
## Everything follows its thing and ends when it is shut off, or when the part or the thing breaks.

## look: a function below that builds what one sees. sound: goes on as long as it runs, start: once at the beginning, both from
## PropSounds, one name or several to choose from. loud: decibels. stays: until it is shut off, otherwise it lasts so many seconds.
## fade: seconds to come and go. light: [color, energy, range]. after: what comes when it breaks, from AFTER.
## moves: a function that moves the part itself; used again meanwhile, it just goes on longer.
## carried: when one of these parts of the thing breaks, it is broken too.
const KINDS := {
	"tap": {"look": "_stream", "stays": true, "sound": "water", "loud": -17.0, "after": "leak", "carried": ["spout", "sink", "basin"], "alone": true},
	"shower": {"look": "_shower", "stays": true, "sound": "water", "loud": -13.0, "after": "leak", "alone": true},
	"flush": {"look": "_flush", "lasts": 3.2, "start": "flush", "loud": -11.0, "fade": 0.5, "after": "leak", "carried": ["tank", "bowl"]},
	"burner": {"look": "_burner", "stays": true, "sound": "gas", "start": "light", "loud": -25.0, "fade": 0.18, "light": [Color(0.35, 0.55, 1.0), 0.16, 1.3]},
	"heater": {"look": "_pilot", "stays": true, "sound": "gas", "start": "light", "loud": -22.0, "fade": 0.18, "light": [Color(0.35, 0.55, 1.0), 0.07, 1.0]},
	"tv": {"look": "_screen", "stays": true, "sound": "hum", "loud": -30.0, "fade": 0.55, "light": [Color(0.55, 0.74, 1.0), 0.55, 3.2], "after": "sparks", "carried": ["screen", "tv"]},
	"radio": {"look": "_dial", "stays": true, "sound": "waltz", "start": "clunk", "loud": -19.0, "fade": 0.3},
	"piano": {"lasts": 3.2, "start": ["piano_1", "piano_2", "piano_3", "piano_4"], "loud": -12.0},
	"phone": {"stays": true, "sound": "dial", "start": "clunk", "loud": -30.0},
	"washer": {"look": "_drum", "stays": true, "sound": "washer", "start": "clunk", "loud": -17.0, "fade": 0.4, "shut": "door"},
	"alarm": {"stays": true, "sound": "alarm", "loud": -21.0},
	"sewing": {"lasts": 1.5, "start": "sewing", "loud": -19.0},
	"swing": {"moves": "_swing", "lasts": 11.0, "sound": "creak", "loud": -24.0},
	"power": {"lasts": 0.4, "start": "clunk", "loud": -12.0, "sparks": 5},
}
## Other names for the same.
const SAME := {"washing_machine": "washer", "telephone": "phone", "alarm_clock": "alarm", "sink": "tap", "stove": "burner", "television": "tv", "fuse_box": "power"}
## What a broken thing does for some seconds.
const AFTER := {
	"leak": {"look": "_leak", "lasts": 7.0, "sound": "water", "loud": -11.0, "fade": 1.2},
	"sparks": {"look": "", "lasts": 1.3, "start": "sparks", "loud": -10.0, "sparks": 16},
}
const MOST := 32 ## at a time; the oldest is shut off for a new one
const LIGHTS := 4 ## the nearest ones shine
const SHADOWS := 2 ## and the first of them cast shadows, or they would shine through walls
const VOICES := 8 ## and the nearest ones are heard
const HEARD := 11.0 ## meters
const SEEN := 28.0 ## meters
const SWING := 2.4 ## seconds there and back
const DIALS := {"radio": Vector3(0.09, 0.145, 0.055)} ## where a radio has a scale that lights up
const DEEPEST := 6.0 ## meters water falls
const SCREEN := Vector2(0.44, 0.41) ## of a television without a part called "screen"
## Letters for the test card, 5 pixels high.
const LETTERS := {"П": "####,#..#,#..#,#..#,#..#", "Р": "###.,#..#,###.,#...,#...", "О": ".##.,#..#,#..#,#..#,.##.", "Ф": ".###.,#.#.#,#.#.#,.###.,..#..",
	"И": "#..#,#..#,#.##,##.#,#..#", "Л": ".###,.#.#,.#.#,.#.#,#..#", "А": ".##.,#..#,####,#..#,#..#", "К": "#..#,#.#.,##..,#.#.,#..#", "Т": "###,.#.,.#.,.#.,.#."}


class Run:
	var kind := ""
	var facts := {}
	var thing: Node3D
	var place: Transform3D ## of the thing, kept for when it is gone
	var spot := Vector3.ZERO ## in the thing's coordinates
	var by := {} ## the parts that keep it on; two taps have one spout
	var needs: Array = []
	var stand: Node3D
	var looks: Array[GeometryInstance3D] = []
	var light: Light3D
	var voice: AudioStreamPlayer3D
	var path_db := 0.0
	var voice_boost := 0.0
	var waiting := [] ## for its sounds: [name, loops]
	var strength := 0.0
	var turn := 0.0 ## for what swings: where it is, and how far it goes
	var reach := 0.0
	var on := true
	var left := INF ## seconds
	var fall := 0.2 ## meters below the spot where its water lands
	var lift := 0.0 ## so it is not in the ground when the thing lies on it
	var wet := false
	var upright := false ## stays upright however the thing lies
	var free := false ## goes on without its thing


@export var world: GameWorld
@export var props: Props
@export var particles: Particles

@onready var _sounds := get_node_or_null("../Sounds") as Sounds
var _runs: Array[Run] = []
var _paints := {} ## by shader
var _shapes := {} ## by name
var _tick := 0
var _since := 0.0

static var _surfaces := {} ## by mesh: its triangles, to find where water lands on it


func _ready() -> void:
	top_level = true
	for name: String in ["water_stream", "water_drops", "flames", "tv_picture", "washing", "glow"]:
		var paint := ShaderMaterial.new()
		paint.shader = load("res://shaders/%s.gdshader" % name)
		_paints[name] = paint
	_paints.tv_picture.set_shader_parameter("card", make_card())
	_paints.glow.set_shader_parameter("tint", Color(1.0, 0.72, 0.34))
	_shapes = {"water_stream": _card(Vector2(-0.5, -1), Vector2(0.5, 0)), "water_drops": _drops(80), "flames": _ring_of_cards(12), "tv_picture": _bulge(),
		"washing": _card(Vector2(-0.5, -0.5), Vector2(0.5, 0.5)), "glow": _card(Vector2(-0.5, -0.5), Vector2(0.5, 0.5))}
	for name: String in _paints:
		WarmUp.prepare(_shapes[name], _paints[name])
	var screen := Furniture.part_mesh("tv_stand", "screen")
	if screen:
		WarmUp.prepare(screen, _paints.tv_picture)
	_rehearse.call_deferred()
	PropSounds.begin()
	if props:
		props.used.connect(_on_used)
		props.part_broken.connect(_on_part_broken)
		props.fell_apart.connect(_on_fell_apart)
		_know_the_sinks.call_deferred()


func _exit_tree() -> void:
	PropSounds.finish()


## A round light with shadows is something new to Godot too, so one is on, hardly to be seen, while everything warms up.
func _rehearse() -> void:
	var warm_up := get_parent().get_node_or_null("WarmUp") as WarmUp
	if warm_up == null or not WarmUp.is_needed():
		return
	var light := OmniLight3D.new()
	light.shadow_enabled = true
	light.light_energy = 0.01
	light.omni_range = 4
	light.light_bake_mode = Light3D.BAKE_DISABLED
	add_child(light)
	light.global_position = warm_up.player.camera.global_position
	warm_up.done.connect(light.queue_free)


func materials() -> Array:
	return _paints.values()


func count() -> int:
	return _runs.size()


func runs() -> Array[Run]:
	return _runs


func is_on(thing: Node3D, part: String) -> bool:
	return _find(thing, part) != null


## Where this part's effect is right now.
func place_of(thing: Node3D, part: String) -> Vector3:
	var run := _find(thing, part)
	return run.stand.global_position if run else Vector3.INF


## The line in KINDS that an effect's name means, or "" for one nobody has made yet.
static func kind_of(effect: String) -> String:
	var name: String = SAME.get(effect, effect)
	return name if KINDS.has(name) else ""


## The sounds of a kind: what is "start" or "sound".
static func names_of(facts: Dictionary, what: String) -> Array:
	var names: Variant = facts.get(what, [])
	return names if names is Array else [names]


func _find(thing: Node3D, part: String) -> Run:
	for run in _runs:
		if run.on and run.thing == thing and run.by.has(part):
			return run
	return null


static func _about(thing: Node3D, part: String) -> Dictionary:
	return Furniture.parts(thing.get_meta("kind", "")).get(part, {})


# --- on and off ---

func _on_used(thing: Node3D, part: String, on: bool) -> void:
	var about := _about(thing, part)
	var kind := kind_of(about.get("effect", ""))
	if kind == "":
		return
	var before := _find(thing, part)
	if before and (not on or about.get("use", []).size() < 2 and before.left == INF): # a single word switches both ways
		_shut(before, part)
		return
	if not on:
		return
	if before and before.facts.has("moves"):
		before.left = before.facts.lasts
		_take_over(before, part)
		return
	if before: # once more from the beginning
		_end(before)
	var spot := _spot(thing, part, about)
	for run in _runs:
		if run.on and run.thing == thing and run.kind == kind and run.spot.is_equal_approx(spot):
			run.by[part] = true
			return
	var run := _start(kind, KINDS[kind], thing, spot)
	run.by[part] = true
	if run.facts.has("moves"):
		_take_over(run, part)
	run.needs = KINDS[kind].get("carried", []).filter(func(name: String) -> bool: return Furniture.parts(thing.get_meta("kind", "")).has(name))


func _spot(thing: Node3D, part: String, about: Dictionary) -> Vector3:
	if about.has("spot"):
		return Furniture._point(about.spot)
	var state := props.state_of(thing)
	return thing.to_local(props._middle(state, part)) if state else Vector3.ZERO


func _start(kind: String, facts: Dictionary, thing: Node3D, spot: Vector3) -> Run:
	if _runs.size() >= MOST:
		_forget(_runs[0])
		_end(_runs[0])
	var run := Run.new()
	run.kind = kind
	run.facts = facts
	run.thing = thing
	run.place = thing.global_transform
	run.spot = spot
	run.left = facts.get("lasts", INF)
	run.stand = Node3D.new()
	run.stand.name = kind.capitalize()
	add_child(run.stand)
	_runs.append(run)
	if facts.get("look", "") != "":
		call(facts.look, run)
	if facts.has("light") and run.light == null:
		_shine(run, OmniLight3D.new())
	for what: String in ["start", "sound"]:
		var names := names_of(run.facts, what)
		if names:
			run.waiting.append([names.pick_random(), what == "sound"])
	if facts.has("sparks") and particles:
		var at := thing.global_transform * spot
		particles._sparks(at, thing.global_basis.z, facts.sparks, 3.5, particles._ground(at))
	_follow(run)
	_land(run)
	_show(run)
	_share()
	return run


## One of its parts is shut off or gone. It ends with the last one.
func _shut(run: Run, part: String) -> void:
	run.by.erase(part)
	if run.by.is_empty():
		run.on = false


## Broken: over at once.
func _cut(run: Run) -> void:
	run.on = false
	run.strength = 0.0
	for look in run.looks:
		look.hide()


## Shut off by something else than the hand, so the next press has to start it again.
func _forget(run: Run) -> void:
	run.on = false
	if is_instance_valid(run.thing):
		for part: String in run.by:
			if run.thing.has_meta("on_" + part):
				run.thing.set_meta("on_" + part, false)


func _end(run: Run) -> void:
	_runs.erase(run)
	run.stand.queue_free()
	remove_child(run.stand)


# --- broken ---

func _on_part_broken(thing: Node3D, part: String, _at: Vector3) -> void:
	for run in _runs:
		if run.thing != thing or run.free:
			continue
		if part in run.needs:
			_cut(run)
		elif run.by.has(part):
			_shut(run, part)
			if not run.on:
				_cut(run)
	var all := Furniture.parts(thing.get_meta("kind", ""))
	for name: String in all:
		var facts: Dictionary = KINDS.get(kind_of(all[name].get("effect", "")), {})
		if facts.has("after"):
			var carries: bool = part in facts.get("carried", [])
			if carries or name == part and facts.get("alone", false):
				_ruin(thing, name, facts.after, carries and part != "spout")
				return


func _on_fell_apart(thing: Node3D, _at: Vector3) -> void:
	for run in _runs:
		if run.thing == thing and not run.free:
			_cut(run)
	var all := Furniture.parts(thing.get_meta("kind", ""))
	for name: String in all:
		var facts: Dictionary = KINDS.get(kind_of(all[name].get("effect", "")), {})
		if facts.has("after"):
			_ruin(thing, name, facts.after, true)


## Water sprays or sparks fly, once for each kind of ruin. torn_off: only the pipe in the wall is left.
func _ruin(thing: Node3D, part: String, after: String, torn_off: bool) -> void:
	if thing.has_meta("ruin_" + after):
		return
	thing.set_meta("ruin_" + after, true)
	var kind: String = thing.get_meta("kind", "")
	var spot := _spot(thing, part, _about(thing, part))
	if after == "leak":
		var size := Furniture.size_of(kind)
		if torn_off:
			spot = Vector3(0, -0.12, 0.05) if kind in Furniture.ON_WALL else Vector3(spot.x, 0.32, -size.z / 2 + 0.06)
		elif props.state_of(thing) and props.state_of(thing).shapes.has(part):
			spot = thing.to_local(props._middle(props.state_of(thing), part))
	var run := _start(after, AFTER[after], thing, spot)
	run.free = true
	if after == "leak":
		var jet := thing.global_basis * (Vector3(0, 0.5, 1.5) if torn_off else Vector3(0, 2.4, 0.25))
		run.looks[0].set_instance_shader_parameter("jet", jet)


# --- while it runs ---

func _process(delta: float) -> void:
	_since += delta
	for run: Run in _runs.duplicate():
		run.left -= delta
		if run.left <= 0:
			run.on = false
		run.strength = move_toward(run.strength, 1.0 if run.on else 0.0, delta / float(run.facts.get("fade", 0.15)))
		if not run.on and run.strength <= 0 and not _rings_on(run):
			_end(run)
			continue
		_follow(run)
		_show(run)
		_sound(run)


## A piano or a flushed toilet is heard a little longer than it is seen.
func _rings_on(run: Run) -> bool:
	return run.facts.has("lasts") and run.left > -4.0 and run.voice != null and run.voice.playing and run.voice.stream.loop_mode == AudioStreamWAV.LOOP_DISABLED


func _physics_process(delta: float) -> void:
	_tick += 1
	for i in range(_runs.size() - 1, -1, -1):
		var run := _runs[i]
		if run.on and not run.free and not _is_whole(run):
			run.on = false
		if run.on and run.facts.has("moves"):
			call(run.facts.moves, run, delta)
		if (_tick + i) % 6 == 0:
			_land(run)
	if _tick % 12 == 0:
		_share()


## Whether everything it needs is still there. Parts can go without a word, when what is left of a thing splits up.
func _is_whole(run: Run) -> bool:
	if not is_instance_valid(run.thing) or run.thing.is_queued_for_deletion():
		return false
	var state := props.state_of(run.thing)
	if state == null or not run.needs.all(func(part: String) -> bool: return state.parts.has(part)):
		return false
	for part: String in run.by.keys():
		if not state.parts.has(part):
			run.by.erase(part)
	if run.facts.has("shut") and state.goal.get(run.facts.shut, 0.0) > 0.5: # not with an open door
		_forget(run)
	return not run.by.is_empty()


## Props would swing it open like a door and leave it there.
func _take_over(run: Run, part: String) -> void:
	var state := props.state_of(run.thing)
	if state and state.goal.has(part):
		state.goal[part] = 0.0
		state.turned[part] = 0.0


## There and back, less far each time.
func _swing(run: Run, delta: float) -> void:
	var state := props.state_of(run.thing)
	run.turn += delta * TAU / SWING
	run.reach = lerpf(run.reach, pow(clampf(run.left / float(run.facts.lasts), 0.0, 1.0), 1.4), minf(delta * 2.0, 1.0)) if run.left > 0.4 else move_toward(run.reach, 0.0, delta * 0.3)
	for part: String in run.by:
		if not state.rest.has(part):
			continue
		var way := Props.moved_by(state.parts[part].moves, sin(run.turn) * run.reach)
		for node: Node3D in state.rest[part]:
			node.transform = way * state.rest[part][node]
	props._follow(state)


func _follow(run: Run) -> void:
	if is_instance_valid(run.thing) and not run.thing.is_queued_for_deletion():
		run.place = run.thing.global_transform
	var at := run.place * run.spot + Vector3.UP * run.lift
	run.stand.global_transform = Transform3D(Basis() if run.upright else run.place.basis.orthonormalized(), at)


func _show(run: Run) -> void:
	for look in run.looks:
		look.set_instance_shader_parameter("strength", run.strength * (0.7 if run.kind == "tap" and run.by.size() == 1 else 1.0))
	if run.light:
		var flicker := 1.0
		if run.kind == "tv":
			flicker = 0.92 + 0.08 * sin(floorf(_since * 9.0) * 2.4 + run.stand.get_instance_id() % 7)
		run.light.light_energy = run.facts.light[1] * run.strength * flicker


## Finds what the water lands on, and how bright it is there.
func _land(run: Run) -> void:
	var thing := run.thing if is_instance_valid(run.thing) and not run.thing.is_queued_for_deletion() else null
	var from := run.place * run.spot
	run.lift = 0.0
	if run.looks and world:
		var light := world.light_at(from)
		for look in run.looks:
			look.set_instance_shader_parameter("around", Vector3(light.r, light.g, light.b))
	if not run.wet:
		return
	if run.place.basis.y.y < 0.7: # a thing that fell on its tap: the water comes out from under it
		var under := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from + Vector3.UP * 0.3, from + Vector3.DOWN * 0.02, 1, [thing.get_rid()] if thing is CollisionObject3D else []))
		run.lift = under.position.y - from.y + 0.02 if under else 0.0
		from.y += run.lift
	var ray := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * DEEPEST, 1 | Props.SMALL)
	if thing is CollisionObject3D:
		ray.exclude = [thing.get_rid()] # its boxes are too rough for the hollow of a sink
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	run.fall = from.y - hit.position.y if hit else DEEPEST
	if thing and not run.free:
		for mesh: Node in thing.get_children():
			if mesh is MeshInstance3D and mesh.mesh:
				run.fall = minf(run.fall, _drop_onto(mesh, from))
	for look in run.looks:
		look.set_instance_shader_parameter("fall", run.fall)
	if run.looks.size() > 1: # rings and drops where the stream ends
		run.looks[1].position.y = -run.fall
		run.looks[1].set_instance_shader_parameter("fall", 0.0)


static func _drop_onto(node: MeshInstance3D, from: Vector3) -> float:
	var back := node.global_transform.affine_inverse()
	var hit := _surface(node.mesh).intersect_ray(back * from, (back.basis * Vector3.DOWN).normalized())
	return from.y - (node.global_transform * (hit.position as Vector3)).y if hit else INF


static func _surface(mesh: Mesh) -> TriangleMesh:
	if not _surfaces.has(mesh):
		_surfaces[mesh] = mesh.generate_triangle_mesh()
	return _surfaces[mesh]


## So the first tap opens without a hitch.
func _know_the_sinks() -> void:
	for thing: Node3D in get_tree().get_nodes_in_group(Props.GROUP):
		for part: Dictionary in Furniture.parts(thing.get_meta("kind", "")).values():
			if kind_of(part.get("effect", "")) in ["tap", "shower"]:
				for mesh: Node in thing.get_children():
					if mesh is MeshInstance3D and mesh.mesh:
						_surface(mesh.mesh)
				break


## Only the nearest shine and are heard. Flames on one stove share a light.
func _share() -> void:
	var camera := get_viewport().get_camera_3d()
	var eye := _sounds.ear() if _sounds else (camera.global_position if camera else global_position)
	var near := _runs.duplicate()
	near.sort_custom(func(a: Run, b: Run) -> bool: return a.stand.global_position.distance_squared_to(eye) < b.stand.global_position.distance_squared_to(eye))
	var lit := 0
	var heard := 0
	var stoves := {}
	for run: Run in near:
		var away := run.stand.global_position.distance_to(eye)
		if run.light:
			run.light.visible = lit < LIGHTS and away < SEEN and not (run.kind == "burner" and stoves.has(run.thing))
			run.light.shadow_enabled = lit < SHADOWS
			lit += int(run.light.visible)
			stoves[run.thing] = true
		if run.voice:
			var loud := heard < VOICES and away < HEARD
			heard += int(loud)
			run.voice.stream_paused = not loud
			if loud and _sounds:
				_sound_path(run)


func _sound_path(run: Run) -> void:
	var gain := _sound_gain(run)
	_sounds.spatialize(run.voice, gain)
	run.path_db = run.voice.volume_db - gain


func _sound_gain(run: Run) -> float:
	var gain: float = run.facts.get("loud", -18.0)
	if run.voice.stream and run.voice.stream.loop_mode != AudioStreamWAV.LOOP_DISABLED:
		return gain + linear_to_db(maxf(run.strength, 0.01))
	return gain + run.voice_boost


## Plays what waits for it, one after the other. The first sounds may still be in the making.
func _sound(run: Run) -> void:
	if run.voice and run.voice.playing and run.voice.stream.loop_mode != AudioStreamWAV.LOOP_DISABLED:
		run.voice.volume_db = _sound_gain(run) + run.path_db
		run.voice.max_db = clampf(run.voice.volume_db, -24.0, 6.0)
	if run.waiting.is_empty() or not run.on or not PropSounds.are_made() or run.voice and run.voice.playing:
		return
	if run.voice == null:
		run.voice = AudioStreamPlayer3D.new()
		run.voice.unit_size = 2.0
		run.voice.max_distance = HEARD
		run.voice.volume_db = run.facts.get("loud", -18.0)
		Sounds.configure_voice(run.voice)
		run.voice.bus = &"Effects"
		run.stand.add_child(run.voice)
	var next: Array = run.waiting.pop_front()
	run.voice.stream = PropSounds.wave(next[0])
	run.voice_boost = 8.0 if next[0] == "light" else 0.0
	_share()
	run.voice.volume_db = _sound_gain(run) + run.path_db
	run.voice.play()


# --- how each one looks ---

func _add(run: Run, name: String, mesh: Mesh = null) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh if mesh else _shapes[name]
	node.material_override = _paints[name]
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visibility_range_end = SEEN
	node.extra_cull_margin = 0.5 # the shaders move things about
	run.stand.add_child(node)
	run.looks.append(node)
	return node


func _shine(run: Run, light: Light3D) -> void:
	light.light_color = run.facts.light[0]
	light.light_energy = 0
	light.light_bake_mode = Light3D.BAKE_DISABLED
	light.set("spot_range" if light is SpotLight3D else "omni_range", run.facts.light[2])
	light.position = Vector3(0, 0.05, 0)
	light.visible = false # until _share
	run.light = light
	run.stand.add_child(light)


func _stream(run: Run) -> void:
	run.wet = true
	run.upright = true
	_add(run, "water_stream").extra_cull_margin = DEEPEST
	var splash := _add(run, "water_drops")
	splash.set_instance_shader_parameter("jet", Vector3(0, 0.55, 0))
	splash.set_instance_shader_parameter("spread", 0.32)
	splash.set_instance_shader_parameter("share", 0.15)
	splash.set_instance_shader_parameter("wide", 0.035)


func _shower(run: Run) -> void:
	run.wet = true
	run.upright = true
	var rain := _add(run, "water_drops")
	rain.extra_cull_margin = DEEPEST
	rain.set_instance_shader_parameter("jet", Vector3(0, -1.2, 0))
	rain.set_instance_shader_parameter("spread", 0.35)
	rain.set_instance_shader_parameter("share", 0.6)
	rain.set_instance_shader_parameter("wide", 0.16)


func _leak(run: Run) -> void:
	run.wet = true
	run.upright = true
	var spray := _add(run, "water_drops")
	spray.extra_cull_margin = DEEPEST
	spray.set_instance_shader_parameter("spread", 0.55)
	spray.set_instance_shader_parameter("big", 1.7)
	spray.set_instance_shader_parameter("wide", 0.09)


func _flush(run: Run) -> void:
	var water := _add(run, "water_drops")
	water.set_instance_shader_parameter("jet", Vector3(0, 0.5, 0))
	water.set_instance_shader_parameter("spread", 0.35)
	water.set_instance_shader_parameter("share", 0.18)
	water.set_instance_shader_parameter("swirl", 1.0)
	water.set_instance_shader_parameter("wide", 0.085)


func _burner(run: Run) -> void:
	_add(run, "flames")


## The small flames behind the window of a water heater.
func _pilot(run: Run) -> void:
	var flames := _add(run, "flames")
	flames.scale = Vector3(1.4, 1, 0.1) # a row rather than a ring
	flames.position = Vector3(0, -0.012, 0.004)
	flames.set_instance_shader_parameter("ring", 0.013)
	flames.set_instance_shader_parameter("high", 0.022)


func _screen(run: Run) -> void:
	var glass := Furniture.part_mesh(run.thing.get_meta("kind", ""), "screen")
	var picture := _add(run, "tv_picture", glass)
	var box := picture.mesh.get_aabb()
	if glass: # drawn where the real screen is, whose mesh knows its place in the thing
		picture.position = -run.spot
	picture.set_instance_shader_parameter("frame", Vector4(box.position.x, box.position.y, box.size.x, box.size.y))
	var is_empty := randf() < 0.4 # nothing on the air
	picture.set_instance_shader_parameter("snow", 1.0 if is_empty else 0.0)
	if is_empty:
		run.facts = run.facts.merged({"sound": "snow", "loud": -33.0}, true)
	var beam := SpotLight3D.new() # none of it goes backwards
	beam.spot_angle = 78
	beam.spot_attenuation = 0.8
	_shine(run, beam)
	beam.transform = Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, 0.01))
	beam.add_to_group(SmokeView.LIGHTS)


## The lit scale of a radio.
func _dial(run: Run) -> void:
	var kind: String = run.thing.get_meta("kind", "")
	if not DIALS.has(kind):
		return
	var glow := _add(run, "glow")
	glow.scale = Vector3(0.09, 0.05, 0.09)
	glow.position = DIALS[kind] - run.spot


func _drum(run: Run) -> void:
	var glass := _add(run, "washing")
	glass.scale = Vector3(0.236, 0.236, 1)
	glass.position.z = 0.033


# --- made once ---

static func _card(low: Vector2, high: Vector2) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	_put_card(tool, low, high, Vector3.BACK, 0.0)
	return tool.commit()


static func _put_card(tool: SurfaceTool, low: Vector2, high: Vector2, normal: Vector3, number: float) -> void:
	for corner: Vector2 in [Vector2(0, 0), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0), Vector2(0, 1), Vector2(1, 1)]:
		tool.set_normal(normal)
		tool.set_uv(Vector2(corner.x, 1.0 - corner.y))
		tool.set_uv2(Vector2(number, 0))
		tool.add_vertex(Vector3(lerpf(low.x, high.x, corner.x), lerpf(low.y, high.y, corner.y), 0))


## Cards for drops, and one for the rings they make.
static func _drops(amount: int) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	_put_card(tool, Vector2.ONE * -0.5, Vector2.ONE * 0.5, Vector3.UP, -1.0)
	for i in amount:
		_put_card(tool, Vector2.ONE * -0.5, Vector2.ONE * 0.5, Vector3.UP, (i + 0.5) / amount)
	return tool.commit()


static func _ring_of_cards(amount: int) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in amount:
		var angle := i * TAU / amount
		_put_card(tool, Vector2(-0.5, 0), Vector2(0.5, 1), Vector3(cos(angle), 0, sin(angle)), (i + 0.5) / amount)
	return tool.commit()


## A screen for televisions that have none of their own. Its foremost point is at the spot.
static func _bulge() -> ArrayMesh:
	const PARTS := 5
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for y in PARTS:
		for x in PARTS:
			for corner: Vector2 in [Vector2(0, 0), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0), Vector2(0, 1), Vector2(1, 1)]:
				var p := (Vector2(x, y) + corner) / PARTS
				var q := p * 2.0 - Vector2.ONE
				var out := pow((1.0 - pow(q.x, 4)) * (1.0 - pow(q.y, 4)), 0.7) * 0.03
				tool.set_normal(Vector3.BACK)
				tool.set_uv(Vector2(p.x, 1.0 - p.y))
				tool.set_uv2(Vector2.ZERO)
				tool.add_vertex(Vector3((p.x - 0.5) * SCREEN.x, (p.y - 0.5) * SCREEN.y, out - 0.032))
	return tool.commit()


## A test card as stations of the East may have sent it during repairs, drawn for this game.
static func make_card() -> ImageTexture:
	const W := 100
	const H := 76
	var image := Image.create(W, H, false, Image.FORMAT_RGB8)
	image.fill(Color(0.36, 0.41, 0.45))
	for y in H:
		for x in W:
			if x % 10 == 5 or y % 10 == 8:
				image.set_pixel(x, y, Color(0.66, 0.71, 0.73))
	var middle := Vector2(W, H) / 2.0
	var bars := [Color(0.72, 0.72, 0.66), Color(0.70, 0.62, 0.28), Color(0.32, 0.58, 0.58), Color(0.32, 0.52, 0.32), Color(0.58, 0.34, 0.50), Color(0.62, 0.26, 0.22), Color(0.24, 0.30, 0.56)]
	for y in H:
		for x in W:
			var away := (Vector2(x + 0.5, y + 0.5) - middle).length()
			if away > 34.5:
				continue
			var color := Color(0.50, 0.55, 0.58)
			if away > 33.0:
				color = Color(0.85, 0.89, 0.90)
			elif y < 15:
				color = Color(0.78, 0.82, 0.83)
			elif y < 25:
				color = Color(0.86, 0.89, 0.88)
			elif y < 40:
				color = bars[clampi((x - 16) / 10, 0, 6)]
			elif y < 43:
				color = Color(0.12, 0.14, 0.16)
			elif y < 53:
				color = Color(0.12, 0.13, 0.15).lerp(Color(0.86, 0.90, 0.92), clampi((x - 16) / 10, 0, 6) / 6.0)
			elif y < 62:
				color = Color(0.82, 0.86, 0.87) if x / (1 + (x - 16) / 24) % 2 else Color(0.18, 0.21, 0.24)
			else:
				color = Color(0.24, 0.29, 0.34)
			if absf(x + 0.5 - middle.x) < 1.0 and y > 40 and y < 56:
				color = Color(0.92, 0.95, 0.95)
			image.set_pixel(x, y, color)
	var word := "ПРОФИЛАКТИКА" # repairs in progress
	var wide := -1
	for letter in word:
		wide += (LETTERS[letter] as String).get_slice(",", 0).length() + 1
	var at := (W - wide) / 2
	for letter in word:
		var rows := (LETTERS[letter] as String).split(",")
		for y in rows.size():
			for x in rows[y].length():
				if rows[y][x] == "#":
					image.set_pixel(at + x, 18 + y, Color(0.12, 0.14, 0.18))
		at += rows[0].length() + 1
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)
