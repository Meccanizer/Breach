extends Node
## Local near-miss pressure and temporary view impulses. Uses the replicated physical
## bullet paths on each peer; no extra packets or permanent changes to mouse aim.

const RADIUS := 3.0
const HOLD := 0.65
const RECOVER := 0.32 ## full suppression recovers in about three seconds after HOLD

var world: GameWorld
var player: Player
var rifle: Rifle
var game: Match
var suppression := 0.0
var _shown := 0.0
var _hold := 0.0
var _trauma := 0.0
var _time := 0.0
var _shots := {}
var _sources: Array[Dictionary] = []
var _power := {}
var _screen: ColorRect
var _paint: ShaderMaterial


func _ready() -> void:
	process_priority = -5 # supply offsets before Player and Rifle compose their poses
	process_physics_priority = 5 # read the positions after GameWorld has stepped
	for item in Gear.GUNS:
		var stats := Gear.stats_of(item)
		_power[stats.gun] = stats.suppression
	var layer := CanvasLayer.new()
	layer.layer = -1 # above the retro finish (created earlier), below the HUD
	add_child(layer)
	_screen = ColorRect.new()
	_screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_paint = ShaderMaterial.new()
	_paint.shader = preload("res://shaders/suppression.gdshader")
	_screen.material = _paint
	layer.add_child(_screen)
	world.bullet_fired.connect(_on_fired)
	world.bullet_contact.connect(_on_contact)
	world.bullet_ended.connect(_on_ended)
	world.exploded.connect(_on_exploded)
	game.grenade_detonated.connect(_on_grenade_detonated)
	rifle.shot.connect(func(gun: int, at: Vector3, _way: Vector3, _stray: float, _dice: int) -> void: note_shot(gun, at, true))
	game.someone_shot.connect(func(id: int, gun: int, at: Vector3) -> void: note_shot(gun, at, id == game.session.me()))
	game.phase_began.connect(func(_phase: int) -> void: reset())


func active() -> bool:
	return not player.scouting and not player.free_flight and not (game.is_on() and game.is_dead())


## One source per trigger shot. All eight shotgun pellets share a pressure budget,
## so a shell does not multiply suppression eight times. Also identifies own fire.
func note_shot(gun: int, at: Vector3, mine: bool) -> void:
	_sources.append({"at": at, "gun": gun, "mine": mine, "applied": 0.0, "until": _time + 0.5})
	if active() and not mine:
		flash(at, 0.06, 6.0)


func _on_fired(id: int, at: Vector3, _way: Vector3) -> void:
	var source: Dictionary = {}
	for i in range(_sources.size() - 1, -1, -1):
		if _sources[i].at.distance_squared_to(at) < 0.01:
			source = _sources[i]
			break
	if source.is_empty(): # also supports world.fire from development tools
		var ids := world.bullet_ids()
		var slot := ids.find(id)
		var guns := world.bullet_guns()
		source = {"gun": guns[slot] if slot >= 0 else 2, "mine": at.distance_to(player.camera.global_position) < 1.2, "applied": 0.0}
	_shots[id] = {"at": at, "source": source}


func _on_contact(id: int, at: Vector3, _ended: bool) -> void:
	_follow(id, at)


func _on_ended(id: int, at: Vector3) -> void:
	_follow(id, at) # includes a round stopped during its very first simulation step
	_shots.erase(id)


func _follow(id: int, at: Vector3) -> void:
	if not _shots.has(id):
		return
	var shot: Dictionary = _shots[id]
	var before: Vector3 = shot.at
	shot.at = at
	var source: Dictionary = shot.source
	if not active() or source.mine:
		return
	var segment := at - before
	if segment.length_squared() < 0.000001:
		return
	var head := player.camera.global_position
	var share := clampf((head - before).dot(segment) / segment.length_squared(), 0.0, 1.0)
	var closest := before + segment * share
	var miss := head.distance_to(closest)
	if miss >= RADIUS or not world.is_clear(closest, head):
		return
	var amount: float = _power.get(source.gun, 0.24) * pow(1.0 - miss / RADIUS, 1.3)
	var extra := maxf(0.0, amount - float(source.applied))
	source.applied = maxf(source.applied, amount)
	if extra > 0.0:
		suppress(extra)


func suppress(amount: float) -> void:
	if not active():
		return
	suppression = clampf(suppression + amount, 0.0, 1.0)
	_hold = HOLD
	shake(amount * 0.5)


func shake(amount: float) -> void:
	if active():
		_trauma = clampf(_trauma + amount, 0.0, 1.0)


## A visible nearby flash gives a brief flinch, independently of lasting suppression.
func flash(at: Vector3, strength := 0.35, reach := 14.0) -> void:
	var to := at - player.camera.global_position
	var distance := to.length()
	if distance < 0.05 or distance >= reach:
		return
	var facing := -player.camera.global_basis.z.dot(to / distance)
	if facing > 0.15 and world.is_clear(at, player.camera.global_position):
		shake(strength * (1.0 - distance / reach) * facing)


func _on_exploded(_panel: BreakablePanel, at: Vector3, normal: Vector3, heavy: bool) -> void:
	var radius := Match.blast_of(world, heavy).y * 2.5
	var distance := at.distance_to(player.camera.global_position)
	if distance >= radius:
		return
	var exposed := Match.BlastEffects.exposed(world, at, normal, player.camera.global_position)
	var strength := pow(1.0 - distance / radius, 1.5) * (1.0 if heavy else 0.65)
	shake(strength * (1.0 if exposed else 0.22))


func _on_grenade_detonated(item: String, at: Vector3) -> void:
	var eye := player.camera.global_position
	var distance := at.distance_to(eye)
	if item == "frag":
		if distance < 18.0:
			shake(pow(1.0 - distance / 18.0, 1.5) * (1.0 if world.is_clear(at, eye) else 0.22))
	elif item == "flash" and distance < 18.0 and world.is_clear(at, eye):
		var facing := (-player.camera.global_basis.z).dot(eye.direction_to(at))
		var strength := (1.0 - distance / 18.0) * lerpf(0.22, 1.0, smoothstep(-0.2, 0.7, facing))
		shake(strength * 0.65)


func _physics_process(_delta: float) -> void:
	var ids := world.bullet_ids()
	var places := world.bullet_positions()
	for i in ids.size():
		_follow(ids[i], places[i])


func _process(delta: float) -> void:
	_time += delta
	while not _sources.is_empty() and _sources[0].until < _time:
		_sources.pop_front()
	if not active():
		reset()
		return
	# Split the recovery at HOLD so long frames do not recover early.
	var recovering := maxf(0.0, delta - _hold)
	_hold = maxf(0.0, _hold - delta)
	suppression = move_toward(suppression, 0.0, RECOVER * recovering)
	_shown = lerpf(_shown, suppression, 1.0 - exp(-12.0 * delta))
	_trauma = move_toward(_trauma, 0.0, delta * 1.8)
	var wave := Vector3(sin(_time * 71.0) + 0.4 * sin(_time * 113.0), sin(_time * 83.0 + 1.7), sin(_time * 59.0 + 0.8))
	player.view_shake = wave * (_trauma * 0.025 + _shown * 0.004)
	rifle.suppression = _shown
	_paint.set_shader_parameter("suppression", _shown)
	_screen.visible = _shown > 0.001


func reset() -> void:
	suppression = 0.0
	_shown = 0.0
	_hold = 0.0
	_trauma = 0.0
	_shots.clear()
	_sources.clear()
	player.view_shake = Vector3.ZERO
	rifle.suppression = 0.0
	if _screen:
		_screen.hide()
		_paint.set_shader_parameter("suppression", 0.0)
