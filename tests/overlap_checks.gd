extends SceneTree
## Looks for faces of props that lie in one plane on top of each other, which flicker as soon as the eye moves: in a whole thing,
## between its parts once it is split, and within each piece. Only where they can be seen once nothing else of the thing is left.
## Two faces back to back are fine: weapon.gdshader puts the one that looks away behind the other.
##   godot --headless --path game --script ../tests/overlap_checks.gd [-- [--all] [<kind>...]]
## --all also prints those too small to fail for.

const NEAR := 0.00095 ## meters; closer than this counts as one plane
const LEAST := 0.0001 ## square meters a pair of meshes may share
const LEAST_BESIDE := 0.003 ## and two things standing next to each other, which takes moving them in the map
const SCRAP := 0.000004 ## square meters, by two triangles; less is only rounding
const LEAN := 0.9998 ## how alike two directions are in one plane
const OPEN := 0.12 ## share of the ways out of a spot that must be clear for anyone to see it
const SAME_PIXEL := 0.0008 ## of the picture: two faces showing the same there look the same whoever wins
const MOST_SUNK := 0.0051 ## meters
const MAPS: Array[String] = ["break_in", "apartments", "hallway"]

var ways: Array[Vector3] = []


func _initialize() -> void:
	for i in 24: # evenly over half a ball
		var high := (i + 0.5) / 24.0
		ways.append(Vector3(cos(i * 2.39996) * sqrt(1.0 - high * high), sin(i * 2.39996) * sqrt(1.0 - high * high), high))
	run.call_deferred()


func run() -> void:
	var furniture: GDScript = load("res://scripts/furniture.gd")
	var args := Array(OS.get_cmdline_user_args())
	var all := args.has("--all")
	args.erase("--all")
	var kinds: Array = furniture.SIZES.keys() + furniture.small_kinds() + furniture._read(furniture.HOUSE_FACTS).keys()
	var bad := 0
	var sums := {}
	for kind: String in kinds:
		if args and not kind in args:
			continue
		var thing: Node3D = furniture.make(kind)
		var whole := {}
		var apart := {}
		for node: MeshInstance3D in thing.find_children("*", "MeshInstance3D", true, false):
			whole[String(node.name)] = faces_of(node.mesh, node.transform, steps_back(node))
			if node.name != "Mesh": # the pane of a cabinet and what moves stay when the rest is split
				apart[String(node.name)] = whole[String(node.name)]
		for part: String in furniture.parts(kind):
			if furniture.parts(kind)[part].has("node"):
				continue
			var mesh: Mesh = furniture.part_mesh(kind, part)
			if mesh:
				apart[part] = faces_of(mesh, Transform3D(), true)
		thing.free()
		for state: String in ["whole", "apart"]:
			var found := overlaps(whole if state == "whole" else apart)
			for pair: Array in found:
				var one: Dictionary = found[pair]
				var sort: String = state + (" within one" if pair[0] == pair[1] else " between two") + (", same way" if one.same else ", back to back")
				var fails: bool = one.area > LEAST
				if fails:
					bad += 1
					var sum: Array = sums.get_or_add(sort, [0, 0.0])
					sum[0] += 1
					sum[1] += one.area
				if fails or all:
					print("%s %.5f m2  %s: %s / %s (%s) %.2f mm apart at %s facing %s" % ["BAD" if fails else "   ", one.area, kind, pair[0], pair[1], sort, one.gap * 1000, one.at.snapped(Vector3.ONE * 0.001), one.normal.snapped(Vector3.ONE * 0.01)])
	for sort: String in sums:
		print("%d pairs, %.4f m2: %s" % [sums[sort][0], sums[sort][1], sort])
	# a board of a centimeter that lies on the floor must not sink in to its upper side; Jolt lets things sink 2 cm by itself
	if ProjectSettings.get_setting("physics/jolt_physics_3d/simulation/penetration_slop") > MOST_SUNK:
		bad += 1
		print("BAD things sink too far into what they lie on")
	for map: String in MAPS if not args else []:
		bad += await look_around(map)
	print("Overlap checks ", "failed: %d" % bad if bad else "passed")
	quit(mini(bad, 1))


func steps_back(mesh: MeshInstance3D) -> bool:
	var look := mesh.material_override as ShaderMaterial
	return look != null and look.shader.resource_path.get_file() in ["weapon.gdshader", "gun.gdshader", "pixel_lit_covering.gdshader"]


## Props against what they stand on, hang on or stand beside, in one map.
func look_around(map: String) -> int:
	var world: Node3D = load("res://scenes/" + map + ".tscn").instantiate()
	root.add_child(world)
	for i in 5:
		await physics_frame
	var meshes: Array[MeshInstance3D] = []
	var boxes: Array[AABB] = []
	var things: Array[Node] = []
	for mesh: MeshInstance3D in world.find_children("*", "MeshInstance3D", true, false):
		if not mesh.mesh or not mesh.is_visible_in_tree():
			continue
		var thing: Node = mesh
		while thing != world and not (thing.is_in_group("prop") or thing.is_in_group("surface_covering") or thing.is_in_group("hung")):
			thing = thing.get_parent()
		meshes.append(mesh)
		boxes.append((mesh.global_transform * mesh.get_aabb()).grow(NEAR))
		things.append(null if thing == world else thing)
	var bad := 0
	for i in meshes.size():
		if things[i] == null:
			continue
		for j in meshes.size():
			if things[i] == things[j] or things[j] != null and j < i or not boxes[i].intersects(boxes[j]):
				continue
			var both := boxes[i].intersection(boxes[j])
			var found := overlaps({"prop": faces_of(meshes[i].mesh, meshes[i].global_transform, steps_back(meshes[i]), both),
					"other": faces_of(meshes[j].mesh, meshes[j].global_transform, steps_back(meshes[j]), both)})
			for pair: Array in found:
				if pair[0] != pair[1] and found[pair].area > LEAST_BESIDE:
					bad += 1
					print("BAD %.5f m2  %s: %s / %s %.2f mm apart at %s facing %s" % [found[pair].area, map, world.get_path_to(meshes[i]), world.get_path_to(meshes[j]),
							found[pair].gap * 1000, found[pair].at.snapped(Vector3.ONE * 0.001), found[pair].normal.snapped(Vector3.ONE * 0.01)])
	print("%s: %d things touch something in one plane" % [map, bad])
	world.queue_free()
	await physics_frame
	return bad


## Every triangle: [direction, how far out its plane is, corners, places in the picture, which side is its front, steps back when seen from behind].
func faces_of(mesh: Mesh, at: Transform3D, yields: bool, within := AABB()) -> Array:
	var found := []
	for i in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(i)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for k in range(0, indices.size(), 3):
			var corners := PackedVector3Array()
			var places := PackedVector2Array()
			for c in 3:
				corners.append(at * points[indices[k + c]])
				places.append(uvs[indices[k + c]] if uvs else Vector2.ZERO)
			if within.has_surface() and not within.intersects(AABB(corners[0], Vector3.ZERO).expand(corners[1]).expand(corners[2])):
				continue
			var normal := (corners[2] - corners[0]).cross(corners[1] - corners[0]).normalized()
			if normal == Vector3.ZERO:
				continue
			if normal[normal.abs().max_axis_index()] < 0: # so that both sides of a sheet are found together
				normal = -normal
			var front := signf(normal.dot(at.basis * (normals[indices[k]] + normals[indices[k + 1]] + normals[indices[k + 2]])))
			found.append([normal, corners[0].dot(normal), corners, places, front, yields])
	return found


## By names of two meshes, or twice the same: how much they share, and where most of it is.
func overlaps(meshes: Dictionary) -> Dictionary:
	var flats := []
	for name: String in meshes:
		for face: Array in meshes[name]:
			flats.append(face + [name])
	flats.sort_custom(func(a: Array, b: Array) -> bool: return a[1] < b[1])
	var found := {}
	var solids := {}
	for i in flats.size():
		var a: Array = flats[i]
		for j in range(i + 1, flats.size()):
			var b: Array = flats[j]
			if b[1] - a[1] > NEAR * 2.5: # a slight lean moves the plane more, far from the middle
				break
			if a[0].dot(b[0]) < LEAN or a[4] != b[4] and (a[5] or b[5]):
				continue
			var shared := overlap(a[2], b[2], a[0])
			if shared.is_empty() or shared[0] < SCRAP:
				continue
			var at: Vector3 = shared[1]
			var gap: float = (at - b[2][0]).dot(b[0])
			if absf(gap) > NEAR or place_in(a, at).distance_to(place_in(b, at)) < SAME_PIXEL:
				continue
			var key := [a[6], b[6]]
			key.sort()
			var kept := key + [a[4] == b[4]]
			if not solids.has(key):
				var solid := PackedVector3Array()
				for name: String in ([a[6]] if a[6] == b[6] else key):
					for face: Array in meshes[name]:
						solid.append_array(face[2])
				solids[key] = TriangleMesh.new()
				solids[key].create_from_faces(solid)
			if not seen(solids[key], at, a[0]):
				continue
			var one: Dictionary = found.get_or_add(kept, {"area": 0.0, "most": 0.0})
			one.area += shared[0]
			if shared[0] > one.most:
				one.merge({"most": shared[0], "at": at, "gap": absf(gap), "normal": a[0] * a[4], "same": a[4] == b[4]}, true)
	return found


## Is there a way out from either side of this spot?
func seen(solid: TriangleMesh, at: Vector3, normal: Vector3) -> bool:
	var turn := Basis(Quaternion(Vector3.BACK, normal)) if normal.z > -0.999 else Basis(Vector3.UP, PI)
	for side: float in [1.0, -1.0]:
		var clear := 0
		for way in ways:
			if solid.intersect_ray(at + normal * side * NEAR * 1.3, turn * way * side).is_empty():
				clear += 1
		if clear >= ways.size() * OPEN:
			return true
	return false


## Where this spot lies in the picture.
func place_in(face: Array, at: Vector3) -> Vector2:
	var p: PackedVector3Array = face[2]
	var one := p[1] - p[0]
	var two := p[2] - p[0]
	var to := at - p[0]
	var a := one.dot(one)
	var b := one.dot(two)
	var c := two.dot(two)
	var under := a * c - b * b
	var u := (c * to.dot(one) - b * to.dot(two)) / under
	var v := (a * to.dot(two) - b * to.dot(one)) / under
	return face[3][0] + (face[3][1] - face[3][0]) * u + (face[3][2] - face[3][0]) * v


## What two triangles in one plane share: [area, middle], or nothing.
func overlap(a: PackedVector3Array, b: PackedVector3Array, normal: Vector3) -> Array:
	var across := normal.abs().max_axis_index()
	var x := (across + 1) % 3
	var y := (across + 2) % 3
	if minf(a[0][x], minf(a[1][x], a[2][x])) >= maxf(b[0][x], maxf(b[1][x], b[2][x])) or minf(b[0][x], minf(b[1][x], b[2][x])) >= maxf(a[0][x], maxf(a[1][x], a[2][x])) \
			or minf(a[0][y], minf(a[1][y], a[2][y])) >= maxf(b[0][y], maxf(b[1][y], b[2][y])) or minf(b[0][y], minf(b[1][y], b[2][y])) >= maxf(a[0][y], maxf(a[1][y], a[2][y])):
		return []
	var poly: Array[Vector3] = [a[0], a[1], a[2]]
	var turn := signf((b[1][x] - b[0][x]) * (b[2][y] - b[0][y]) - (b[1][y] - b[0][y]) * (b[2][x] - b[0][x]))
	for i in 3:
		var p := b[i]
		var q := b[(i + 1) % 3]
		var cut: Array[Vector3] = []
		for j in poly.size():
			var s := poly[j]
			var t := poly[(j + 1) % poly.size()]
			var ds := turn * ((q[x] - p[x]) * (s[y] - p[y]) - (q[y] - p[y]) * (s[x] - p[x]))
			var dt := turn * ((q[x] - p[x]) * (t[y] - p[y]) - (q[y] - p[y]) * (t[x] - p[x]))
			if ds >= 0:
				cut.append(s)
			if ds * dt < 0:
				cut.append(s.lerp(t, ds / (ds - dt)))
		poly = cut
		if poly.size() < 3:
			return []
	var area := 0.0
	var middle := Vector3.ZERO
	for i in range(1, poly.size() - 1):
		var one := (poly[i] - poly[0]).cross(poly[i + 1] - poly[0]).length() / 2
		area += one
		middle += (poly[0] + poly[i] + poly[i + 1]) / 3 * one
	return [area, middle / area] if area > 0 else []
