extends RefCounted
## The first-person player, with a rifle in hand.


func build() -> Node:
	var player := CharacterBody3D.new()
	player.name = "Player"
	player.set_script(load("res://scripts/player.gd"))
	var shape := CollisionShape3D.new()
	shape.name = "Shape"
	shape.shape = CapsuleShape3D.new()
	shape.shape.radius = 0.3
	shape.shape.height = 1.8
	shape.shape.resource_local_to_scene = true # crouching changes it for this player only
	shape.position.y = 0.9
	player.add_child(shape)
	var camera := Camera3D.new()
	camera.name = "Camera"
	camera.position.y = 1.6
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.fov = 90
	camera.near = 0.03
	player.add_child(camera)
	_give_rifle(player, camera)
	return player


func _give_rifle(player: Player, camera: Camera3D) -> void:
	var rifle := Rifle.new()
	rifle.name = "Rifle"
	rifle.stats = load("res://data/m4a1.tres")
	rifle.guns.assign([load("res://data/smg.tres"), rifle.stats, load("res://data/sniper.tres"), load("res://data/shotgun.tres"), load("res://data/rifle.tres"),
			load("res://data/pistol.tres"), load("res://data/glock.tres"), load("res://data/deagle.tres"), load("res://data/mp5.tres"), load("res://data/dmr.tres"), load("res://data/lmg.tres"), load("res://data/launcher.tres"),
			load("res://data/rpk.tres"), load("res://data/bizon.tres"), load("res://data/g36c.tres")]) # keys 1 to 4, the others on the wheel
	# held low and close to the middle, the stock out of view: it covers about 3 % of the screen. It points just enough
	# inward for the barrel to meet the middle of the view far off
	rifle.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(2.2), deg_to_rad(1.6), deg_to_rad(-2.0))), Vector3(0.075, -0.22, -0.48))
	camera.add_child(rifle)
	var muzzle := Node3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = Vector3(0, 0, -0.66)
	rifle.add_child(muzzle)
	var flash := GunFlash.new()
	flash.name = "GunFlash"
	muzzle.add_child(flash)
	var torch := Node3D.new()
	torch.name = "Torch"
	torch.position = Vector3(-0.0355, 0.012, -0.464)
	rifle.add_child(torch)
	var light := Flashlight.new()
	light.name = "Flashlight"
	light.position.z = -0.03
	torch.add_child(light)
	var model := GunModel.new()
	model.name = "Model"
	rifle.add_child(model)
	rifle.model = model
	rifle.muzzle = muzzle
	rifle.torch = torch
	rifle.camera = camera
	rifle.shooter = player
	var charges := ChargeHands.new()
	charges.name = "ChargeHands"
	charges.player = player
	charges.rifle = rifle
	camera.add_child(charges)
