class_name Watcher
extends Node
## What a dead player sees: first their own body, then the living of their own team, one after another with a click.
## Only one's own team, so nobody can tell friends where the enemy is.

const OWN_BODY := 3.5 ## seconds
const BEHIND := 2.4 ## meters
const HEAD := 1.55
const FOLLOW := 12.0 ## per second

var on := false
var whom := 0 ## number of the one being watched

var _game: Match
var _player: Player
var _since := 0.0
var _at := Vector3.ZERO


func _init() -> void:
	process_priority = 50 # after the player has put the eyes where they would be


func start(game: Match, player: Player) -> void:
	_game = game
	_player = player
	on = true
	_since = 0.0
	whom = game.session.me()
	_at = player.global_position + Vector3.UP * HEAD
	player.set_physics_process(false)
	player.velocity = Vector3.ZERO
	player.collision_layer = 0
	player.collision_mask = 0
	player.remove_from_group(&"players")


func next() -> void:
	var others: Array[int] = _game.living_friends()
	if others:
		whom = others[(others.find(whom) + 1) % others.size()]


func _process(delta: float) -> void:
	if not on:
		return
	_since += delta
	if _since > OWN_BODY and (whom == _game.session.me() or _game.is_dead(whom)):
		next()
	var body: Node3D = _game.bodies.get(whom)
	if body:
		var target := body.global_position + Vector3.UP * HEAD
		if body is Avatar and body.is_dead:
			target = body.body.middle() + Vector3.UP * 0.35
		_at = _at.lerp(target, 1.0 - exp(-FOLLOW * delta))
	var camera := _player.camera
	var back := camera.global_basis.z * BEHIND
	var ray := PhysicsRayQueryParameters3D.create(_at, _at + back)
	if body is CollisionObject3D:
		ray.exclude = [body.get_rid()]
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(ray)
	camera.global_position = _at + back * ((hit.position.distance_to(_at) / BEHIND - 0.1) if hit else 1.0)
