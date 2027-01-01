extends RefCounted
## Purely visual attachments. No physics bodies or changes to hit capsules.
## Chest and hips face local +Z. Loot models lie flat, long axis along X.
const FRONT := Basis(Vector3.RIGHT, PI / 2)
const BACK := Basis(Vector3.RIGHT, -PI / 2)
const UPRIGHT := Basis(Vector3.BACK, PI / 2) * FRONT
var bits := -1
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


func update(items: int) -> void:
	if items == bits:
		return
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
	for vest in ["vest_light", "vest_heavy"]:
		if has(vest):
			_attach(vest, "Chest", Vector3(0, 0.052, 0.128), FRONT)
	if has("plank"):
		_attach("plank", "Chest", Vector3(0.17, -0.085, -0.21), UPRIGHT)
	var slot := 0
	for i in Gear.GUNS.size():
		var count := (items >> (Gear.ITEMS.size() + 3 * i)) & 7
		for j in count:
			var ammo := "ammo_" + Gear.GUNS[i]
			var angle := (slot - 2.5) * 0.365
			var offset := Vector3(0.19 * sin(angle), 0.02, 0.153 * cos(angle))
			_attach(ammo, "Hips", offset, Basis(Vector3.UP, angle) * UPRIGHT.scaled_local(Vector3(0.75, 1, 0.66)), ammo + str(j))
			slot += 1
	_gun = -3 # force the stowed set to follow the new loadout
	present(_hand)


func has(item: String) -> bool:
	return bits & (1 << Gear.ITEMS.keys().find(item)) != 0


## Use the gun actually in the animated hand, including while switching.
func present(hand: String) -> void:
	if _body.medkit:
		hand = "medkit"
	elif (hand in Match.CHARGES or hand == "smoke") and not has(hand):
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
		elif item == "pistol":
			_attach(item, "RightUpperLeg", Vector3(0.117, 0.16, 0), Basis(Vector3.UP, PI / 2) * UPRIGHT)
		else:
			var side := 1 if sling == 0 else -1
			_attach(item, "Chest", Vector3(0.093 * side, -0.12, -0.19 - sling * 0.066), Basis(Vector3.BACK, PI / 2 + 0.24 * side) * BACK)
			sling += 1
	if has("medkit"):
		_attach("medkit", "Hips", Vector3(0.02, 0.02, -0.149), BACK)
		models.medkit.visible = hand != "medkit"
	if has("smoke"):
		if hand == "smoke":
			_attach("smoke", "Grip", Vector3(0, -0.02, -0.05), UPRIGHT)
		else:
			_attach("smoke", "Hips", Vector3(0.195, 0.02, 0.065), UPRIGHT)
	for item in Match.CHARGES:
		if has(item):
			if item == hand:
				_attach(item, "Grip", Vector3(0, -0.02, -0.075), FRONT)
			elif item == "strip":
				_attach(item, "Hips", Vector3(-0.2, 0.015, -0.025), Basis(Vector3.UP, -PI / 2) * UPRIGHT)
			else:
				_attach(item, "Chest", Vector3(-0.204, 0.015, -0.04), Basis(Vector3.UP, -PI / 2) * UPRIGHT)
	if hand == "detonator":
		_attach(hand, "Grip", Vector3(0, -0.02, -0.055), Basis.IDENTITY)
	elif models.has("detonator"):
		models.detonator.hide()
