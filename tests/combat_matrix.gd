extends SceneTree
## Run after import with godot --headless --path game --script ../tests/combat_matrix.gd
## Muzzle to stationary defender, no recoil or aim error. First-magazine kills only.
## TTK from first shot to lethal shot at nominal RPM (excludes flight and reload).
## Lower median over all trials. A dash means fewer than half killed within the magazine.

const TRIALS := 128
const ARMOR := ["bare", "helmet_light", "helmet_heavy"]
const AIM := {"head": 0, "chest": 1, "belly": 2, "arm": 7, "leg": 9, "front_center": 1}
var world := GameWorld.new()
var patients: Array[Vitals] = []
var impacts := PackedInt32Array()
var failed := false


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	root.add_child(world)
	world.body_hit.connect(_impact)
	# Load after autoloads are ready. Use an armed defender's actual standing hitboxes.
	var target = load("res://scripts/avatar.gd").new()
	target.world = world
	target.number = 2
	target.team = 1
	target.is_host_side = true
	root.add_child(target)
	target.take_state({"pos": Vector3.ZERO, "yaw": 0.0, "pitch": 0.0, "velocity": Vector3.ZERO,
		"height": target.STAND, "in_air": false, "gun": Gear.stats_of("rifle").gun, "torch": false}, 0.0)
	var parts: PackedFloat32Array = target.hit_parts()
	world.set_body(target.number, parts)
	print("gun,m,aim,armor,trials,median_shots,median_ms,first_kills,mag_kills,mean_first_hits,head,chest,belly,arm,leg")
	for gun in Gear.GUNS:
		var stats := Gear.stats_of(gun)
		for distance in [2, 8, 20]:
			for label in AIM:
				var i: int = AIM[label] * 8
				var a := Vector3(parts[i], parts[i + 1], parts[i + 2])
				var b := Vector3(parts[i + 3], parts[i + 4], parts[i + 5])
				# The raised arms can intercept chest shots. Include that view separately.
				var muzzle := Vector3(0, 1.5, distance if label == "chest" else -distance)
				_measure(gun, stats, distance, label, muzzle, muzzle.direction_to((a + b) / 2))
	quit(int(failed))


func _impact(id: int, zone: int, gun: int, damage: float, _at: Vector3, _way: Vector3, by: int, far: float, shot: int) -> void:
	if id != 2 or by != 1:
		failed = true
	impacts[zone] += 1
	for patient in patients:
		if not patient:
			continue
		patient.hurt(gun, zone, damage, far, shot)


func _measure(gun: String, stats: WeaponStats, distance: int, label: String, muzzle: Vector3, way: Vector3) -> void:
	var kills := [[], [], []]
	var first := [0, 0, 0]
	var zones := [0, 0, 0, 0, 0]
	var hits := 0
	for trial in TRIALS:
		patients.clear()
		for armor in ARMOR.size():
			var patient := Vitals.new()
			if armor:
				patient.wear_helmet()
				patient.wear_vest(armor)
			patients.append(patient)
		for index in stats.magazine:
			impacts = PackedInt32Array([0, 0, 0, 0, 0])
			world.fire(stats.gun, muzzle, way, stats.stray, 1 + trial + TRIALS * index, 1)
			# Run synchronous native physics past the target even for the slowest pellet.
			for tick in 8:
				world.notification(Node.NOTIFICATION_PHYSICS_PROCESS)
			if index == 0:
				for zone in zones.size():
					zones[zone] += impacts[zone]
					hits += impacts[zone]
			var alive := false
			for armor in patients.size():
				if not patients[armor]:
					continue
				if patients[armor].is_dead():
					kills[armor].append(index + 1)
					first[armor] += int(index == 0)
					patients[armor] = null
				else:
					alive = true
			if not alive:
				break
	for armor in ARMOR.size():
		var shots: Array = kills[armor]
		shots.sort()
		var median := "-"
		var ms := "-"
		if shots.size() >= TRIALS / 2:
			var count: int = shots[TRIALS / 2 - 1]
			median = str(count)
			ms = str(roundi((count - 1) * 60000.0 / stats.rounds_per_minute))
		print(",".join([gun, distance, label, ARMOR[armor], TRIALS, median, ms, first[armor],
			shots.size(), "%.3f" % (float(hits) / TRIALS)] + zones))
