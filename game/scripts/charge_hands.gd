class_name ChargeHands
extends Node3D
## The first-person view of a medkit or charge. Left click sticks a charge to a breakable surface; from then on its detonator is there too, and
## right click sets off all charges of this kind. Grenades aim while left click is held and throw on release.
## The gun is put away meanwhile.

signal placed(item: String)
signal detonated(item: String)
signal thrown ## a grenade leaves the hand
signal picked(item: String) ## comes up from the belt
signal told(text: String)

const RAISE := 0.3 ## seconds
const PLACE := Vector2(0.16, 0.5) ## until it sticks, and until the next one can go up
const THROW := Vector2(0.2, 1.2) ## until it leaves the hand, and until the next one can be thrown
const NEXT := 0.5 ## seconds after the click at which the next one comes up
const PRESS := Vector2(0.10, 0.45) ## until the switch is down, and until the detonator is back
const CHARGE_AT := Vector3(-0.02, -0.20, -0.50) ## seen from the eye
const SMOKE_AT := Vector3(0.15, -0.17, -0.44)
const SWING := Vector3(0.04, 0.10, 0.16) ## back, before it goes forward
const DETONATOR_AT := Vector3(0.17, -0.25, -0.44)
const AWAY := Vector3(0.03, -0.30, 0.10) ## where both come from
const PUSH := Vector3(0.0, 0.10, -0.30)
const SWITCH_AT := Vector3(0, 0.080, 0.018) ## on the detonator
const SWITCH_DOWN := 1.35 ## radians

@export var player: Player
@export var rifle: Rifle

var game: Match
var item := "" ## a charge, grenade, or "" while the gun is out
var wall_ahead: Callable ## () -> {collider, position, normal}, or nothing in reach

var _charge := Node3D.new()
var _kit: MeshInstance3D
var _kit_up := 0.0
var _kit_work := 0.0
var _detonator := MeshInstance3D.new()
var _switch := MeshInstance3D.new()
var _up := 0.0 ## 0 to 1: the charge
var _out := 0.0 ## 0 to 1: the detonator
var _placing := -1.0 ## seconds since the click; below 0 when there was none
var _pressing := -1.0
var _since_placed := INF ## seconds
var aiming_grenade := false
var _models := {} ## by item


func _ready() -> void:
	_kit = make_medkit()
	ChargeModel.dress(_kit)
	_kit.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_kit)
	add_child(_charge)
	add_child(_detonator)
	_detonator.name = "Detonator"
	_detonator.mesh = load("res://art/items/detonator.obj")
	_detonator.rotation = Vector3(-0.35, -0.25, 0.06)
	_detonator.add_child(_switch)
	_switch.name = "Switch"
	_switch.mesh = load("res://art/items/detonator_switch.obj")
	_switch.position = SWITCH_AT
	for mesh: MeshInstance3D in [_detonator, _switch]:
		mesh.material_override = load("res://art/items/items.tres")
		ChargeModel.dress(mesh)
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for which in Match.CHARGES:
		var model := ChargeModel.make(which)
		model.scale = Vector3.ONE
		# its front looks back at the player, a little upward, and can be read
		model.basis = Basis(Vector3.RIGHT, PI / 2 - 0.45) * Basis(Vector3.UP, PI / 2 if which == "strip" else 0.0)
		model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		model.hide()
		_charge.add_child(model)
		_models[which] = model
	for which: String in Gear.GRENADES:
		var can := MeshInstance3D.new()
		var look := Loot._model(which)
		can.name = which.capitalize()
		can.mesh = look.mesh
		can.material_override = look.look
		can.basis = Basis(Vector3.UP, 0.5) * Basis(Vector3.BACK, PI / 2 - 0.15)
		can.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ChargeModel.dress(can)
		can.hide()
		_charge.add_child(can)
		_models[which] = can
	hide()


static func make_medkit() -> MeshInstance3D:
	var kit := MeshInstance3D.new()
	kit.name = "Medkit"
	var model := Loot._model("medkit")
	kit.mesh = model.mesh
	kit.material_override = model.look
	kit.hide()
	return kit


func is_out() -> bool:
	return item != ""


## One is in the hand and can go onto a breakable surface.
func has_charge() -> bool:
	return is_out() and item in Match.CHARGES and _placing < 0.0 and game.has_item(item) and (not game.is_on() or game.may_plant())


func has_grenade() -> bool:
	return item in Gear.GRENADES and (_placing < 0.0 or _placing > NEXT) and available(item)


func has_detonator() -> bool:
	return is_out() and game.charges(true, item) > 0


func can_detonate() -> bool:
	return has_detonator() and (not game.is_on() or game.may_detonate())


func available(what: String) -> bool:
	if what in Gear.GRENADES: # as many as one likes while nothing is at stake
		return not game.is_on() or game.has_item(what)
	return what in Match.CHARGES and (game.has_item(what) or game.charges(true, what) > 0)


## Takes this one in hand, or puts it away when it is there already. False when there is none.
func hold(what: String) -> bool:
	if what == item:
		drop()
		return true
	if not available(what) or game.is_on() and not game.may_plant():
		return false
	aiming_grenade = false
	item = what
	_up = 0.0
	_out = 0.0
	_placing = -1.0
	_pressing = -1.0
	picked.emit(item)
	return true


## The hands are free for something else.
func drop() -> void:
	aiming_grenade = false
	item = ""
	_placing = -1.0
	_pressing = -1.0


## Left click.
func place() -> void:
	if item in Gear.GRENADES:
		if game.is_on() and not game.may_fight():
			told.emit("Grenades have to wait for the fight")
		elif _placing < 0.0 and has_grenade():
			aiming_grenade = true
		return
	if not has_charge() or _pressing >= 0.0:
		return
	if wall_ahead.call():
		_placing = 0.0
	else:
		told.emit("Aim at a breakable wall, door, floor or ceiling")


## Releasing only commits an aim started by a fresh press. UI and item changes cancel it.
func release_grenade() -> void:
	if aiming_grenade:
		aiming_grenade = false
		_placing = 0.0


## Right click.
func detonate() -> void:
	if can_detonate() and _pressing < 0.0 and _placing < 0.0:
		_pressing = 0.0


func _physics_process(delta: float) -> void:
	_kit.visible = game != null and game.medkit_equipped
	if not _kit.visible:
		_kit_up = 0.0
	_charge.visible = is_out()
	_detonator.visible = _detonator.visible and is_out()
	var shown := is_out() or _kit.visible
	rifle.stowed = shown or rifle.hauling
	if rifle.torch:
		rifle.torch.visible = not rifle.stowed
	visible = shown
	_since_placed += delta
	if not is_out():
		return
	if item in Gear.GRENADES:
		_swing(delta)
		return
	if _placing >= 0.0:
		var before := _placing
		_placing += delta
		if before < PLACE.x and _placing >= PLACE.x:
			var wall: Dictionary = wall_ahead.call()
			if wall and game.plant(item, wall.collider, wall.position, wall.normal):
				_up = 0.0
				_since_placed = 0.0
				placed.emit(item)
			else:
				_placing = -1.0
		elif _placing >= PLACE.y:
			_placing = -1.0
	if _pressing >= 0.0:
		var before := _pressing
		_pressing += delta
		if before < PRESS.x and _pressing >= PRESS.x and can_detonate():
			_since_placed = INF
			detonated.emit(item)
			game.set_off(item)
		elif _pressing >= PRESS.y:
			_pressing = -1.0
	if _placing < 0.0 and _pressing < 0.0 and game.pack.items.get(item, 0) <= 0 and not has_detonator() and not _is_waiting():
		drop()


func _swing(delta: float) -> void:
	if _placing >= 0.0:
		var before := _placing
		_placing += delta
		if before < THROW.x and _placing >= THROW.x:
			thrown.emit()
		elif _placing >= THROW.y:
			_placing = -1.0
	if (_placing < 0.0 or _placing > NEXT) and not available(item):
		drop()


## The last one was placed a moment ago; the host's answer is still on its way.
func _is_waiting() -> bool:
	return _since_placed < 1.0

# --- how it looks ---

func _process(delta: float) -> void:
	if _kit.visible:
		_kit_up = move_toward(_kit_up, 1.0, delta / 0.18)
		transform = rifle.hands_sway()
		_kit_work = _kit_work + delta if game.healing_left > 0.0 else 0.0
		var working := sin(_kit_work * TAU)
		_kit.rotation = Vector3(1.12 + 0.12 * working, -0.28, -0.1)
		_kit.position = Vector3(0.095, -0.175 + 0.012 * working, -0.53) + AWAY * (1.0 - smoothstep(0.0, 1.0, _kit_up))
		if Engine.get_process_frames() % 6 == 0 or _kit_up < 1.0:
			ChargeModel.light_like(_kit, rifle.world, rifle.camera.global_position)
		return
	if not visible or not is_out():
		return
	if item in Gear.GRENADES:
		_show_grenade(delta)
		return
	var left: bool = game.pack.items.get(item, 0) > 0
	var goes := _placing >= 0.0 and _placing < PLACE.x
	_up = move_toward(_up, 1.0 if goes or left and _placing < 0.0 else 0.0, delta / RAISE)
	_out = move_toward(_out, 1.0 if has_detonator() or _pressing >= 0.0 else 0.0, delta / RAISE)
	transform = rifle.hands_sway()
	for which: String in _models:
		_models[which].visible = which == item and _up > 0.0
	_detonator.visible = _out > 0.0
	var push := smoothstep(0.0, 1.0, _placing / PLACE.x) if goes else 0.0
	_charge.position = CHARGE_AT + AWAY * (1.0 - smoothstep(0.0, 1.0, _up)) + PUSH * push
	var down := 0.0
	if _pressing >= 0.0:
		down = smoothstep(0.0, PRESS.x, _pressing) * (1.0 - smoothstep(PRESS.y - 0.15, PRESS.y, _pressing))
	_switch.rotation.x = SWITCH_DOWN * down
	_detonator.position = DETONATOR_AT + AWAY * (1.0 - smoothstep(0.0, 1.0, _out)) + Vector3(0, -0.012, 0.006) * down
	if Engine.get_process_frames() % 6 == 0 or _up < 0.3:
		for mesh: MeshInstance3D in [_models[item], _detonator, _switch]:
			ChargeModel.light_like(mesh, rifle.world, rifle.camera.global_position)


func _show_grenade(delta: float) -> void:
	transform = rifle.hands_sway()
	var goes := _placing >= 0.0 and _placing < THROW.x
	if _placing >= THROW.x and _placing < NEXT:
		_up = 0.0
	else:
		_up = move_toward(_up, 1.0, delta / RAISE)
	for which: String in _models:
		_models[which].visible = which == item and _up > 0.0
	_detonator.hide()
	_charge.position = SMOKE_AT + AWAY * (1.0 - smoothstep(0.0, 1.0, _up))
	if aiming_grenade:
		_charge.position += SWING
	if goes:
		var along := _placing / THROW.x
		_charge.position += SWING * sin(along * PI) + PUSH * 1.4 * smoothstep(0.5, 1.0, along)
	if Engine.get_process_frames() % 6 == 0 or _up < 0.3:
		ChargeModel.light_like(_models[item], rifle.world, rifle.camera.global_position)
