extends RefCounted
## Purely visual attachments. No physics bodies or changes to hit capsules.
## Chest and hips face local +Z. Loot models lie flat, long axis along X.
const FRONT := Basis(Vector3.RIGHT, PI / 2)
const BACK := Basis(Vector3.RIGHT, -PI / 2)
const UPRIGHT := Basis(Vector3.BACK, PI / 2) * FRONT
var bits := -1
var spare := 0 ## three bits of magazines for every gun
var mounts := {}
var models := {}
var guns := {} # core gun number -> item
var _body: AvatarBody
var _gun := -2
var _hand := ""


func _init(body: AvatarBody) -> void:
	_body = body


func _mount(bone: String) -> Node3D:
	if bone == "Grip":
		return _body._hold_node
	if not mounts.has(bone):
		var socket := BoneAttachment3D.new()
		socket.name = "Gear" + bone
		_body.skeleton.add_child(socket)
		socket.bone_name = bone
		mounts[bone] = socket
	return mounts[bone]


func _attach(item: String, bone: String, at: Vector3, turn: Basis, key := "") -> void:
	if key.is_empty():
		key = item
	var part: MeshInstance3D = models.get(key)
	var socket := _mount(bone)
	if not part:
		var model := Loot._model(item)
		part = MeshInstance3D.new()
		part.name = item
		part.mesh = model.mesh
		part.material_override = model.look
		AvatarBody._draw_as_moving(part)
		socket.add_child(part)
		_body.meshes.append(part)
		models[key] = part
	elif part.get_parent() != socket:
		part.reparent(socket, false)
	part.transform = Transform3D(turn, at - turn * part.get_aabb().get_center())
	part.show()


## The vests worn, shaped around each soldier's clothes by builders/vests.py: light0 is the light one on team 0.
const WORN := "res://art/items/vest_worn.json"
static var _worn := {} ## by kind and team: the mesh


## A vest on the back of this soldier, bent with the body bone for bone, as the clothes under it are.
func _wear(item: String) -> void:
	var part: MeshInstance3D = models.get(item)
	if not part:
		var clothes: MeshInstance3D = _body._pieces["Torso"]
		part = MeshInstance3D.new()
		part.name = item
		part.mesh = _vest_mesh(item.trim_prefix("vest_") + str(_body.team), clothes.skin)
		part.material_override = Loot._model(item).look
		AvatarBody._draw_as_moving(part)
		_body.skeleton.add_child(part)
		part.skin = clothes.skin
		part.skeleton = NodePath("..")
		_body.meshes.append(part)
		models[item] = part
	part.show()


static func _vest_mesh(which: String, skin: Skin) -> ArrayMesh:
	if _worn.has(which):
		return _worn[which]
	var about: Dictionary = (load(WORN) as JSON).data[which]
	var binds := {}
	for i in skin.get_bind_count():
		binds[String(skin.get_bind_name(i))] = i
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var spots := PackedVector2Array()
	var tangents := PackedFloat32Array() # the cloth has no bumps, so any direction along it will do
	for i in range(0, about.position.size(), 3):
		points.append(Vector3(about.position[i], about.position[i + 1], about.position[i + 2]))
		normals.append(Vector3(about.normal[i], about.normal[i + 1], about.normal[i + 2]).normalized())
		var along := normals[-1].cross(Vector3.UP if absf(normals[-1].y) < 0.9 else Vector3.RIGHT).normalized()
		tangents.append_array(PackedFloat32Array([along.x, along.y, along.z, 1.0]))
	for i in range(0, about.uv.size(), 2):
		spots.append(Vector2(about.uv[i], about.uv[i + 1]))
	var bones := PackedInt32Array()
	for i: float in about.bone:
		bones.append(binds[about.bones[int(i)]])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_TEX_UV] = spots
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = PackedFloat32Array(about.weight)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_worn[which] = mesh
	return mesh


func update(items: int, magazines := 0) -> void:
	if items == bits and magazines == spare:
		return
	spare = magazines
	bits = items
	guns.clear()
	for part: MeshInstance3D in models.values():
		part.hide()
	for gun in Gear.GUNS:
		if has(gun):
			guns[Gear.stats_of(gun).gun] = gun
	var helmet := has("helmet")
	for piece: String in ["Helmet", "Visor", "FlatCap"]:
		if _body._pieces.has(piece):
			_body._pieces[piece].visible = not helmet if piece == "FlatCap" else helmet
	if helmet and not _body._pieces.has("Helmet"):
		_attach("helmet", "Head", Vector3(0, 0.185, 0.015), Basis.IDENTITY)
	for vest: String in ["vest_light", "vest_heavy"]:
		if has(vest):
			_wear(vest)
	if has("plank"):
		_attach("plank", "Chest", Vector3(0.17, -0.085, -0.21 - _proud()), UPRIGHT)
	var slot := 0
	for i in Gear.GUNS.size():
		var count := (magazines >> (3 * i)) & 7
		for j in count:
			if slot >= 6: # there is no more room to see them on a belt
				break
			var ammo := "ammo_" + Gear.GUNS[i]
			var angle := (slot - 2.5) * 0.365
			if has("vest_heavy"):
				angle += 0.42 * signf(angle) # its guard hangs in front
			var offset := Vector3(0.19 * sin(angle), 0.02, 0.153 * cos(angle))
			_attach(ammo, "Hips", offset, Basis(Vector3.UP, angle) * UPRIGHT.scaled_local(Vector3(0.75, 1, 0.66)), ammo + str(j))
			slot += 1
	_gun = -3 # force the stowed set to follow the new loadout
	present(_hand)


func has(item: String) -> bool:
	return bits & (1 << Gear.ITEMS.keys().find(item)) != 0


## How much further out what hangs on the chest has to be, over a vest.
func _proud() -> float:
	return 0.06 if has("vest_heavy") else 0.04 if has("vest_light") else 0.0


## Use the gun actually in the animated hand, including while switching.
func present(hand: String) -> void:
	if _body.medkit:
		hand = "medkit"
	elif (hand in Match.CHARGES or hand in Gear.GRENADES) and not has(hand):
		hand = ""
	var gun := _body.gun if not hand else -1
	if _body._gun_node:
		_body._gun_node.visible = gun >= 0 and guns.has(gun)
	if _gun == gun and _hand == hand:
		return
	_gun = gun
	_hand = hand
	var sling := 0
	for id: int in guns:
		var item: String = guns[id]
		if id == gun:
			if models.has(item):
				models[item].hide()
		elif item in Gear.SIDEARMS:
			_attach(item, "RightUpperLeg", Vector3(0.117, 0.16, 0), Basis(Vector3.UP, PI / 2) * UPRIGHT)
		else:
			var side := 1 if sling == 0 else -1
			_attach(item, "Chest", Vector3(0.093 * side, -0.12, -0.19 - _proud() - sling * 0.066), Basis(Vector3.BACK, PI / 2 + 0.24 * side) * BACK)
			sling += 1
	if has("medkit"):
		_attach("medkit", "Hips", Vector3(0.02, 0.02, -0.149), BACK)
		models.medkit.visible = hand != "medkit"
	for i in Gear.GRENADES.size():
		var grenade: String = Gear.GRENADES[i]
		if has(grenade):
			if hand == grenade:
				_attach(grenade, "Grip", Vector3(0, -0.02, -0.05), UPRIGHT)
			else:
				_attach(grenade, "Hips", Vector3(0.195, 0.02, 0.065 + i * 0.075), UPRIGHT)
	for item in Match.CHARGES:
		if has(item):
			if item == hand:
				_attach(item, "Grip", Vector3(0, -0.02, -0.075), FRONT)
			elif item == "strip":
				_attach(item, "Hips", Vector3(-0.2, 0.015, -0.025), Basis(Vector3.UP, -PI / 2) * UPRIGHT)
			else:
				_attach(item, "Chest", Vector3(-0.204 - _proud() * 0.35, 0.015, -0.04), Basis(Vector3.UP, -PI / 2) * UPRIGHT)
	if hand == "detonator":
		_attach(hand, "Grip", Vector3(0, -0.02, -0.055), Basis.IDENTITY)
	elif models.has("detonator"):
		models.detonator.hide()
