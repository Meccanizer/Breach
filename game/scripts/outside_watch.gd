extends RefCounted
## A position is the player's feet. Use the wall centerlines, without the
## preparation barrier's extra clearance or an overlap between storeys.
const LIMIT := 3.0
const FLOOR_TOLERANCE := 0.05
enum {SAFE, WARNED, MARKED} # what a defender is told about themself
var elapsed := {} # host only
var marked := {} # attackers only
var own := SAFE # mine, when I defend
var own_left := 0.0 # seconds until I am marked
var _floors := []
var _rooms := {}


func setup(world: Node3D) -> void:
	clear()
	_rooms.clear()
	var rooms: Dictionary = world.get_meta("room_corners", {})
	for id: String in rooms:
		if id in Barriers.OUTSIDE:
			continue
		var low: float = rooms[id][1]
		if not _rooms.has(low):
			_rooms[low] = []
		# Breakable roofs use the fixed rim for their top surface.
		var roof := world.get_node_or_null("Floors/%sRoofFloor" % id.to_pascal_case())
		var top: MeshInstance3D
		if roof:
			top = roof.get_node_or_null("Top" if roof.has_node("Top") else "RimTop")
		_rooms[low].append({"outline": rooms[id][0], "roof": top.get_aabb().position.y if top else INF})
	_floors = _rooms.keys()
	_floors.sort()
	_floors.reverse()


func inside(feet: Vector3) -> bool:
	if not _floors:
		return true # no house on this map
	var point := Vector2(feet.x, -feet.z)
	for floor_y: float in _floors:
		if feet.y + FLOOR_TOLERANCE < floor_y:
			continue
		for room: Dictionary in _rooms[floor_y]:
			if feet.y + FLOOR_TOLERANCE < room.roof and Geometry2D.is_point_in_polygon(point, room.outline):
				return true
		return false
	return false


## Returns +1 on reveal and -1 on re-entry after a reveal.
func advance(id: int, feet: Vector3, delta: float) -> int:
	var before: float = elapsed.get(id, 0.0)
	if inside(feet):
		elapsed.erase(id)
		return -1 if before >= LIMIT else 0
	if before >= LIMIT:
		return 0
	var now := before + delta
	elapsed[id] = LIMIT if now >= LIMIT - 1e-9 else now
	return 1 if elapsed[id] >= LIMIT else 0


func observe(game: Match, id: int, feet: Vector3, delta := 0.0) -> void:
	if game.phase != MatchRules.FIGHT or game.teams[id] != game.session.DEFENDERS or game.is_dead(id):
		return
	var was := elapsed.has(id)
	var change := advance(id, feet, delta)
	if change:
		for peer: int in game.teams:
			if game.teams[peer] == game.session.ATTACKERS and game.session.players.has(peer):
				game._say_to(peer, &"outside", [id, change > 0])
	# Every exit alerts defenders immediately, without identifying or locating the player.
	if not was and elapsed.has(id):
		for peer: int in game.teams:
			if game.teams[peer] == game.session.DEFENDERS and game.session.players.has(peer):
				game._say_to(peer, &"defender_outside", [])
	# The personal countdown and attacker reveal remain separate from the team alert.
	if change > 0:
		_warn(game, id, MARKED)
	elif was != elapsed.has(id):
		_warn(game, id, SAFE if was else WARNED)


func _warn(game: Match, id: int, state: int) -> void:
	if game.session.players.has(id):
		game._say_to(id, &"exposed", [state, LIMIT - elapsed[id] if state == WARNED else 0.0])


func forget(id: int) -> void:
	elapsed.erase(id)
	marked.erase(id)


func clear() -> void:
	elapsed.clear()
	marked.clear()
	own = SAFE
	own_left = 0.0
