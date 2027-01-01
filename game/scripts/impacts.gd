class_name Impacts
extends Node3D
## What happens where something hits: chips and chunks, and marks on things that don't break. Dust is part of the world's smoke, and for things Props raises it.

const MARK_LIMIT := 64 ## the oldest goes first
const MARK_SIZE := 0.09
const MOST_CHUNKS := 120 ## thrown by one explosion, however large the hole
const FALLS := 60 ## this many pieces at once are more than a bullet knocks out: the thing falls apart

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
		world.pieces_broken.connect(_on_pieces_broken)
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


func _on_pieces_broken(panel: BreakablePanel, places: PackedVector3Array, blast: bool) -> void:
	if places.is_empty():
		return
	var kind := panel.panel_material
	var size: float = Kit.PIECE[kind]
	var front := panel.global_basis.z
	if particles and not blast:
		for side: float in [1.0, -1.0]:
			particles.hit(places[0] + front * side * 0.08, front * side, kind, places.size() * size * size)
	if debris == null:
		return
	var middle := Vector3.ZERO
	for place in places:
		middle += place / places.size()
	if not blast and places.size() < FALLS: # what a bullet knocks out mostly falls out of the back
		for i in mini(places.size(), 3):
			var side := front * (-1.0 if randf() < 0.65 else 1.0)
			debris.throw(places[i] + side * 0.08, side * randf_range(0.6, 2.0) + Vector3.UP * randf_range(0, 0.8), kind, size * randf_range(0.5, 0.9))
		return
	var force := 1.0 if blast else 0.35
	for i in mini(places.size(), MOST_CHUNKS if blast else MOST_CHUNKS / 2):
		var place := places[randi() % places.size()]
		var side := front * (1.0 if randf() < 0.6 else -1.0)
		var out := (place - middle) * 1.4 * force
		debris.throw(place + side * 0.1, (side * randf_range(1.0, 5.0) + Vector3.UP * randf_range(0.2, 2.4)) * force + out, kind, clampf(size * randf_range(0.5, 1.3), 0.03, 0.16))


func _mark(pos: Vector3, normal: Vector3) -> void:
	var up := Vector3.UP if absf(normal.y) < 0.9 else Vector3.RIGHT
	var place := Transform3D(Basis.looking_at(-normal, up).rotated(normal, randi_range(0, 3) * PI / 2), pos + normal * 0.004)
	_marks.multimesh.set_instance_transform(_next_mark, place)
	_next_mark = (_next_mark + 1) % MARK_LIMIT
	_made = mini(_made + 1, MARK_LIMIT)
	_marks.multimesh.visible_instance_count = _made
