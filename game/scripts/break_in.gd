extends "res://scripts/room.gd"
## The break-in house. Before anything else looks at it, it takes the shape of this round: see break_in_round.gd.

const Round := preload("res://scripts/break_in_round.gd")
const Things := preload("res://scripts/break_in_things.gd")

@export var floor_boxes := PackedVector3Array() ## the floors as bullets feel them: low and high corner of each box
@export var versions := {} ## what may differ between rounds, from the plan
@export var dice := 0 ## for tests and pictures: this version, whatever the round says. 0: the round's own, or any in free play

var version := {} ## what was picked: see Round.pick


## The map's own nodes are not in the tree yet, so nobody has counted walls, doors or furniture.
func _enter_tree() -> void:
	Things.make_known()
	if version:
		return
	var number := dice
	var session := get_node_or_null("/root/Session")
	if number == 0 and session and session.round:
		number = session.round.dice
	version = Round.pick(versions, number if number else randi_range(1, 0x7fffffff))
	Round.apply(self, version)
	_breakable_posts()


func _ready() -> void:
	super()
	for i in range(0, floor_boxes.size(), 2):
		add_box(AABB(floor_boxes[i], floor_boxes[i + 1] - floor_boxes[i]))
	for body: Node3D in find_children("*", "StaticBody3D", true, false):
		if not body.is_in_group("turned"):
			continue
		if body.has_meta("feels"):
			for one: Array in [body.get_meta("feels")] + body.get_meta("feels_too", []):
				add_solid(one[0], one[1], 0.0)
			continue
		for shape: Node in body.get_children():
			if shape is CollisionShape3D and shape.shape is BoxShape3D:
				add_solid(shape.global_transform, shape.shape.size, 0.0)


## Replace both the fixed collision and the bullet blocker before the world adopts panels.
func _breakable_posts() -> void:
	var posts := get_node_or_null("Posts")
	if not posts:
		return
	panel_opened.connect(_open_post)
	var core: Material = load(Surfaces.DIR + "bricks.tres")
	var looks := {} # by what the posts are covered with: the same with bricks under it
	for post in posts.get_children():
		if not post.has_meta("feels"):
			continue
		var box: Array = post.get_meta("feels")
		var pose: Transform3D = box[0]
		var size: Vector3 = box[1]
		var piece: float = Kit.PIECE[Kit.BRICK]
		var width := ceilf(size.x / piece) * piece
		var corner := pose * Vector3(-width / 2, -size.y / 2, size.z / 2)
		var panel := Kit.panel(Kit.BRICK, corner, pose.basis.z, width, size.y, size.z, post.get_node("Mesh").material_override, core)
		panel.name = post.name
		# The baked meshes keep their names, so their light finds them. The panel cuts its holes into them.
		var skins: Array[MeshInstance3D] = []
		for child in post.get_children():
			if child is MeshInstance3D:
				child.transform = panel.transform.affine_inverse() * post.transform * child.transform
				child.owner = null
				post.remove_child(child)
				panel.add_child(child)
				var face: Material = child.material_override
				if not looks.has(face):
					looks[face] = Surfaces.over(face, core, Kit.BRICK, false)
				child.material_override = looks[face]
				skins.append(child)
		panel.dress(skins)
		posts.remove_child(post)
		post.free()
		posts.add_child(panel)


func _open_post(panel: BreakablePanel) -> void:
	if panel.get_parent() != $Posts or panel.hole_area() <= 0:
		return
	# The bake knows nothing of its inside, so broken edges take the light of the place they are in.
	var middle := Vector3(panel.columns, panel.rows, 0) * Kit.PIECE[Kit.BRICK] / 2
	var light := BakedLight.around(self, panel.global_transform * (middle + Vector3(0, 0, 0.3)))
	var color: Color = light[0]
	panel.set_instance_shader_parameter("around", Vector3(color.r, color.g, color.b))
	panel.set_instance_shader_parameter("around_way", light[1])
