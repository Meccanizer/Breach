extends RefCounted
## Keep original bounds so a ray can still select an object after its collision is gone.
var play
var world: GameWorld
var props: Props
var damaged := {}
var furniture := []


func _init(scene) -> void:
	play = scene
	world = scene.world
	props = scene.props
	if scene.game.is_host():
		world.panel_opened.connect(_opened)
		for thing in scene.get_tree().get_nodes_in_group(Props.GROUP):
			if thing is RigidBody3D and world.is_ancestor_of(thing):
				_remember(thing)


func _remember(thing: RigidBody3D) -> void:
	var kind: String = thing.get_meta("kind", "")
	if kind:
		furniture.append([weakref(thing), kind, thing.global_transform])


func _opened(panel: BreakablePanel) -> void:
	if panel.hole_area() > 0:
		damaged[panel] = true
	else:
		damaged.erase(panel)


func aim(restore := false) -> Dictionary:
	var p: Player = play.player
	var eye := p.camera.global_position
	var way := -p.camera.global_basis.z
	var ray := PhysicsRayQueryParameters3D.create(eye, eye + way * 80, 1 | Props.SMALL | Windows.LAYER, [p.get_rid()])
	var hit := world.get_world_3d().direct_space_state.intersect_ray(ray)
	if not restore:
		return hit
	var distance := eye.distance_to(hit.get("position", ray.to))
	for panel in damaged:
		if not is_instance_valid(panel) or panel.is_away():
			continue
		var size := Vector3(panel.columns, panel.rows, 0) * float(Kit.PIECE[panel.panel_material])
		var bounds := AABB(Vector3(0, 0, -panel.thickness), size + Vector3.BACK * panel.thickness)
		var point = bounds.intersects_ray(panel.to_local(eye), panel.global_basis.inverse() * way)
		if point != null and eye.distance_to(panel.to_global(point)) < distance:
			hit = {"collider": panel, "position": panel.to_global(point)}
			distance = eye.distance_to(hit.position)
	for entry: Array in furniture:
		if entry[0].get_ref():
			continue
		var size := Furniture.size_of(entry[1])
		var bounds := AABB(Furniture.middle_of(entry[1]) - size * 0.5, size)
		var inverse: Transform3D = entry[2].affine_inverse()
		var point = bounds.intersects_ray(inverse * eye, inverse.basis * way)
		if point != null and eye.distance_to(entry[2] * point) < distance:
			hit = {"missing": entry, "position": entry[2] * point}
			distance = eye.distance_to(hit.position)
	return hit


func describe(hit: Dictionary) -> String:
	if hit.has("missing"):
		return hit.missing[1] + "  /  removed"
	var obj = hit.get("collider")
	if obj is BreakablePanel:
		var material: String = ["Glass", "Wood", "Drywall", "Brick", "Concrete", "Blind"][obj.panel_material]
		return "%s%s  #%d   /   %.0f%% intact   /   %.2f m thick" % ["Door  " if obj.hinge else "", material, world.panel_number(obj), 100 * (1 - obj.hole_area() / maxf(0.001, Kit.solid_area(obj))), obj.thickness]
	if obj is RigidBody3D and props.state_of(obj):
		var state := props.state_of(obj)
		return "%s  #%d   /   %d parts" % [state.kind, state.number, state.health.size()]
	return "No destructible in sight"


func execute(action: String, admin: Node) -> String:
	var hit := aim(action == "Restore")
	var obj = hit.get("collider")
	if obj is BreakablePanel:
		match action:
			"Breach": world.blast(obj, hit.position, true)
			"Destroy": _wreck(obj)
			"Restore":
				# Flush earlier damage before the repair on the same reliable channel.
				var changes := world.take_changes()
				if changes:
					play.game.session.tell(0, &"walls", [changes])
				admin._publish(["repair", world.panel_number(obj)])
		return action + "  /  " + str(obj.name)
	if action == "Breach":
		return "Aim at a panel"
	var entry: Array = hit.get("missing", [])
	if obj is RigidBody3D:
		var state := props.state_of(obj)
		if not state or state.is_piece or (props.shared and not state.number) or obj.has_meta("held"):
			return "Choose unheld furniture"
		entry = [weakref(obj), state.kind, obj.global_transform]
		furniture = furniture.filter(func(saved: Array) -> bool: return saved[0].get_ref() != obj)
		if action == "Destroy":
			furniture.append(entry)
		props._remove(state) # SharedThings.gone
	if entry.is_empty():
		return "Aim at a panel or furniture"
	if action == "Restore":
		var restored := Furniture.make(entry[1]) as RigidBody3D
		world.add_child(restored)
		restored.global_transform = entry[2]
		props.adopt(restored) # SharedThings.came
		furniture.erase(entry)
		_remember(restored)
	return action + "  /  " + entry[1]


func _wreck(panel: BreakablePanel) -> void:
	var windows := play.get_node_or_null("Windows") as Windows
	if windows:
		for opening in windows.all():
			if panel in opening.panels():
				windows._doom(opening)
				return
	world.wreck(panel)


func repair(number: int) -> void:
	var panel := world.panel_by_number(number)
	if not panel:
		return
	var windows := play.get_node_or_null("Windows") as Windows
	if windows and windows.restore(panel):
		return
	world.repair(panel)
	if windows:
		windows.repair_support(panel)
	if panel.hinge and play.doors.handles(panel) == 0:
		if panel.panel_material == Kit.GLASS and not panel.has_node("Frame"):
			play.doors._add_frame(panel)
		play.doors._add_handles(panel)
