extends SceneTree
## Measures what a burst of the rifle costs at walls of each kind, as a whole and with parts of it left out.
## Run without --headless, from the project root:
##   godot --path game --script ../tests/fire_profile.gd -- [kinds such as 1,2,3] [what to leave out: none,bits,dust]
const NAMES := ["glass", "wood", "drywall", "brick", "concrete"]
const SHOTS := 30
var scene
var view: RID


func _initialize() -> void:
	create_timer(100.0).timeout.connect(quit.bind(1))
	run.call_deferred()


func mean(all: Array) -> float:
	var sum := 0.0
	for one in all:
		sum += one
	return sum / maxi(all.size(), 1)


func line(label: String, frames: Array) -> void:
	var text := "%-26s" % label
	for k: String in ["ms", "process", "physics", "cpu", "gpu"]:
		var all := frames.map(func(f): return f[k])
		all.sort()
		text += " %s %5.2f/%6.2f" % [k, mean(all), all[-1]] if all else ""
	var slow := frames.filter(func(f): return f.ms > 12.0).size()
	print("PROF ", text, "  over 12 ms: ", slow, " of ", frames.size())


## Frames for so long, with a shot every tenth of a second.
func record(seconds: float, fires: bool) -> Array:
	var frames := []
	var began := Time.get_ticks_usec()
	var last := began
	var next := began
	var left := SHOTS
	while Time.get_ticks_usec() - began < seconds * 1e6:
		if fires and left > 0 and Time.get_ticks_usec() >= next:
			next += 100000
			left -= 1
			scene.rifle.ammo = 30
			scene.rifle._shoot()
		await process_frame
		var now := Time.get_ticks_usec()
		frames.append({"ms": (now - last) / 1000.0, "process": Performance.get_monitor(Performance.TIME_PROCESS) * 1000, "physics": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000,
			"cpu": RenderingServer.viewport_get_measured_render_time_cpu(view) + RenderingServer.get_frame_setup_time_cpu(), "gpu": RenderingServer.viewport_get_measured_render_time_gpu(view)})
		last = now
	return frames


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var kinds: Array = Array((args[0] if args else "1,2,3,4").split(",")).map(func(s): return int(s))
	var without: Array = Array((args[1] if args.size() > 1 else "none,bits,dust").split(","))
	scene = load("res://scenes/play.tscn").instantiate()
	root.add_child(scene)
	while scene.has_node("WarmUp"):
		await process_frame
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	view = root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(view, true)
	var player = scene.player
	player.use_keyboard = false
	player.set_physics_process(false)
	var rifle = scene.rifle
	rifle.give([load("res://data/rifle.tres")], [30], {})
	for i in 90:
		await process_frame
	print("PROF window ", root.size, " gun ", rifle.stats.resource_path)
	var used := {}
	for kind: int in kinds:
		for what: String in without:
			# a wall of that kind nobody has shot at, with room in front of it: the largest first
			var best: Node3D
			var place := Vector3.ZERO
			var most := 0
			for panel: Node3D in scene.world.find_children("*", "BreakablePanel", true, false):
				if panel.panel_material != kind or used.has(panel) or absf(panel.global_basis.y.y) < 0.9 or panel.columns * panel.rows <= most or panel.hinge > 0:
					continue
				var piece: float = load("res://scripts/kit.gd").PIECE[kind]
				var middle: Vector3 = panel.to_global(Vector3(panel.columns * piece * 0.5, minf(panel.rows * piece * 0.5, 1.5), 0))
				for side: float in [1.0, -1.0]:
					var from: Vector3 = middle + panel.global_basis.z * side * 2.2
					var ray := PhysicsRayQueryParameters3D.create(from, middle - panel.global_basis.z * side * 0.3, 1, [player.get_rid()])
					var hit: Dictionary = scene.get_world_3d().direct_space_state.intersect_ray(ray)
					if hit and hit.collider == panel:
						best = panel
						place = from
						most = panel.columns * panel.rows
						break
			if best == null:
				print("PROF no more ", NAMES[kind])
				continue
			used[best] = true
			player.global_position = place - Vector3.UP * 1.5
			var way: Vector3 = best.to_global(Vector3.ZERO) - best.to_global(Vector3.ZERO) + best.global_basis.z * signf((best.global_position - place).dot(best.global_basis.z))
			player.rotation.y = atan2(-way.x, -way.z)
			player._pitch = 0.0
			scene.get_node("SmokeView" if scene.has_node("SmokeView") else "Smoke").visible = what != "dust"
			for one in [scene.find_child("Particles", true, false), scene.find_child("Debris", true, false)]:
				one.world = null if what == "bits" else scene.world
			for i in 60:
				await process_frame
			var label: String = "%s %dx%d -%s" % [NAMES[kind], best.columns, best.rows, what]
			line(label + " idle", await record(0.5, false))
			line(label + " FIRE", await record(3.2, true))
			print("PROF    smoke ", scene.get_node("SmokeView" if scene.has_node("SmokeView") else "Smoke").count(), " bits ", scene.find_child("Particles", true, false).count(), " hit ", rifle.ammo)
			for i in 30:
				await process_frame
	quit()
