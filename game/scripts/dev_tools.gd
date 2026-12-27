extends Node
## Keys for trying things out. Only in debug builds.
## Mouse wheel: bullet speed. G: breach strip where you look. H: heavy charge. L: switch lighting version. P: something small falls down in front of you. N: an enemy soldier where you look. B: a friendly one. M: full guns and magazines. Backspace: start over.

@onready var _world: GameWorld = $"../World"
@onready var _player: Player = $"../Player"


var soldiers: Soldiers ## only when these keys work

var _dropped := 0


func _ready() -> void:
	set_process_unhandled_key_input(OS.is_debug_build())
	set_process_unhandled_input(OS.is_debug_build())
	var session := get_node_or_null("/root/Session")
	if session and not session.round.is_empty(): # not in a round
		set_process_unhandled_key_input(false)
		set_process_unhandled_input(false)
	elif OS.is_debug_build():
		soldiers = Soldiers.new()
		soldiers.name = "Soldiers"
		soldiers.world = _world
		add_child(soldiers)
		soldiers.died.connect(func(one: Avatar) -> void: $"../Sounds".at("die", one.global_position + Vector3.UP * 1.2))
		soldiers.body_struck.connect($"../Gore".hit)
		soldiers.body_fell.connect($"../Gore".fell)
		soldiers.told.connect(func(text: String) -> void: $"../Hud".notice(text))


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.pressed):
		return
	var faster: float = {MOUSE_BUTTON_WHEEL_UP: 1.1, MOUSE_BUTTON_WHEEL_DOWN: 1.0 / 1.1}.get(event.button_index, 1.0)
	if faster != 1.0:
		_world.speed_scale = clampf(_world.speed_scale * faster, 0.1, 5.0)
		var gun: WeaponStats = $"../Player/Camera/Rifle".stats
		$"../Hud".notice("%s bullets: %d m/s" % [gun.title, roundi(_world.bullet_speed(gun.gun))])


func _unhandled_key_input(event: InputEvent) -> void:
	if Settings.visible or Settings.action_for(event) or not event.pressed or event.echo:
		return
	match event.physical_keycode:
		KEY_P: drop_something()
		KEY_N: soldiers.spawn(false, _player.camera.global_position, _player.aim_dir())
		KEY_B: soldiers.spawn(true, _player.camera.global_position, _player.aim_dir())
		KEY_M: $"../Match".fill_magazines()
		KEY_L: _world.live_sun = not _world.live_sun
		KEY_BACKSPACE: get_tree().reload_current_scene()


func blast(heavy: bool) -> void:
	var eye := _player.camera.global_position
	var query := PhysicsRayQueryParameters3D.create(eye, eye + _player.aim_dir() * 30)
	query.exclude = [_player.get_rid()]
	var seen := _player.get_world_3d().direct_space_state.intersect_ray(query)
	if seen.get("collider") is BreakablePanel:
		_world.blast(seen.collider, seen.position, heavy)


## A bottle, a pot, a football: one after another, to shoot at and play with.
func drop_something() -> RigidBody3D:
	var kinds := Furniture.small_kinds()
	var thing := Furniture.make(kinds[_dropped % kinds.size()]) as RigidBody3D
	_dropped += 1
	_world.add_child(thing)
	thing.global_position = _player.camera.global_position + _player.aim_dir() * 1.1
	thing.sleeping = false
	$"../Props".adopt(thing)
	return thing
