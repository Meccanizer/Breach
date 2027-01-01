extends MultiMeshInstance3D
## Draws the small loose pieces of a world in one go, as flat pictures in chunky pixels. How they fly, bounce and lie is
## decided in the core. Particles draws the small ones, Debris the chunks.

enum Form { GRIT, SPARK, SPLINTER, FLAKE, EMBER, GLINT, CHUNK } ## as in core/include/core/bits.h

const MOST := [2048, 512] ## as many as the core keeps
const CELL := 16 ## pixels of one picture
const CHUNKS := 5 ## different pictures of each material, then two of splinters and one of a flake
const COLUMNS := CHUNKS + 3
const HIGH := [0.8, 0.24, 0.72, 0.62, 0.8, 0.2, 0.6] ## of a chunk, as a share of its width, by wall material and flesh
const FLAT := [0.16, 0.9, 0.42, 0.9, 0.9, 0.5, 0.7] ## how high it still is when it lies there
const CROOKED := [0.42, 0.10, 0.30, 0.16, 0.26, 0.06, 0.30]
const PAPER := 2 ## the material whose chunks have a light side

static var _pictures: ImageTexture

var world: GameWorld
var chunks := false


func _init(of: GameWorld = null, large := false) -> void:
	world = of
	chunks = large


func _ready() -> void:
	top_level = true
	var card := QuadMesh.new()
	card.size = Vector2.ONE
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.use_custom_data = true
	multimesh.mesh = card
	multimesh.instance_count = MOST[int(chunks)]
	multimesh.visible_instance_count = 0
	if _pictures == null:
		_pictures = make_pictures()
	var paint := ShaderMaterial.new()
	paint.shader = load("res://shaders/bit.gdshader")
	paint.set_shader_parameter("pictures", _pictures)
	paint.set_shader_parameter("flat_by_look", PackedFloat32Array(FLAT))
	material_override = paint
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	custom_aabb = AABB(Vector3.ONE * -500, Vector3.ONE * 1000)


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if world and camera:
		world.draw_bits(multimesh, chunks, camera.global_position, -camera.global_basis.z, Engine.get_physics_interpolation_fraction())


## One row for each material. Gray, as bright as that pixel is next to the piece's own color: 2/3 is the color itself.
static func make_pictures() -> ImageTexture:
	var dice := RandomNumberGenerator.new()
	dice.seed = 5
	var image := Image.create(CELL * COLUMNS, CELL * HIGH.size(), false, Image.FORMAT_LA8)
	for look in HIGH.size():
		for column in COLUMNS:
			var high: float = HIGH[look]
			var crooked: float = CROOKED[look]
			if column >= CHUNKS:
				high = 0.16 if column < CHUNKS + 2 else 0.8
				crooked = 0.05 if column < CHUNKS + 2 else 0.25
			_draw(image, Vector2i(column, look) * CELL, _outline(dice, high, crooked), look, dice)
	return ImageTexture.create_from_image(image)


## Eight corners around the middle, for a piece as wide as the picture.
static func _outline(dice: RandomNumberGenerator, high: float, crooked: float) -> PackedVector2Array:
	var corners := PackedVector2Array()
	for corner: Vector2 in [Vector2(-1, -0.5), Vector2(-0.6, -1), Vector2(0.5, -1), Vector2(1, -0.6), Vector2(1, 0.5), Vector2(0.6, 1), Vector2(-0.5, 1), Vector2(-1, 0.6)]:
		var off := Vector2(1.0 - dice.randf() * crooked * 1.6, 1.0 - dice.randf() * crooked * 1.6)
		corners.append((corner * off * Vector2(0.5, 0.5 * high) + Vector2(0.5, 0.5)) * CELL)
	return corners


static func _draw(image: Image, at: Vector2i, outline: PackedVector2Array, look: int, dice: RandomNumberGenerator) -> void:
	var inside := func(x: int, y: int) -> bool: return Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), outline)
	var split := dice.randf_range(0.3, 0.7) # two faces meet somewhere along it
	for y in CELL:
		for x in CELL:
			if not inside.call(x, y):
				continue
			var edge_above: bool = not inside.call(x, y - 1)
			var edge_below: bool = not inside.call(x, y + 1)
			var edge_beside: bool = not inside.call(x - 1, y) or not inside.call(x + 1, y)
			var tone := 1.0 if x < split * CELL else 0.82
			match look:
				Kit.GLASS: # mostly see-through, with bright edges
					if not (edge_above or edge_below or edge_beside) and (x + y) % 2 == 0:
						continue
					tone = 1.5 if edge_above or edge_beside else 1.1 if (x - y + 20) % 7 == 0 else 0.7
				Kit.WOOD, Kit.BLIND:
					tone *= 1.0 if (y + int(sin(x * 0.7) * 0.8)) % 2 == 0 else 0.74
					tone = 1.25 if edge_above else tone
				PAPER: # white plaster between two sheets
					tone = 1.25 if edge_above else 0.66 if edge_below else tone * dice.randf_range(0.9, 1.05)
				_:
					tone *= dice.randf_range(0.78, 1.1)
					tone = tone * 1.25 if edge_above else tone * 0.62 if edge_below else tone
			image.set_pixel(at.x + x, at.y + y, Color(tone / 1.5, tone / 1.5, tone / 1.5, 1.0))
