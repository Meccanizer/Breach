class_name Impacts
extends Node3D
## What happens where something hits: chips and chunks, and marks on things that don't break. Dust is part of the world's smoke, and for things Props raises it.

const MARK_LIMIT := 64 ## the oldest goes first
const MARK_SIZE := 0.09
const MOST_CHUNKS := 120 ## thrown by one explosion, however large the hole
const FRAGMENTS_PER_BREAK := 16

@export var world: GameWorld
@export var debris: Debris
@export var particles: Particles
@export var props: Props ## these show their own damage

var _marks: MultiMeshInstance3D
var _next_mark := 0
var _made := 0


func _ready() -> void:
	top_level = true
	var card := QuadMesh.new()
	card.size = Vector2.ONE * MARK_SIZE
	_marks = MultiMeshInstance3D.new()
	_marks.multimesh = MultiMesh.new()
	_marks.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_marks.multimesh.mesh = card
	_marks.multimesh.instance_count = MARK_LIMIT
	_marks.multimesh.visible_instance_count = 0
	_marks.material_override = ShaderMaterial.new()
	_marks.material_override.shader = load("res://shaders/mark.gdshader")
	_marks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marks.custom_aabb = AABB(Vector3.ONE * -500, Vector3.ONE * 1000)
	add_child(_marks)
	if world:
		world.panel_hit.connect(_on_panel_hit)
		world.panel_fragments.connect(_on_panel_fragments)
		world.exploded.connect(_on_exploded)
		world.box_hit.connect(func(pos: Vector3, normal: Vector3, box: int, _damage: float, _way: Vector3) -> void:
			var what := world.box_kind(box)
			if what == 0 or props and props.owns(box): # the shot broke it, or it is a thing, which shows its own damage
				return
			_on_solid_hit(pos, normal, Kit.CONCRETE)
			if what == 2:
				world.raise_dust(pos, normal, Kit.CONCRETE))


func marks() -> int:
	return _marks.multimesh.visible_instance_count


func _on_panel_hit(panel: BreakablePanel, pos: Vector3, normal: Vector3, _hit: int) -> void:
	_small_burst(pos, normal, panel.panel_material) # the wall itself shows the dent


func _on_solid_hit(pos: Vector3, normal: Vector3, kind: int) -> void:
	_mark(pos, normal)
	_small_burst(pos, normal, kind)


func _small_burst(pos: Vector3, normal: Vector3, kind: int) -> void:
	if debris:
		debris.burst(pos, normal, kind, randi_range(6, 9), 2.8, 0.018)
	if particles:
		particles.hit(pos, normal, kind)


func _on_exploded(panel: BreakablePanel, pos: Vector3, normal: Vector3, heavy: bool) -> void:
	if particles:
		particles.explode(pos, normal, panel.panel_material if panel else Kit.CONCRETE, 1.25 if heavy else 0.85)


func _on_panel_fragments(panel: BreakablePanel, places: PackedVector3Array, drops: PackedVector3Array, blast: bool) -> void:
	var kind := panel.panel_material
	var size: float = Kit.PIECE[kind]
	var front := panel.global_basis.z
	var fallen := {}
	for place in drops:
		fallen[place] = true
	var knocked_out := PackedVector3Array()
	for place in places:
		if not fallen.has(place):
			knocked_out.append(place)
	if particles and not blast and not knocked_out.is_empty():
		for side: float in [1.0, -1.0]:
			particles.hit(knocked_out[0] + front * side * 0.08, front * side, kind, knocked_out.size() * size * size)
	if debris == null:
		return
	if kind in [Kit.WOOD, Kit.BRICK, Kit.CONCRETE] or (kind == Kit.DRYWALL and blast):
		_throw_fragments(panel, knocked_out, blast, false)
	if kind in [Kit.WOOD, Kit.DRYWALL, Kit.BRICK, Kit.CONCRETE]:
		_throw_fragments(panel, drops, false, true)
	else:
		var count := mini(drops.size(), FRAGMENTS_PER_BREAK)
		for i in count:
			@warning_ignore("integer_division")
			debris.throw(drops[i * drops.size() / count], front * randf_range(-0.25, 0.25), kind, size)
	if knocked_out.is_empty():
		return
	var middle := Vector3.ZERO
	for place in knocked_out:
		middle += place / knocked_out.size()
	var force := 1.0 if blast else 0.35
	for i in mini(knocked_out.size(), MOST_CHUNKS if blast else 3):
		var place := knocked_out[randi() % knocked_out.size()]
		var side := front * (1.0 if randf() < 0.6 else -1.0)
		var out := (place - middle) * 1.4 * force
		debris.throw(place + side * 0.1, (side * randf_range(1.0, 5.0) + Vector3.UP * randf_range(0.2, 2.4)) * force + out, kind, clampf(size * randf_range(0.5, 1.3), 0.03, 0.16))


## Pack adjacent removed cells into visible pieces without filling gaps in the original wall.
func _throw_fragments(panel: BreakablePanel, places: PackedVector3Array, blast: bool, falling: bool) -> void:
	if places.is_empty():
		return
	var kind := panel.panel_material
	var piece: float = Kit.PIECE[kind]
	var upright := kind == Kit.WOOD and (panel.hinge > 0 or panel.columns * 2 < panel.rows)
	var limit := Vector2i(2, 2) # concrete
	match kind:
		Kit.WOOD: limit = Vector2i(2, 14) if upright else Vector2i(14, 2)
		Kit.DRYWALL: limit = Vector2i(5, 5)
		Kit.BRICK: limit = Vector2i(2, 1)
	var max_length := limit.y if upright else limit.x
	var max_width := limit.x if upright else limit.y
	var along := Vector2i.DOWN if upright else Vector2i.RIGHT
	var across := Vector2i.RIGHT if upright else Vector2i.DOWN
	var cells: Dictionary[Vector2i, bool] = {}
	var into_panel := panel.global_transform.affine_inverse()
	for place in places:
		var local := into_panel * place
		cells[Vector2i(floori(local.x / piece), floori(local.y / piece))] = true
	var starts := cells.keys()
	starts.sort()
	var fragments: Array[Rect2i] = []
	for start: Vector2i in starts:
		if not cells.has(start):
			continue
		var length := 1
		while length < max_length and cells.has(start + along * length):
			length += 1
		var width := 1
		while width < max_width:
			var next := start + across * width
			var full := true
			for j in length:
				if not cells.has(next + along * j):
					full = false
					break
			if not full:
				break
			width += 1
		var span := along * length + across * width
		for y in span.y:
			for x in span.x:
				cells.erase(start + Vector2i(x, y))
		fragments.append(Rect2i(start, span))
	var count := mini(fragments.size(), FRAGMENTS_PER_BREAK)
	var basis := panel.global_basis.orthonormalized()
	for i in count:
		@warning_ignore("integer_division")
		var fragment := fragments[i * fragments.size() / count]
		var face_size := Vector2(fragment.size) * piece
		var center := Vector2(fragment.position) * piece + face_size * 0.5
		var thickness := panel.thickness
		if kind == Kit.WOOD:
			face_size *= Vector2(0.74, 0.95) if upright else Vector2(0.95, 0.74)
		elif kind == Kit.DRYWALL:
			thickness = minf(thickness, 0.045)
		var place := panel.to_global(Vector3(center.x, center.y, -panel.thickness * 0.5))
		var speed := Vector3.ZERO
		if falling:
			# Tip off the wall face so fragments clear the remaining sill as they fall.
			if absf(basis.z.y) < 0.8:
				speed = basis.z * (1.0 if randf() < 0.5 else -1.0) * randf_range(0.4, 0.75)
		else:
			speed = basis.z * (1.0 if randf() < 0.5 else -1.0) * randf_range(0.55, 1.45)
			if blast:
				speed = speed * 2.5 + Vector3.UP * randf_range(0.1, 2.0)
		debris.throw_fragment(panel, Transform3D(basis, place), Vector3(face_size.x, face_size.y, thickness * 0.86),
			center, upright, speed)


func _mark(pos: Vector3, normal: Vector3) -> void:
	var up := Vector3.UP if absf(normal.y) < 0.9 else Vector3.RIGHT
	var place := Transform3D(Basis.looking_at(-normal, up).rotated(normal, randi_range(0, 3) * PI / 2), pos + normal * 0.004)
	_marks.multimesh.set_instance_transform(_next_mark, place)
	_next_mark = (_next_mark + 1) % MARK_LIMIT
	_made = mini(_made + 1, MARK_LIMIT)
	_marks.multimesh.visible_instance_count = _made
