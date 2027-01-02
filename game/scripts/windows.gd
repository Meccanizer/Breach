class_name Windows
extends Node3D
## Everything about windows: the whole one (frame, glass, blind, planks) falls out when a charge hits it, when most of the
## wall around it is gone or most of its wood; blinds are let down and drawn up, planks are nailed across from inside.
## A window is every pane of glass in the world that isn't a door. Each window and each place for a plank has a number
## that is the same on every computer, and everybody sees the same walls break, so nobody has to be told what falls out.

signal fell_out(window: Opening)

const LAYER := 1 << 7 ## of blinds: seen by rays, felt by nobody. BLIND_LAYER in breakable_panel.cpp
const REACH := 2.7 ## meters from the eye
const PULL_TIME := 0.5 ## seconds until a blind is down or up
const HOLD := 0.4 ## it falls out when less than this share of the wall around it is left
const WOOD_LEFT := 0.5 ## and when less than this share of its own wood is
const SPOT := 0.125 ## meters between the places where the wall holds it
const RIM := 0.04 ## how far outside the opening these are
const FACE := 0.1 ## meters from the glass to the wall's face
const BLAST := Vector2(0.9, 1.6) ## meters from a small or heavy charge to a window it still takes along
const PLANK := 0.029 ## thick
const PLANK_STEP := 0.33 ## at most, from one plank to the next above it
const LONGEST_PLANK := 1.6 ## wider windows take several side by side
const OVER := 0.125 ## a plank reaches this far onto the wall on each side
const SLACK := 0.03125 ## around a blind
const BLIND_THICK := 0.008


class Opening:
	var number := 0
	var pane: BreakablePanel
	var blind: BreakablePanel
	var frame: BreakablePanel ## its wood, or null
	var wood := 0.0 ## square meters of it at first
	var lining: Array[Node3D] = [] ## the sill and the boards around it, which nothing can hit
	var boards := {} ## by place: the plank there
	var size: Vector2
	var goal := 1.0 ## where the blind is going: 0 down, 1 up
	var holds := {} ## by wall panel: the places there that hold it
	var full := 0 ## how many held it at first
	var gone := false

	func panels() -> Array:
		return ([pane, frame, blind] + boards.values()).filter(func(one: Variant) -> bool: return one != null)


@export var world: GameWorld
@export var props: Props
@export var debris: Debris
@export var with_blinds := false ## hangs them up; not in the game yet, as nobody can use them there

var _all: Array[Opening] = []
var _doomed: Array[Opening] = [] ## fall out in the next step
var _wood: Material
var _slats: Material
var _voice: AudioStreamPlayer3D
var _stripes: MeshInstance3D


func _ready() -> void:
	_wood = (load("res://art/materials/wood.tres") as Material).duplicate() # its own, as the walls' one shows baked light
	_slats = (load("res://art/materials/blind.tres") as Material).duplicate()
	_voice = AudioStreamPlayer3D.new()
	_voice.volume_db = -8
	add_child(_voice)
	var frames := world.find_children("*", "BreakablePanel", true, false).filter(Kit.is_window_frame)
	var linings := world.find_children("*WindowLining*", "MeshInstance3D", true, false)
	for pane: BreakablePanel in world.find_children("*", "BreakablePanel", true, false):
		if pane.panel_material == Kit.GLASS and pane.hinge == 0 and absf(pane.global_basis.y.y) > 0.9: # not a glass roof
			_add(pane, frames, linings)
	if props:
		_supply_planks()
	if _all:
		_cover_windows()
		var game := get_node_or_null("../Match") as Match
		if game:
			game.phase_began.connect(show_preparation)
			_sync_phase.call_deferred(game)
	world.pieces_broken.connect(_on_pieces_broken)
	world.exploded.connect(_on_exploded)
	if _all and with_blinds:
		WarmUp.prepare(_all[0].blind.mesh, _slats)
		WarmUp.prepare(_all[0].blind.mesh, _wood)
	await get_tree().physics_frame # walls can be felt from now on
	await get_tree().physics_frame
	for one in _all:
		_find_walls(one)


## A small physical stack inside each opening gives preparation its own supplies.
## Created before SharedThings numbers the map, so all peers start with the same bodies.
func _supply_planks() -> void:
	for one in _all:
		for i in room_for(one):
			var plank := Furniture.make("plank") as RigidBody3D
			plank.name = "Window%dSupply%d" % [one.number, i]
			world.add_child(plank)
			plank.global_transform = one.pane.global_transform * Transform3D(Basis(), Vector3(one.size.x / 2, 0.04 + i * 0.035, 0.65))
			props.adopt(plank)


static func is_plank(thing: RigidBody3D, owner_props: Props) -> bool:
	if not is_instance_valid(thing) or thing.is_queued_for_deletion() or thing.get_meta("kind", "") != "plank":
		return false
	var state := owner_props.state_of(thing)
	return state != null and not state.is_piece and state.parts.size() == Furniture.parts("plank").size()


func all() -> Array[Opening]:
	return _all


## One visual mesh for the original openings. It survives broken panes and has no physics.
func _cover_windows() -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for one in _all:
		var at := global_transform.affine_inverse() * one.pane.global_transform
		var corners := [Vector2.ZERO, Vector2(0, one.size.y), one.size, Vector2(one.size.x, 0)]
		for i: int in [0, 1, 2, 0, 2, 3]:
			var uv: Vector2 = corners[i]
			tool.set_uv(uv)
			tool.add_vertex(at * Vector3(uv.x, uv.y, -one.pane.thickness - 0.002))
	var look := ShaderMaterial.new()
	look.shader = load("res://shaders/barrier.gdshader")
	look.set_shader_parameter("fade_with_distance", false)
	look.set_shader_parameter("opaque", true)
	look.render_priority = -1 # transparent glass is drawn over the prep backing
	_stripes = MeshInstance3D.new()
	_stripes.name = "PreparationStripes"
	_stripes.mesh = tool.commit()
	_stripes.material_override = look
	_stripes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_stripes.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_stripes.hide()
	add_child(_stripes)
	WarmUp.prepare(_stripes.mesh, look)


func _sync_phase(game: Match) -> void:
	if game.is_on():
		var look := _stripes.material_override as ShaderMaterial
		var attacker := game.my_team() == int(game.session.ATTACKERS)
		look.set_shader_parameter("opaque", attacker)
		look.render_priority = -1 if attacker else 1
		show_preparation(game.phase)


func show_preparation(phase: int) -> void:
	if _stripes:
		var preparing := phase in [MatchRules.WAITING, MatchRules.COUNTDOWN, MatchRules.LOOTING]
		_stripes.visible = preparing


func _add(pane: BreakablePanel, frames: Array[Node], linings: Array[Node]) -> void:
	var one := Opening.new()
	one.number = _all.size()
	one.pane = pane
	one.size = Vector2(pane.columns, pane.rows) * float(Kit.PIECE[Kit.GLASS])
	for part: MeshInstance3D in frames + linings:
		var middle := pane.global_transform.affine_inverse() * (part.global_transform * part.get_aabb().get_center())
		if absf(middle.z) > 0.3 or not Rect2(Vector2.ZERO, one.size).grow(0.1).has_point(Vector2(middle.x, middle.y)):
			continue
		if part is BreakablePanel:
			one.frame = part
			one.wood = Kit.solid_area(part)
		else:
			one.lining.append(part)
	_all.append(one)
	if not with_blinds:
		return
	one.blind = Kit.panel(Kit.BLIND, Vector3.ZERO, Vector3.BACK, one.size.x - 2 * SLACK, one.size.y - 2 * SLACK, BLIND_THICK, _slats, _slats)
	one.blind.name = "Blind%d" % one.number
	one.blind.transform = pane.global_transform * Transform3D(Basis(), Vector3(SLACK, SLACK, 0.04))
	add_child(one.blind)
	world.adopt(one.blind)
	world.draw_up(one.blind, 1.0)
	_light(one, one.blind)


# --- what people do ---

## What somebody with these eyes could do to a window now: {window, place, node, spot, text}, or nothing.
func in_reach(eye: Vector3, ahead: Vector3, with_plank := false, held: RigidBody3D = null) -> Dictionary:
	for one in _all:
		if one.gone or eye.distance_squared_to(one.pane.global_transform * Vector3(one.size.x / 2, one.size.y / 2, 0)) > 16:
			continue
		var from := one.pane.global_transform.affine_inverse() * eye
		var way := one.pane.global_basis.inverse() * ahead
		if from.z < FACE or way.z > -0.05:
			continue
		var at := from + way * ((from.z - FACE) / -way.z)
		if at.distance_to(from) > REACH or not Rect2(Vector2.ZERO, one.size).grow(0.1).has_point(Vector2(at.x, at.y)) or _is_hidden(one, eye, at, held):
			continue
		return _offer(one, Vector2(at.x, at.y), with_plank)
	return {}


func _offer(one: Opening, at: Vector2, with_plank: bool) -> Dictionary:
	if with_plank:
		var free := _nearest(one, at, range(room_for(one)).filter(func(place: int) -> bool: return not one.boards.has(place)))
		return {} if free < 0 else {"window": one, "place": free, "node": one.blind if one.blind else one.pane, "spot": _to_blind(one, _middle(one, free)), "text": "Nail up"}
	if one.boards:
		var whole := _nearest(one, at, one.boards.keys().filter(func(place: int) -> bool: return _is_whole(one.boards[place])))
		if whole < 0:
			return {}
		var board: BreakablePanel = one.boards[whole]
		return {"window": one, "place": whole, "node": board, "spot": Vector3(_length(one) / 2, 0.06, 0), "text": "Take down"}
	if one.blind == null:
		return {}
	return {"window": one, "place": -1, "node": one.blind, "spot": _to_blind(one, one.size / 2), "text": "Close blinds" if one.goal > 0.5 else "Open blinds"}


func use_blind(one: Opening) -> void:
	if one.blind and not one.gone:
		one.goal = 1.0 - one.goal
		_light(one, one.blind)


## Puts a plank across. place: which one, or the lowest free one. False if there is none.
func nail_up(one: Opening, place := -1) -> bool:
	if place < 0:
		place = 0
		while one.boards.has(place):
			place += 1
	if one.gone or place >= room_for(one) or one.boards.has(place):
		return false
	var long := _length(one)
	var board := Kit.panel(Kit.WOOD, Vector3.ZERO, Vector3.BACK, long, 0.125, PLANK, _wood, _wood)
	board.name = "Board%d_%d" % [one.number, place]
	board.texture_offset = Vector2(place * 0.37, place * 0.125)
	var crooked := Basis(Vector3.BACK, deg_to_rad([1.2, -0.8, 0.5, -1.6, 0.9][place % 5]))
	var middle := _middle(one, place)
	board.transform = one.pane.global_transform * Transform3D(crooked, Vector3(middle.x, middle.y, FACE + PLANK + 0.007) - crooked * Vector3(long / 2, 0.0625, 0))
	add_child(board)
	world.adopt(board)
	one.boards[place] = board
	_light(one, board)
	_say("clunk", board.global_transform * Vector3(long / 2, 0.06, 0))
	return true


## Takes a plank that is still whole off the wall again: it is a loose one from now on.
func take_down(one: Opening, place := -1) -> RigidBody3D:
	for each: int in one.boards.keys():
		if place < 0 and _is_whole(one.boards[each]):
			place = each
	if not one.boards.has(place) or not _is_whole(one.boards[place]):
		return null
	var board: BreakablePanel = one.boards[place]
	var at := board.global_transform
	world.retire(board)
	board.queue_free()
	one.boards.erase(place)
	var plank := Furniture.make("plank") as RigidBody3D
	world.add_child(plank)
	plank.global_transform = Transform3D(at.basis * Basis(Vector3.RIGHT, PI / 2), at * Vector3(_length(one) / 2, 0.0625, 0.05))
	plank.sleeping = false
	props.adopt(plank)
	_say("clunk", plank.global_position)
	return plank


## How many planks fill it.
func room_for(one: Opening) -> int:
	return _rows(one) * _side_by_side(one)


func _rows(one: Opening) -> int:
	return ceili(one.size.y / PLANK_STEP - 0.001)


func _side_by_side(one: Opening) -> int:
	return ceili(one.size.x / LONGEST_PLANK - 0.001)


func _length(one: Opening) -> float:
	return snappedf(one.size.x / _side_by_side(one) + 2 * OVER, Kit.PIECE[Kit.WOOD])


func _middle(one: Opening, place: int) -> Vector2:
	var across := _side_by_side(one)
	return one.size * Vector2((place % across + 0.5) / across, (place / across + 0.5) / _rows(one))


func _to_blind(one: Opening, at: Vector2) -> Vector3:
	return (one.blind if one.blind else one.pane).global_transform.affine_inverse() * (one.pane.global_transform * Vector3(at.x, at.y, FACE))


func _nearest(one: Opening, at: Vector2, places: Array) -> int:
	var best := -1
	for place: int in places:
		if best < 0 or _middle(one, place).distance_to(at) < _middle(one, best).distance_to(at):
			best = place
	return best


func _is_whole(board: BreakablePanel) -> bool:
	return board.hole_area() == 0.0


## Something solid that isn't part of the window stands in between.
func _is_hidden(one: Opening, eye: Vector3, at: Vector3, held: RigidBody3D = null) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(eye, one.pane.global_transform * at, 1)
	for player: CollisionObject3D in get_tree().get_nodes_in_group(&"players"):
		ray.exclude += [player.get_rid()]
	if held:
		ray.exclude.append(held.get_rid())
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	return hit and not hit.collider in one.panels()


func _physics_process(delta: float) -> void:
	for one in _all:
		if one.blind and not one.gone and one.blind.get_drawn() != one.goal:
			world.draw_up(one.blind, move_toward(one.blind.get_drawn(), one.goal, delta / PULL_TIME))
	for one in _doomed:
		_fall_out(one)
	_doomed.clear()


# --- how it breaks ---

func _find_walls(one: Opening) -> void:
	var rect := Rect2(Vector2.ZERO, one.size).grow(RIM)
	var spots: Array[Vector2] = []
	for i in roundi(one.size.x / SPOT):
		spots.append(Vector2((i + 0.5) * SPOT, rect.position.y))
		spots.append(Vector2((i + 0.5) * SPOT, rect.end.y))
	for i in roundi(one.size.y / SPOT):
		spots.append(Vector2(rect.position.x, (i + 0.5) * SPOT))
		spots.append(Vector2(rect.end.x, (i + 0.5) * SPOT))
	for spot in spots:
		var ray := PhysicsRayQueryParameters3D.create(one.pane.global_transform * Vector3(spot.x, spot.y, FACE + 0.02), one.pane.global_transform * Vector3(spot.x, spot.y, -0.3), 1)
		var hit := get_world_3d().direct_space_state.intersect_ray(ray)
		if hit.is_empty() or not hit.collider is BreakablePanel:
			continue
		var wall: BreakablePanel = hit.collider
		if not one.holds.has(wall):
			one.holds[wall] = []
		one.holds[wall].append(_cell(wall, hit.position - one.pane.global_basis.z * 0.01))
		one.full += 1


func _cell(wall: BreakablePanel, at: Vector3) -> Vector2i:
	var inside := wall.to_local(at) / float(Kit.PIECE[wall.panel_material])
	return Vector2i(floori(inside.x), floori(inside.y))


func _on_pieces_broken(panel: BreakablePanel, places: PackedVector3Array, _blast: bool) -> void:
	var broken := {}
	for one in _all:
		if panel == one.frame and not one.gone and Kit.solid_area(panel) - panel.hole_area() < one.wood * WOOD_LEFT:
			_doom(one)
		if one.gone or not one.holds.has(panel):
			continue
		if broken.is_empty():
			for place in places:
				broken[_cell(panel, place)] = true
		one.holds[panel] = one.holds[panel].filter(func(cell: Vector2i) -> bool: return not broken.has(cell))
		var left := 0
		for cells: Array in one.holds.values():
			left += cells.size()
		if left < one.full * HOLD:
			_doom(one)


func _on_exploded(panel: BreakablePanel, at: Vector3, _normal: Vector3, heavy: bool) -> void:
	for one in _all:
		if one.gone:
			continue
		var near := one.pane.global_transform.affine_inverse() * at
		var beside := near - Vector3(clampf(near.x, 0, one.size.x), clampf(near.y, 0, one.size.y), 0)
		if panel in one.panels() or beside.length() < (BLAST.y if heavy else BLAST.x):
			_doom(one)


## Not at once: the world is in the middle of telling what broke.
## A repaired pane, frame and lining belong to the same opening.
func restore(panel: BreakablePanel) -> bool:
	for one in _all:
		if panel not in one.panels():
			continue
		_doomed.erase(one)
		one.gone = false
		for part in one.lining:
			part.show()
		for part in one.panels():
			world.repair(part)
		return true
	return false


func repair_support(panel: BreakablePanel) -> void:
	for one in _all:
		if one.holds.has(panel):
			one.holds.clear()
			one.full = 0
			_find_walls(one)


func _doom(one: Opening) -> void:
	if not one in _doomed:
		_doomed.append(one)


func _fall_out(one: Opening) -> void:
	one.gone = true
	for panel: BreakablePanel in one.panels():
		world.wreck(panel)
	if debris and one.frame:
		var edge := one.size.x + one.size.y
		for i in int(edge * 8):
			var along := randf() * edge
			var at := Vector3(along, one.size.y * (i % 2), 0) if along < one.size.x else Vector3(one.size.x * (i % 2), along - one.size.x, 0)
			debris.throw(one.pane.global_transform * at, one.pane.global_basis.z * randf_range(-3, 3) + Vector3(randf_range(-1, 1), randf_range(0, 2), randf_range(-1, 1)), Kit.WOOD, randf_range(0.06, 0.16))
	for part in one.lining:
		part.hide() # kept for host repairs
	fell_out.emit(one)


# --- how it looks and sounds ---

func _light(one: Opening, panel: BreakablePanel) -> void:
	var light := BakedLight.around(world, one.pane.global_transform * Vector3(one.size.x / 2, one.size.y / 2, 0.5))
	var color: Color = light[0]
	var bright := color.get_luminance()
	if bright > 0.0 and bright < Props.DIMMEST:
		color *= Props.DIMMEST / bright
	panel.set_instance_shader_parameter("around", Vector3(color.r, color.g, color.b))
	panel.set_instance_shader_parameter("around_way", light[1])


func _say(what: String, at: Vector3) -> void:
	if PropSounds.are_made():
		_voice.global_position = at
		_voice.stream = PropSounds.wave(what)
		_voice.play()
