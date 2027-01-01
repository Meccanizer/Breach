class_name Surfaces
## The world's materials, saved in res://art/materials so scenes share them.

const DIR := "res://art/materials/"
## The torn rim of the outer layer, by wall material: splinters, brown paper, plaster, chipped stone.
const TORN := [Color.WHITE, Color(0.74, 0.60, 0.42), Color(0.60, 0.49, 0.34), Color(0.70, 0.66, 0.57), Color(0.66, 0.65, 0.60)]


## size: how many meters the picture covers. called: its own name, for a picture that is used in more than one color.
static func make(file: String, size: Vector2, roughness: float, shine: float, bumps := 1.0, tint := Color.WHITE, called := "") -> ShaderMaterial:
	var picture: Texture2D = load("res://art/textures/%s.png" % file)
	return _save(of(picture, load("res://art/textures/%s_n.png" % file), size, roughness, shine, bumps, tint), called if called else file)


static func of(picture: Texture2D, normals: Texture2D, size: Vector2, roughness: float, shine: float, bumps := 1.0,
		tint := Color.WHITE) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/pixel_lit.gdshader")
	m.set_shader_parameter("picture", picture)
	if normals:
		m.set_shader_parameter("bumps", normals)
	m.set_shader_parameter("bump_strength", bumps if normals else 0.0)
	m.set_shader_parameter("repeat_per_meter", Vector2.ONE / size)
	m.set_shader_parameter("roughness", roughness)
	m.set_shader_parameter("shine", shine)
	m.set_shader_parameter("tint", tint)
	return m


## A breakable wall that looks different from behind.
static func two(front: ShaderMaterial, back: ShaderMaterial) -> ShaderMaterial:
	if front == back:
		return front
	var file := "%s_and_%s" % [_name(front), _name(back)]
	if ResourceLoader.has_cached(DIR + file + ".tres"):
		return load(DIR + file + ".tres")
	var m: ShaderMaterial = front.duplicate()
	m.shader = load("res://shaders/pixel_lit_two_faces.gdshader")
	for part: String in ["picture", "bumps", "bump_strength", "repeat_per_meter", "tint", "roughness", "shine"]:
		m.set_shader_parameter("back_" + part, back.get_shader_parameter(part))
	return _save(m, file)


## The outer layer of a breakable wall, with what lies under it: `core` shows wherever the layer is torn off.
## keep: save it for the scenes, which only the builders do.
static func over(face: Material, core: Material, kind: int, keep := true) -> Material:
	if kind == Kit.GLASS or kind == Kit.BLIND or not (face is ShaderMaterial and core is ShaderMaterial):
		return face
	var file := "%s_on_%s" % [_name(face), _name(core)]
	if keep and ResourceLoader.has_cached(DIR + file + ".tres"):
		return load(DIR + file + ".tres")
	var m: ShaderMaterial = face.duplicate()
	m.set_shader_parameter("has_core", true)
	for part: String in ["picture", "bumps", "repeat_per_meter", "tint"]:
		m.set_shader_parameter("core_" + part, core.get_shader_parameter(part))
	m.set_shader_parameter("torn_color", TORN[kind])
	return _save(m, file) if keep else m


## What broken glass flies as.
static func glass() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.75, 0.85, 0.80, 0.16)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.08
	m.metallic_specular = 0.7
	return _save(m, "glass")


## Window glass with its bars' dust, for one size of window. across: panes side by side, bar: height of the crossbar.
static func pane(width: float, height: float, across: int, bar: float) -> ShaderMaterial:
	var file := "pane_%dx%d_%d" % [roundi(width * 100), roundi(height * 100), across]
	if ResourceLoader.has_cached(DIR + file + ".tres"):
		return load(DIR + file + ".tres")
	var m: ShaderMaterial = load("res://art/sky/glass_proposal.tres").duplicate()
	m.set_shader_parameter("pane", Vector4(width, height, across, bar))
	return _save(m, file)


static func bulb() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color.BLACK
	m.emission_enabled = true
	m.emission = Color(1, 0.86, 0.5)
	m.emission_energy_multiplier = 6
	return _save(m, "bulb")


## The same look for props, whose texture coordinates run 0 to 1 over the whole object.
static func for_prop(base: ShaderMaterial, meters: Vector2, tint := Color.WHITE, two_sided := false) -> ShaderMaterial:
	var m: ShaderMaterial = base.duplicate()
	m.set_shader_parameter("repeat_per_meter", base.get_shader_parameter("repeat_per_meter") * meters)
	m.set_shader_parameter("tint", tint)
	if two_sided:
		m.shader = load("res://shaders/pixel_lit_two_sided.gdshader")
	return m


static func _name(m: Material) -> String:
	return m.resource_path.get_file().get_basename()


static func _save(m: Material, file: String) -> Material:
	var path := DIR + file + ".tres"
	ResourceSaver.save(m, path)
	m.take_over_path(path)
	return m
