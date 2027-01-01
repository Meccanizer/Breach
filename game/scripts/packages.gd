extends Node3D
## The packages of a round: defenders know where they lie, attackers have to find them by their beeping and carry one back
## to where they started, and stay there with it to drop it off. Each beeps and glows with it; carried, faster and louder. Match makes this in every round. The
## host decides who has which (Match: grab and put_package) and tells everybody the whole state, see take_state().

signal beeped(at: Vector3, carried: bool, mine: bool)

const PLAYERS_PER := 4 ## one package for every so many players in the round, rounded up
const REST_BEEP := 2.0 ## seconds between two beeps where one lies
const CARRIED_BEEP := 0.6 ## and while somebody has it
const MARK_AFTER := 5.0 ## seconds of carrying until the defenders see who has it
const DELIVER := 2.5 ## meters from where the attackers started
const DELIVER_HEIGHT := 1.5 ## meters above or below that point that still count
const DROP_OFF := 3.0 ## seconds without a break the carrier has to stay there until the attackers have won
const FLASH := 0.3 ## seconds the glow of a beep lasts
const LIGHT := 1.5 ## energy of its light
const LIGHT_REACH := 2.2 ## meters
const GLOW := Color(1.0, 0.24, 0.12)
const ROOM := Vector3(0.70, 0.42, 0.26) ## the free space a case needs where it lies
const MIDDLE := 0.22 ## meters above the floor: the middle of the case
const BESIDE := 0.35 ## meters: it is also taken when one looks this far past its middle
const WALL_ROOM := 0.4 ## meters from the outline of a room
const TRIES := 80 ## spots tried in a room
const FALL_CHECK := 0.5 ## seconds between two looks whether the floor is still there
const ON_BACK := Vector3(0.0, -0.28, -0.28) ## on the chest bone, whose +z is ahead
const CARRIED_SIZE := 0.75 ## full size it covers the head of whoever carries it
const MODEL := "res://art/furniture/suitcase.obj"
const LOOK := "res://art/furniture/things.tres"
const MARKER := Color("ffc65a")
const HOME := Color("9be07a")

var game: Match
var home := Vector3.ZERO ## where the attackers started, and where a package has to be brought
var all: Array[Dictionary] = [] ## {at, yaw, by: 0 or the carrier, marked, there: its carrier is dropping it off}
var placed := false

var _views: Array[Dictionary] = [] ## {root, mesh, flash, look, light, wait, glow}
var _held: Array[float] = [] ## host: by package, seconds it has been carried
var _by: Array[int] = [] ## who had each when we last heard; the host's `all` is ahead of that
var _stayed: Array[float] = [] ## host: by package, seconds its carrier has been at home without a break
var _left: Array[float] = [] ## by package, seconds until it is dropped off, below 0 while nobody is there with it
var _fall_wait := 0.0
var _ring: MeshInstance3D ## shows the carrier where to go


static func count_for(players: int, rooms_there: int) -> int:
	return mini(maxi(1, ceili(players / float(PLAYERS_PER))), rooms_there)


## The guns that stay on the back of whoever carries a package.
static func primaries() -> Array[WeaponStats]:
	var found: Array[WeaponStats] = []
	for gun in Gear.GUNS:
		if not gun in Gear.SIDEARMS and Gear.stats_of(gun):
			found.append(Gear.stats_of(gun))
	return found


func _ready() -> void:
	name = "Packages"
	var ring := TorusMesh.new()
	ring.inner_radius = DELIVER - 0.08
	ring.outer_radius = DELIVER
	_ring = MeshInstance3D.new()
	_ring.name = "Home"
	_ring.mesh = ring
	_ring.material_override = _bright(Color(HOME, 0.55))
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_ring.scale.y = 0.15
	_ring.visible = false
	add_child(_ring)


# --- what everybody may ask ---

## The one somebody has, or -1.
func carried_by(id: int) -> int:
	for i in all.size():
		if id != 0 and all[i].by == id:
			return i
	return -1


func carries(id: int) -> bool:
	return carried_by(id) >= 0


func is_marked(id: int) -> bool:
	var number := carried_by(id)
	return number >= 0 and all[number].marked


## Seconds until what this player carries is dropped off, or -1 while they aren't at home with it.
func drop_off_left(id: int) -> float:
	var number := carried_by(id)
	return _left[number] if number >= 0 else -1.0


## What somebody with these eyes could take now: {number, node, spot, text}, or nothing. spot is seen from node.
func in_reach(eye: Vector3, ahead: Vector3) -> Dictionary:
	if not game.may_fight() or game.my_team() != game.session.ATTACKERS or carries(game.session.me()):
		return {}
	for i in all.size():
		var middle: Vector3 = all[i].at + Vector3.UP * MIDDLE
		var way := middle - eye
		if all[i].by or way.length() > Props.REACH or way.dot(ahead) <= 0.0 or way.cross(ahead).length() > BESIDE or not _ray(eye, middle).is_empty():
			continue
		return {"number": i, "node": _views[i].root, "spot": Vector3.UP * 0.45, "text": "Take the package"}
	return {}


## What I am shown in the world: [key, place, words, color]. Defenders see where the packages lie until the fight begins,
## whoever carries one sees where to take it, and attackers are never told where to look.
func markers() -> Array:
	var found := []
	if game.is_dead():
		return found
	if game.my_team() == game.session.DEFENDERS and game.phase in [MatchRules.COUNTDOWN, MatchRules.LOOTING]:
		for i in all.size():
			if not all[i].by:
				found.append(["package%d" % i, all[i].at + Vector3.UP * 0.75, "PACKAGE", MARKER])
	elif game.phase == MatchRules.FIGHT and carries(game.session.me()):
		found.append(["home", home + Vector3.UP, "BRING IT HERE", HOME])
	return found


# --- the host decides ---

## Puts them into rooms, each into another one, and tells everybody.
func place() -> void:
	var dice := RandomNumberGenerator.new()
	dice.seed = hash([game.session.round.dice, "packages"])
	var open := rooms()
	var most := count_for(game.teams.size(), open.size())
	var list := []
	while list.size() < most and not open.is_empty():
		var room: Dictionary = open.pop_at(dice.randi_range(0, open.size() - 1))
		var spot := _spot_in(room, dice)
		if spot:
			list.append([spot[0], spot[1], 0, false, false])
	placed = true
	game._say(&"packages", [list])


## Every room a package may lie in, as {name, outline seen from above as (x, z), floor}. Never outside.
func rooms() -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var corners: Dictionary = game.world.get_meta("room_corners", {})
	var markers_there := game.world.get_node_or_null("Rooms")
	if markers_there:
		for id: String in corners:
			if id in Barriers.OUTSIDE or not markers_there.has_node(id.to_pascal_case()):
				continue
			var outline := PackedVector2Array()
			for corner: Vector2 in corners[id][0]:
				outline.append(Vector2(corner.x, -corner.y))
			found.append({"name": id, "outline": outline, "floor": float(corners[id][1])})
	if found:
		return found
	# A map without marked rooms, like the hallway: every piece of floor under a roof counts as one.
	for panel: BreakablePanel in game.world.find_children("*", "BreakablePanel", true, false):
		if panel.global_basis.z.y < 0.9:
			continue
		var size := Vector2(panel.columns, panel.rows) * float(Kit.PIECE[panel.panel_material])
		var middle := panel.to_global(Vector3(size.x, size.y, 0) / 2)
		if game.world.is_clear(middle + Vector3.UP * 0.4, middle + Vector3.UP * 40.0):
			continue
		var outline := PackedVector2Array()
		for corner: Vector2 in [Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)]:
			var at := panel.to_global(Vector3(corner.x, corner.y, 0))
			outline.append(Vector2(at.x, at.z))
		found.append({"name": String(panel.name), "outline": outline, "floor": middle.y})
	return found


## A free spot on the floor of this room that somebody can stand beside, as [place, turn], or nothing.
func _spot_in(room: Dictionary, dice: RandomNumberGenerator) -> Array:
	var inner := Geometry2D.offset_polygon(room.outline, -WALL_ROOM, Geometry2D.JOIN_MITER)
	var box := Rect2(room.outline[0], Vector2.ZERO)
	for corner: Vector2 in room.outline:
		box = box.expand(corner)
	for i in TRIES:
		var spot := box.position + Vector2(dice.randf(), dice.randf()) * box.size
		var yaw := dice.randf() * TAU
		if not inner.any(func(part: PackedVector2Array) -> bool: return Geometry2D.is_point_in_polygon(spot, part)):
			continue
		var hit := _ray(Vector3(spot.x, room.floor + 1.0, spot.y), Vector3(spot.x, room.floor - 0.4, spot.y))
		if not hit or absf(hit.position.y - room.floor) > 0.25 or hit.normal.y < 0.95 or hit.collider is RigidBody3D:
			continue # no floor here, or furniture in the way
		var at: Vector3 = hit.position
		if at.distance_to(home) <= DELIVER + 1.0 or game._places.values().any(func(start: Vector3) -> bool: return at.distance_to(start) < 1.0):
			continue # at home already, or under somebody's feet
		if _is_free(at, yaw) and _is_beside_free(at):
			return [at, yaw]
	return []


func _is_free(at: Vector3, yaw: float) -> bool:
	var shape := BoxShape3D.new()
	shape.size = ROOM
	return _is_empty(shape, Transform3D(Basis(Vector3.UP, yaw), at + Vector3.UP * (ROOM.y / 2 + 0.04)))


## There is room for a person next to it, and nothing between them and the case.
func _is_beside_free(at: Vector3) -> bool:
	var person := CapsuleShape3D.new()
	person.radius = Avatar.RADIUS
	person.height = 1.2
	for i in 8:
		var stand := at + Vector3(cos(i * TAU / 8), 0, sin(i * TAU / 8)) * 0.8
		if _is_empty(person, Transform3D(Basis.IDENTITY, stand + Vector3.UP * 0.68)) and _ray(stand + Vector3.UP * 1.1, at + Vector3.UP * MIDDLE).is_empty() and not _ray(stand + Vector3.UP * 0.5, stand + Vector3.DOWN * 0.4).is_empty():
			return true
	return false


func _is_empty(shape: Shape3D, at: Transform3D) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = at
	query.collision_mask = 1 | Props.SMALL
	query.exclude = _people()
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var ray := PhysicsRayQueryParameters3D.create(from, to, 1, _people())
	return get_world_3d().direct_space_state.intersect_ray(ray)


func _people() -> Array[RID]:
	var found: Array[RID] = [game.player.get_rid()]
	for body: Node3D in game.bodies.values():
		if body is CollisionObject3D:
			found.append(body.get_rid())
	return found


## id takes this one. Only a living attacker, in the fight, who has none yet and stands by it.
func grab(id: int, number: int) -> void:
	if number < 0 or number >= all.size() or all[number].by or carries(id) or game.teams.get(id) != game.session.ATTACKERS \
			or not game._rules.may_fight(id) or game._place_of(id).distance_to(all[number].at) > Match.REACH:
		return
	all[number].by = id
	all[number].marked = false
	all[number].there = false
	_held[number] = 0.0
	_stayed[number] = 0.0
	_tell()


## It leaves the hands of somebody: let go of it, a step ahead if there is room, or dead or gone, right where they were.
func drop(id: int, ahead := false) -> void:
	var number := carried_by(id)
	if number < 0:
		return
	var feet := game._place_of(id)
	var yaw: float = game._states[id][4] if game._states.has(id) else 0.0
	var at := _floor_under(game._before(feet, yaw) if ahead else feet)
	if ahead and not _is_free(at, yaw): # not into the furniture
		at = _floor_under(feet)
	all[number].at = at
	all[number].yaw = yaw
	all[number].by = 0
	all[number].marked = false
	all[number].there = false
	_stayed[number] = 0.0
	_tell()


func _floor_under(at: Vector3) -> Vector3:
	return _ray(at + Vector3.UP * 0.6, at + Vector3.DOWN * 30.0).get("position", at)


## Called by the host every step of the round, before it looks whether the round is over.
func lead(delta: float) -> void:
	if game._rules.phase() != MatchRules.FIGHT:
		return
	var changed := false
	for i in all.size():
		var by: int = all[i].by
		if not by:
			continue
		_held[i] += delta
		if not all[i].marked and _held[i] >= MARK_AFTER - 0.001:
			all[i].marked = true
			changed = true
		var off := game._place_of(by) - home
		var there := Vector2(off.x, off.z).length() <= DELIVER and absf(off.y) <= DELIVER_HEIGHT
		_stayed[i] = _stayed[i] + delta if there else 0.0
		if there != all[i].there:
			all[i].there = there
			changed = true
		if _stayed[i] >= DROP_OFF - 0.001: # the clock came first: then the round is over and this does nothing
			game._rules.deliver(by)
	if changed:
		_tell()


## The floor one lies on may be blown away.
func _let_fall() -> void:
	var fell := false
	for one: Dictionary in all:
		if not one.by and _ray(one.at + Vector3.UP * 0.1, one.at + Vector3.DOWN * 0.15).is_empty():
			var at := _floor_under(one.at)
			fell = fell or not at.is_equal_approx(one.at)
			one.at = at
	if fell:
		_tell()


func _tell() -> void:
	game._say(&"packages", [state()])


func state() -> Array:
	return all.map(func(one: Dictionary) -> Array: return [one.at, one.yaw, one.by, one.marked, one.there])


# --- on every computer ---

func take_state(list: Array) -> void:
	var me: int = game.session.me()
	var before := _by.duplicate()
	var had := me in before
	all.clear()
	for one: Array in list:
		all.append({"at": one[0], "yaw": one[1], "by": one[2], "marked": one[3], "there": one[4]})
	placed = true
	_held.resize(all.size())
	_stayed.resize(all.size())
	while _left.size() < all.size():
		_left.append(-1.0)
	for i in all.size():
		if not all[i].there:
			_left[i] = -1.0
		elif _left[i] < 0.0: # it has just begun
			_left[i] = DROP_OFF
	_by.assign(all.map(func(one: Dictionary) -> int: return one.by))
	_show()
	for i in all.size():
		if i < before.size() and before[i] != all[i].by:
			_views[i].wait = 0.0 # taken or let go: heard at once
	if carries(me) != had:
		game.rifle.bar(primaries() if not had else ([] as Array[WeaponStats]))
		if not had:
			game.told.emit("You have the package")
			game.told.emit("Take it home. Sidearm only.")
		game.carries_changed.emit()


func _show() -> void:
	while _views.size() < all.size():
		_views.append(_make(_views.size()))
	for i in all.size():
		var view := _views[i]
		var body: Node3D = game.bodies.get(all[i].by) if all[i].by else null
		var on: Node3D = _back_of(body) if body else self
		var root: Node3D = view.root
		if root.get_parent() != on:
			_leave_body(view)
			root.reparent(on, false)
		if not body:
			root.global_transform = Transform3D(Basis(Vector3.UP, all[i].yaw), all[i].at)
			_light_it(view)
		elif body is Avatar:
			root.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * CARRIED_SIZE), ON_BACK)
			if not view.mesh in body.body.meshes:
				body.body.meshes.append(view.mesh) # lit with them, and part of the rim of a marked carrier
		else: # a simpler body, in tests
			root.transform = Transform3D(Basis.IDENTITY, Vector3(0, 0.9, 0.3))


## Where it hangs on somebody.
func _back_of(body: Node3D) -> Node3D:
	if not body is Avatar:
		return body
	var socket := body.body.skeleton.get_node_or_null("Package") as BoneAttachment3D
	if socket == null:
		socket = BoneAttachment3D.new()
		socket.name = "Package"
		body.body.skeleton.add_child(socket)
		socket.bone_name = "Chest"
	return socket


func _leave_body(view: Dictionary) -> void:
	for body: Node3D in game.bodies.values():
		if body is Avatar and body.body:
			body.body.meshes.erase(view.mesh)
	view.mesh.material_overlay = null


## A case on its own: a picture without a body, so nothing can shoot, break or haul it.
func _make(number: int) -> Dictionary:
	var root := Node3D.new()
	root.name = "Package%d" % number
	var mesh := MeshInstance3D.new()
	mesh.name = "Case"
	mesh.mesh = load(MODEL)
	mesh.material_override = load(LOOK)
	mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mesh.layers |= MovingLights.LAYER
	root.add_child(mesh)
	var look := _bright(Color(GLOW, 0.0))
	var flash := MeshInstance3D.new() # a second skin: the rim of a marked carrier uses the overlay of the first
	flash.name = "Flash"
	flash.mesh = mesh.mesh
	flash.material_override = look
	flash.scale = Vector3.ONE * 1.04
	flash.position = Vector3.UP * MIDDLE * -0.04
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flash.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	flash.visible = false
	root.add_child(flash)
	var light := OmniLight3D.new()
	light.position.y = 1.0 # lower, the case would throw a long shadow of its own
	light.light_color = GLOW
	light.omni_range = LIGHT_REACH
	light.shadow_enabled = true # or it would shine through walls and give the place away
	light.light_bake_mode = Light3D.BAKE_DISABLED
	light.visible = false
	root.add_child(light)
	add_child(root)
	return {"root": root, "mesh": mesh, "flash": flash, "look": look, "light": light, "wait": REST_BEEP * fmod(0.3 + number * 0.37, 1.0), "glow": 0.0}


static func _bright(color: Color) -> StandardMaterial3D:
	var look := StandardMaterial3D.new()
	look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	look.albedo_color = color
	return look


## The baked light doesn't know it.
func _light_it(view: Dictionary) -> void:
	var here := BakedLight.around(game.world, view.root.global_position + Vector3.UP * 0.4)
	var color: Color = here[0]
	var bright := color.get_luminance()
	if bright < Props.DIMMEST:
		color = color * (Props.DIMMEST / bright) if bright > 0.0 else Color.WHITE * Props.DIMMEST
	view.mesh.set_instance_shader_parameter("around", Vector3(color.r, color.g, color.b))
	view.mesh.set_instance_shader_parameter("around_way", here[1])


func _physics_process(delta: float) -> void:
	if game.is_host():
		if not placed and game._tick >= Loot.FIRST: # walls can be felt by then
			place()
		elif placed:
			_fall_wait -= delta
			if _fall_wait <= 0.0:
				_fall_wait = FALL_CHECK
				_let_fall()
	if game.phase in [MatchRules.WAITING, MatchRules.OVER]:
		return
	for i in _left.size():
		if _left[i] > 0.0:
			_left[i] = maxf(0.0, _left[i] - delta)
	for i in _views.size():
		var view := _views[i]
		view.wait -= delta
		if view.wait <= 0.0 and i < all.size():
			view.wait += CARRIED_BEEP if all[i].by else REST_BEEP
			view.wait = maxf(view.wait, 0.1)
			view.glow = FLASH
			beeped.emit(view.root.global_position + Vector3.UP * 0.25, all[i].by != 0, all[i].by == game.session.me())


func _process(delta: float) -> void:
	for view: Dictionary in _views:
		view.glow = maxf(0.0, view.glow - delta)
		var share: float = view.glow / FLASH
		view.flash.visible = share > 0.0
		view.look.albedo_color.a = 0.75 * share
		view.light.visible = share > 0.0
		view.light.light_energy = LIGHT * share
	_ring.visible = game.phase == MatchRules.FIGHT and not game.is_dead() and carries(game.session.me())
	if _ring.visible:
		_ring.global_position = home + Vector3.UP * 0.02
