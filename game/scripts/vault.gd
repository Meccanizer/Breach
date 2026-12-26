class_name Vault
## Finds what a player can climb over, onto or through: a ledge at a height the arms can manage, room for a crouched
## body above it, and somewhere to go behind it. Windows count once their glass and wood are broken.

const LOWEST := 0.4 ## meters above the feet; anything lower takes a jump
const HIGHEST := 1.35
const FAR := 1.05 ## how far ahead the ledge may be
const RADIUS := 0.27 ## the crouched body on its way, a bit slimmer than when walking
const HEIGHT := 0.86
const STEP := 0.06 ## between two places where the ledge is felt for
const WIDEST := 1.0 ## of what one crosses in one go; anything wider is climbed onto
const DROP := 0.3 ## it goes down this far behind it, or one stands on top
const ASIDE := [0.0, 0.1, -0.1, 0.2, -0.2, 0.3, -0.3, 0.4, -0.4] ## one shifts this far to fit through
const SNAPPED := 0.01 ## square meters of a window frame that have to be broken
const HEAVY := 15.0 ## kg; lighter things only tip over


## {} if there is nothing. Otherwise spot: on the edge, up and end: the feet above the ledge on this side and where the
## climb ends, over: whether it goes down again behind it, through: parts of a window to push out.
## With smash: only that part of a window is still in the way.
static func find(player: CharacterBody3D) -> Dictionary:
	var space := player.get_world_3d().direct_space_state
	var feet := player.global_position
	var way := -player.global_basis.z
	way = Vector3(way.x, 0, way.z).normalized()
	var windows := _windows_near(space, feet + way * 0.7)
	var skip: Array[RID] = [player.get_rid()]
	for one: Dictionary in windows:
		skip.append(one.rid)
	# square to it, unless one looks far past it
	var front := _ray(space, feet + Vector3.UP * LOWEST, feet + Vector3.UP * LOWEST + way * FAR * 1.3, skip)
	if front and absf(front.normal.y) < 0.3:
		var square := -Vector3(front.normal.x, 0, front.normal.z).normalized()
		if square.dot(way) > 0.6:
			way = square
	var ledge := {}
	var top := 0.0
	for i in ceili(FAR / STEP):
		var at := feet + way * (0.25 + i * STEP)
		var hit := _ray(space, at + Vector3.UP * (HIGHEST + 0.05), at + Vector3.UP * LOWEST, skip)
		if hit and hit.normal.y > 0.7 and not (hit.collider is RigidBody3D and hit.collider.mass < HEAVY):
			if ledge.is_empty():
				ledge = {"spot": hit.position, "far": 0.25 + i * STEP}
			top = maxf(top, hit.position.y)
		if ledge and i * STEP + 0.25 > ledge.far + 0.4:
			break
	if ledge.is_empty():
		return {}
	for one: Dictionary in windows:
		if Kit.is_window_frame(one.panel) and absf(one.panel.global_position.y - top) < 0.05:
			top = one.panel.global_position.y + Kit.PIECE[Kit.WOOD] # its lowest beam stays
	var up := Vector3(feet.x, top + 0.03, feet.z)
	if _way_free(space, feet + Vector3.UP * 0.03, up, skip) < 1.0:
		return {}
	var blocked := {}
	for aside: float in ASIDE:
		var start := up + way.cross(Vector3.UP) * aside
		if aside != 0.0 and _way_free(space, up, start, skip) < 1.0:
			continue
		var longest: float = ledge.far + WIDEST + RADIUS
		var free := _way_free(space, start, start + way * longest, skip) * longest
		if free < ledge.far + 0.2:
			continue
		var end := _end(space, start, way, ledge.far, free, skip)
		var found := {"spot": ledge.spot, "up": start, "end": end[0], "over": end[1], "through": [], "rise": up.y - feet.y, "way": way}
		for one: Dictionary in _touched(space, start, end[0], windows, player.get_rid()):
			if _gives_way(one.panel):
				found.through.append(one.panel)
			else:
				found.smash = one.panel
		if not found.has("smash"):
			return found
		if blocked.is_empty():
			blocked = found
	return blocked


## Where the climb ends, and whether that is behind the thing.
static func _end(space: PhysicsDirectSpaceState3D, start: Vector3, way: Vector3, far: float, free: float, skip: Array[RID]) -> Array:
	var along := far + RADIUS + 0.05
	while along <= free:
		if _way_free(space, start + way * along, start + way * along + Vector3.DOWN * DROP, skip) >= 1.0:
			return [start + way * along, true]
		along += 0.1
	return [start + way * minf(far + 0.3, free), false]


static func is_window(panel: Object) -> bool:
	return panel is BreakablePanel and (Kit.is_window_frame(panel) or panel.panel_material == Kit.GLASS and panel.hinge == 0)


## Broken enough for somebody to push out the rest.
static func _gives_way(panel: BreakablePanel) -> bool:
	return panel.hole_area() > (SNAPPED if Kit.is_window_frame(panel) else 0.0)


## Pushes what is left of a broken window out of its hole.
static func clear(world: GameWorld, panel: BreakablePanel) -> void:
	if is_window(panel) and _gives_way(panel):
		world.clear_out(panel)


static func _windows_near(space: PhysicsDirectSpaceState3D, at: Vector3) -> Array[Dictionary]:
	var ball := SphereShape3D.new()
	ball.radius = 1.6
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = ball
	query.transform.origin = at + Vector3.UP
	var found: Array[Dictionary] = []
	var known := {}
	for hit in space.intersect_shape(query, 64):
		if is_window(hit.collider) and not known.has(hit.collider):
			known[hit.collider] = true
			found.append({"panel": hit.collider, "rid": hit.rid})
	return found


## The parts of windows that a body on this way meets.
static func _touched(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, windows: Array[Dictionary], me: RID) -> Array[Dictionary]:
	var box := BoxShape3D.new()
	box.size = Vector3(RADIUS * 2, HEIGHT - 0.06, from.distance_to(to))
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.transform = Transform3D(Basis.looking_at(to - from), (from + to) / 2 + Vector3.UP * (HEIGHT / 2 + 0.03))
	query.exclude = [me]
	var met := {}
	for hit in space.intersect_shape(query, 64):
		met[hit.collider] = true
	return windows.filter(func(one: Dictionary) -> bool: return met.has(one.panel))


static func _ray(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, skip: Array[RID]) -> Dictionary:
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1, skip))


## The share of the way that a crouched body gets along. Its feet are at these places.
static func _way_free(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, skip: Array[RID]) -> float: # Barriers have no layer while they are down, and only defenders meet them
	var body := CapsuleShape3D.new()
	body.radius = RADIUS
	body.height = HEIGHT
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = body
	query.transform.origin = from + Vector3.UP * HEIGHT / 2
	query.motion = to - from
	query.collision_mask = 1 | Barriers.LAYER
	query.exclude = skip
	query.margin = 0.0
	return space.cast_motion(query)[0]
