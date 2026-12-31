class_name WarmUp
extends Node
## Draws one of everything behind a covering screen when a map starts, so that nothing has to be compiled later, in the
## middle of a fight. Godot compiles by shader, kind of mesh and kind of light, so the real things are drawn in the real way.
## Then it removes itself and all it made. Whoever adds something new to the game calls WarmUp.prepare in _ready.

signal done

const AHEAD := 1.5 ## meters from the camera to where everything is drawn
const CALM := 3 ## frames in a row without anything new to compile
const MOST_FRAMES := 12 ## for each kind of sunlight
const FRAME := 12 ## milliseconds each lasts at least, so the compiling threads keep up
const SETTLE := 500 ## milliseconds to wait at most for the last of them
const COUNTERS := [Performance.PIPELINE_COMPILATIONS_CANVAS, Performance.PIPELINE_COMPILATIONS_MESH, Performance.PIPELINE_COMPILATIONS_SURFACE,
	Performance.PIPELINE_COMPILATIONS_DRAW, Performance.PIPELINE_COMPILATIONS_SPECIALIZATION]

static var even_headless := false ## for tests; without a screen there is nothing to prepare
static var _asked: Array[Dictionary] = []

@export var world: GameWorld
@export var player: Player

var _stage: Node3D
var _keyboard := false
var _began := 0


## Have this drawn once before play starts. Call it in _ready, every time the scene starts.
## many: it is drawn by a MultiMesh, with a color or custom data for each instance if colors or custom are set.
static func prepare(mesh: Mesh, material: Material = null, many := false, colors := false, custom := false) -> void:
	if is_needed():
		_asked.append({"mesh": mesh, "material": material, "many": many, "colors": colors, "custom": custom})


static func is_needed() -> bool:
	return even_headless or DisplayServer.get_name() != "headless"


func _ready() -> void:
	if not is_needed():
		_finish()
		return
	_began = Time.get_ticks_msec()
	_keyboard = player.use_keyboard
	player.use_keyboard = false
	_cover()
	_run()


## Keys and clicks wait until everything is ready.
func _input(_event: InputEvent) -> void:
	get_viewport().set_input_as_handled()


func _run() -> void:
	# the first picture is only the cover, because the next one can take a while
	var view := get_viewport()
	view.disable_3d = true
	await get_tree().process_frame
	await get_tree().process_frame
	view.disable_3d = false
	_set_stage()
	await _until_calm()
	var sun := world.get_node_or_null("Sun") as DirectionalLight3D
	if sun and not sun.visible: # only the fully baked variant needs a temporary sun
		var copy: DirectionalLight3D = sun.duplicate()
		_stage.add_child(copy)
		copy.global_basis = sun.global_basis
		copy.show()
		await _until_calm()
	var settled := Time.get_ticks_msec() + mini(SETTLE, (Time.get_ticks_msec() - _began) / 2)
	while Time.get_ticks_msec() < settled:
		await _frame(SETTLE / 10)
	_finish()


func _finish() -> void:
	if _began > 0:
		player.use_keyboard = _keyboard
	_asked.clear()
	done.emit()
	queue_free()


func _exit_tree() -> void:
	_asked.clear()
	if _began > 0:
		player.use_keyboard = _keyboard
		get_viewport().disable_3d = false # in case the scene ends in between


func _until_calm() -> void:
	var calm := 0
	var last := _compiled()
	for i in MOST_FRAMES:
		await _frame()
		var now := _compiled()
		calm = calm + 1 if now == last else 0
		last = now
		if calm >= CALM:
			return


func _frame(least := FRAME) -> void:
	var began := Time.get_ticks_msec()
	await get_tree().process_frame
	OS.delay_msec(maxi(0, least - (Time.get_ticks_msec() - began)))


func _compiled() -> int:
	var sum := 0
	for counter: int in COUNTERS:
		sum += int(Performance.get_monitor(counter))
	return sum


func _cover() -> void:
	var layer := CanvasLayer.new()
	layer.name = "Cover"
	layer.layer = 100
	add_child(layer)
	var sheet := ColorRect.new()
	sheet.color = Color(0.06, 0.06, 0.055)
	sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(sheet)
	var line := UseHint.words("Loading", 0.8, 24)
	line.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	line.grow_horizontal = Control.GROW_DIRECTION_BOTH
	line.grow_vertical = Control.GROW_DIRECTION_BOTH
	layer.add_child(line)


func _set_stage() -> void:
	_stage = Node3D.new()
	_stage.name = "Stage"
	add_child(_stage)
	var eye := player.camera.global_transform.orthonormalized()
	_stage.global_transform = eye.translated_local(Vector3.FORWARD * AHEAD)
	for effect: Node3D in [SmokeView.new(), SmokeCans.new(), Cases.new(), BulletView.new(), Particles.new(), Impacts.new(), Debris.new(), GunFlash.new()]:
		_stage.add_child(effect) # they have no world, so nothing happens to the real one
		_hold(effect)
		if effect is Debris:
			for kind in Debris.PICTURES.size():
				effect.throw(_stage.global_position, Vector3.ZERO, kind, 0.1)
	var torch := Flashlight.new()
	_stage.add_child(torch)
	torch.position.z = AHEAD
	_stage.add_child(SpotLight3D.new()) # as through a hole in a wall
	_stage.add_child(OmniLight3D.new())
	_copy_the_map()
	for one in _asked:
		_show(one)


## Stops it, and shows all it can show, one of each.
func _hold(effect: Node) -> void:
	effect.set_process(false)
	effect.set_physics_process(false)
	for part: Node in [effect] + effect.find_children("*", "Node3D", true, false):
		part.show()
		if part is MultiMeshInstance3D:
			part.multimesh.set_instance_transform(0, Transform3D(Basis.from_scale(Vector3.ONE * 0.1), _stage.global_position))
			part.multimesh.visible_instance_count = 1


## One of each kind of thing in the map and in the player's hands: what is far away now, and the insides of walls.
func _copy_the_map() -> void:
	var seen := {}
	for root: Node in [world, player]:
		for thing: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
			if thing.mesh == null:
				continue
			if thing is BreakablePanel:
				for material: Material in [thing.face, thing.edge]:
					_copy(thing, material, 0, seen)
				continue
			for i in thing.mesh.get_surface_count():
				_copy(thing, thing.get_active_material(i), i, seen)


func _copy(thing: MeshInstance3D, material: Material, surface: int, seen: Dictionary) -> void:
	var look: Resource = material.shader if material is ShaderMaterial else material
	var form: Variant = thing.mesh.surface_get_format(surface) if thing.mesh is ArrayMesh else -1
	var key := [look, form, thing.cast_shadow]
	if seen.has(key):
		return
	seen[key] = true
	var copy := _show({"mesh": thing.mesh, "material": material, "many": false})
	copy.cast_shadow = thing.cast_shadow


func _show(what: Dictionary) -> GeometryInstance3D:
	var node: GeometryInstance3D
	if what.many:
		node = MultiMeshInstance3D.new()
		node.multimesh = MultiMesh.new()
		node.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		node.multimesh.use_colors = what.colors
		node.multimesh.use_custom_data = what.custom
		node.multimesh.mesh = what.mesh
		node.multimesh.instance_count = 1
		node.multimesh.set_instance_transform(0, Transform3D())
	else:
		node = MeshInstance3D.new()
		node.mesh = what.mesh
	node.material_override = what.material
	node.layers = 1 | MovingLights.LAYER
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	node.scale = Vector3.ONE * 0.05
	_stage.add_child(node)
	return node
