extends RefCounted
## How a gun looks, the same in the player's hands, on others and on the floor. Everybody who shows one asks here.

const SHADER := preload("res://shaders/gun.gdshader")


## model: path of the gun's file, whose pictures lie beside it. turned: how the mesh was turned away from how a gun is held.
static func of(model: String, turned := Basis()) -> ShaderMaterial:
	var files := model.get_basename()
	var look := ShaderMaterial.new()
	look.shader = SHADER
	look.set_shader_parameter("picture", load(files + "_color.png"))
	look.set_shader_parameter("surface", load(files + "_orm.png"))
	if ResourceLoader.exists(files + "_kinds.res"): # without it, all is as the color picture has it
		look.set_shader_parameter("kinds", load(files + "_kinds.res"))
	look.set_shader_parameter("upright", turned.inverse())
	return look
