class_name Melee
extends Node
## Hitting what is right ahead: with the butt of the gun in hand, or with the fist when there is none. How hard, and what
## it does to walls, doors, things and people is in the core.

signal swung(butt: bool)
signal struck(at: Vector3, wall: int, body: int, butt: bool) ## for practice; in a round Match says so. wall: its material, or -1

const BEATS := {false: Vector2(0.15, 0.5), true: Vector2(0.20, 0.62)} ## butt or not: seconds until it lands, and until the hands are back
const JOLT := Vector2(0.5, -0.7) ## degrees the view gives when it lands

@export var world: GameWorld
@export var player: Player
@export var rifle: Rifle
@export var game: Match

var _butt := false
var _time := -1.0 ## since it began; below 0 when there is nothing


func _physics_process(delta: float) -> void:
	if _time < 0.0:
		return
	var before := _time
	_time += delta
	var beat: Vector2 = BEATS[_butt]
	if before < beat.x and _time >= beat.x:
		_land()
	if _time >= beat.y:
		_time = -1.0


## False while the hands are busy.
func strike() -> bool:
	if is_striking() or rifle.is_busy() or player.held or game.is_on() and not game.may_melee():
		return false
	_butt = rifle.is_armed()
	_time = 0.0
	rifle.strike(BEATS[_butt].y)
	swung.emit(_butt)
	return true


func is_striking() -> bool:
	return _time >= 0.0


func _land() -> void:
	var eye := player.camera.global_position
	if game.is_on():
		if game.may_melee():
			game.strike(eye, player.aim_dir(), _butt)
		return
	var hit := world.blow(eye, player.aim_dir(), _butt, 0)
	if hit:
		feel()
		struck.emit(hit.at, hit.wall, hit.body, _butt)


## It has met something: the arms and the head notice.
func feel() -> void:
	rifle.recoiled.emit(JOLT)
