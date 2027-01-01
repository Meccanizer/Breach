class_name SunShade
extends Node
## Keeps what always stands in the shade out of the sun's shadow maps, which are drawn again in every frame. Most of a house
## is behind its outer walls and can't throw a shadow of its own. As soon as a hole lets the sun in, what it shines on does.
## Only the sun passes these things over; lamps and flames are still stopped by every wall.

const LAYER := 1 << 18 ## the drawing layer of things in the shade
const APART := 0.06 ## meters between the spots where the sun is looked for
const GROWN := 0.12 ## meters around each thing: it isn't in its own shade, and seams between walls let some light through
const BEAM := 0.2 ## meters around a hole: its spots closer together than this count as one
const FAR := 60.0 ## meters a beam goes on behind a hole
const SETTLED := 3 ## ticks until the world knows all its walls
const BUDGET := 400 ## microseconds per frame for new holes
const WATCHED := 40 ## things per frame that are checked for having moved
const MOVED := 0.03 ## meters

var world: GameWorld
var sun: DirectionalLight3D

var _to_sun: Vector3
var _shaded := {} ## those in the shade: [the space each takes, where it is]
var _watch: Array = [] ## those still to be checked for having moved
var _fresh := PackedVector3Array() ## spots of new holes
var _dim := PackedVector3Array() ## spots of holes the sun didn't reach so far; another hole may change that
var _next := 0 ## of those
var _left := 0 ## how many of them to look at again
var _bright := {} ## places of holes that are done
var _ready_to_look := false


func _ready() -> void:
	_to_sun = sun.global_basis.z.normalized()
	sun.shadow_caster_mask &= ~(LAYER | MovingLights.LAYER) # what moves is in the first layer too, unless it is in the shade
	world.pieces_broken.connect(func(_panel: BreakablePanel, places: PackedVector3Array, _blast: bool) -> void: opened(places))
	for i in SETTLED:
		await get_tree().physics_frame
	_look()


func shaded() -> int:
	return _shaded.size()


func is_done() -> bool:
	return _ready_to_look and _fresh.is_empty() and _left == 0


## Something at these spots no longer keeps the light out.
func opened(places: PackedVector3Array) -> void:
	_fresh.append_array(places)
	_left = _dim.size()


## Takes a third of a second, so it comes while the map still loads, under the cover of WarmUp.
func _look() -> void:
	var things: Array[GeometryInstance3D] = []
	var corners := PackedVector3Array()
	for node: Node in world.find_children("*", "GeometryInstance3D", true, false):
		var thing := node as GeometryInstance3D
		if thing.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF or not thing.layers & 1:
			continue
		var space := thing.global_transform * thing.get_aabb()
		if space.size == Vector3.ZERO: # nothing to see yet
			continue
		things.append(thing)
		space = space.grow(GROWN)
		corners.append(space.position)
		corners.append(space.end)
	var lit := world.sun_reaches_each(corners, _to_sun, APART)
	for i in things.size():
		if not lit[i]:
			things[i].layers = things[i].layers & ~1 | LAYER
			_shaded[things[i]] = [AABB(corners[i * 2], corners[i * 2 + 1] - corners[i * 2]).grow(BEAM), things[i].global_position]
	_ready_to_look = true


func _process(_delta: float) -> void:
	if not _ready_to_look:
		return
	_watch_some()
	var until := Time.get_ticks_usec() + BUDGET
	while Time.get_ticks_usec() < until:
		if not _fresh.is_empty():
			var at := _fresh[-1]
			_fresh.resize(_fresh.size() - 1)
			if not _shine(at):
				_dim.append(at)
		elif _left > 0:
			_left -= 1
			_next = _next % _dim.size()
			if _shine(_dim[_next]):
				_dim[_next] = _dim[-1]
				_dim.resize(_dim.size() - 1)
				_left = mini(_left, _dim.size())
			else:
				_next += 1
		else:
			return


func _uncover(thing: GeometryInstance3D) -> void:
	_shaded.erase(thing)
	thing.layers = thing.layers & ~LAYER | 1


## Whatever is carried off or falls may end up in the sun.
func _watch_some() -> void:
	if _watch.is_empty():
		_watch = _shaded.keys()
	for i in mini(WATCHED, _watch.size()):
		var thing: Variant = _watch.pop_back()
		if not is_instance_valid(thing):
			_shaded.erase(thing)
		elif _shaded.has(thing) and thing.is_inside_tree() and thing.global_position.distance_squared_to(_shaded[thing][1]) > MOVED * MOVED:
			_uncover(thing)


## Whether the sun comes through a hole here. What it then falls on throws shadows from now on.
func _shine(at: Vector3) -> bool:
	var place := Vector3i((at / BEAM).floor())
	if _bright.has(place):
		return true
	if not world.sun_reaches(AABB(at, Vector3.ZERO), _to_sun, APART):
		return false
	_bright[place] = true
	var end := at - _to_sun * FAR
	for thing: Variant in _shaded.keys():
		if not is_instance_valid(thing):
			_shaded.erase(thing)
		elif _shaded[thing][0].intersects_segment(at, end):
			_uncover(thing)
	return true
