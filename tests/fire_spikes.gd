extends SceneTree
## Finds what makes single frames slow while the rifle fires. Prints every slow frame with what happened in it.
## Run without --headless, from the project root:
##   godot --path game --script ../tests/fire_spikes.gd -- [around, long, things or glass] [seconds] [slow from so many ms]

## Stands between the parts of the scene and notes how long the one before it took.
class Probe extends Node:
	static var spent := {}
	static var last := 0
	var of := ""
	func _process(_delta: float) -> void:
		mark("")
	func _physics_process(_delta: float) -> void:
		mark("tick ")
	func mark(when: String) -> void:
		var now := Time.get_ticks_usec()
		if of != "":
			spent[when + of] = spent.get(when + of, 0.0) + (now - last) / 1000.0
		last = now

var scene
var view: RID
var totals := {}
var gpu_sum := 0.0
var gpu_most := 0.0
var smoke_most := 0
var kinds := {}
var parts := {}
var idle := false
var dice := RandomNumberGenerator.new() ## the same way around every time
var happened := {}
var slow_from := 8.0


func _initialize() -> void:
	create_timer(110.0).timeout.connect(quit.bind(1))
	run.call_deferred()


func note(what: String) -> void:
	happened[what] = happened.get(what, 0) + 1


func compiled() -> Array:
	return [Performance.PIPELINE_COMPILATIONS_MESH, Performance.PIPELINE_COMPILATIONS_SURFACE, Performance.PIPELINE_COMPILATIONS_DRAW, Performance.PIPELINE_COMPILATIONS_SPECIALIZATION].map(
		func(m): return int(Performance.get_monitor(m)))


func note_part(what: String) -> void:
	var now := Time.get_ticks_usec()
	Probe.spent[what] = Probe.spent.get(what, 0.0) + (now - Probe.last) / 1000.0
	Probe.last = now


func put_probes() -> void:
	var first := Probe.new()
	first.of = "before all"
	RenderingServer.frame_pre_draw.connect(func(): note_part("to draw"))
	RenderingServer.frame_post_draw.connect(func(): note_part("draw"))
	scene.add_child(first)
	scene.move_child(first, 0)
	for part in scene.get_children():
		if part is Probe:
			continue
		var probe := Probe.new()
		probe.of = part.name
		scene.add_child(probe)
		scene.move_child(probe, part.get_index() + 1)


func costs() -> String:
	var all: Array = Probe.spent.keys()
	all.sort_custom(func(a, b): return Probe.spent[a] > Probe.spent[b])
	return ", ".join(all.slice(0, 5).map(func(k): return "%s %.1f" % [k, Probe.spent[k]]))


func look_at_spot(spot: Vector3) -> void:
	var way: Vector3 = (spot - scene.player.camera.global_position).normalized()
	scene.player.rotation.y = atan2(-way.x, -way.z)
	scene.player._pitch = asin(way.y)


## Fires ten shots a second for so long; `aims` is asked where to look before each.
func fire(label: String, seconds: float, aims: Callable) -> void:
	var all := []
	var began := Time.get_ticks_usec()
	var last := began
	var next := began
	var shots := 0
	var was := compiled()
	var nodes := Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	while Time.get_ticks_usec() - began < seconds * 1e6:
		happened = {}
		Probe.spent = {}
		if Time.get_ticks_usec() >= next:
			next += 100000
			shots += 1
			aims.call(shots)
			scene.rifle.ammo = 30
			var t := Time.get_ticks_usec()
			if not idle:
				scene.rifle._shoot()
			note("shot %.1f" % ((Time.get_ticks_usec() - t) / 1000.0))
		await process_frame
		var now := Time.get_ticks_usec()
		var ms := (now - last) / 1000.0
		last = now
		all.append(ms)
		for k in Probe.spent:
			var one: Array = totals.get_or_add(k, [0.0, 0.0])
			one[0] += Probe.spent[k]
			one[1] = maxf(one[1], Probe.spent[k])
		var built := compiled()
		var gpu := RenderingServer.viewport_get_measured_render_time_gpu(view)
		gpu_sum += gpu
		gpu_most = maxf(gpu_most, gpu)
		smoke_most = maxi(smoke_most, scene.get_node("Smoke").count())
		var count := Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
		if ms > slow_from:
			print("SLOW %s %.1f ms at %.1f s shot %d  gpu %.1f cpu %.1f  nodes %+d  pipelines %s  smoke %d bits %d  [%s] %s" % [label, ms, (now - began) / 1e6, shots, RenderingServer.viewport_get_measured_render_time_gpu(view),
				RenderingServer.viewport_get_measured_render_time_cpu(view), count - nodes, range(4).map(func(i): return built[i] - was[i]), scene.get_node("Smoke").count(), scene.get_node("Particles").count(), costs(), happened])
		var hits: bool = happened.keys().any(func(k): return k.begins_with("broke"))
		var kind := "wall broke" if hits else "ticked" if Probe.spent.has("tick World") else "only drawn"
		kinds.get_or_add(kind, []).append(ms)
		var sum: Dictionary = parts.get_or_add(kind, {})
		for k in Probe.spent:
			sum[k] = sum.get(k, 0.0) + Probe.spent[k]
		sum.gpu = sum.get("gpu", 0.0) + RenderingServer.viewport_get_measured_render_time_gpu(view)
		sum.rendercpu = sum.get("rendercpu", 0.0) + RenderingServer.viewport_get_measured_render_time_cpu(view) + RenderingServer.get_frame_setup_time_cpu()
		was = built
		nodes = count
	all.sort()
	print("PROF %s: frames %d mean %.2f 99%% %.2f worst %.2f, slow %d, time in frames over 4.2 ms %.1f%%" % [label, all.size(), all.reduce(func(a, b): return a + b) / all.size(), all[int(all.size() * 0.99)], all[-1], all.filter(func(m): return m > slow_from).size(),
		100.0 * all.filter(func(m): return m > 4.17).reduce(func(a, b): return a + b, 0.0) / all.reduce(func(a, b): return a + b)])
	var keys: Array = totals.keys()
	keys.sort_custom(func(a, b): return totals[a][1] > totals[b][1])
	for kind: String in kinds:
		var some: Array = kinds[kind]
		some.sort()
		print("KIND %s %s: %d, mean %.2f 90%% %.2f" % [label, kind, some.size(), some.reduce(func(a, b): return a + b) / some.size(), some[int(some.size() * 0.9)]])
		var each: Array = parts[kind].keys()
		each.sort_custom(func(a, b): return parts[kind][a] > parts[kind][b])
		print("     ", ", ".join(each.slice(0, 9).map(func(k): return "%s %.2f" % [k, parts[kind][k] / some.size()])))
	parts = {}
	kinds = {}
	print("GPU  %s: mean %.2f worst %.2f  most smoke %d" % [label, gpu_sum / all.size(), gpu_most, smoke_most])
	gpu_sum = 0.0
	gpu_most = 0.0
	smoke_most = 0
	print("PART %s: " % label, ", ".join(keys.slice(0, 7).map(func(k): return "%s mean %.2f worst %.1f" % [k, totals[k][0] / all.size(), totals[k][1]])))
	totals = {}


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var what: String = args[0] if args else "around"
	var seconds := float(args[1]) if args.size() > 1 else 30.0
	slow_from = float(args[2]) if args.size() > 2 else 8.0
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
	scene.rifle.give([load("res://data/rifle.tres")], [30], {})
	var world = scene.world
	world.panel_hit.connect(func(p, _a, _b, _c): note("hit%d %dx%d" % [p.panel_material, p.columns, p.rows]))
	world.pieces_broken.connect(func(p, places, _b): note("broke%d x%d" % [p.panel_material, places.size()]))
	world.box_hit.connect(func(_p, _n, b, _d, _w): note("thing" if scene.get_node("Props").owns(b) else "box%d" % world.box_kind(b)))
	# what to leave out: bits (not drawn), thrown (none at all), dust (not drawn), shots (only looks around)
	var without: String = args[3] if args.size() > 3 else ""
	idle = without == "shots"
	for one in scene.find_children("*", "MultiMeshInstance3D", true, false):
		if without == "bits" and one.get_script() == load("res://scripts/bit_view.gd"):
			one.world = null
			one.hide()
	if without == "thrown":
		scene.get_node("Particles").world = null
		scene.get_node("Debris").world = null
	if without == "dust":
		scene.get_node("Smoke").world = null
		scene.get_node("Smoke").hide()
	put_probes()
	for i in 120:
		await process_frame
	seed(5)
	dice.seed = 5
	var panels: Array = world.find_children("*", "BreakablePanel", true, false)
	var kit = load("res://scripts/kit.gd")
	if what == "bits": # no shots: only so many of them in the air
		for amount: int in [0, 250, 500, 1000, 2000]:
			for form: int in [0, 6]:
				for i in amount if form == 0 else amount / 4:
					world.throw_bit(form, 2, player.camera.global_position + Vector3(randf_range(-1, 1), randf_range(-0.3, 0.5), randf_range(-1, 1)), Vector3(randf_range(-2, 2), randf_range(0, 3), randf_range(-2, 2)), 0.02, 1.0, 9.0, Color.WHITE, Color.WHITE)
			var tick := [0.0, 0.0, 0]
			for i in 30:
				Probe.spent = {}
				await physics_frame
				await process_frame
				var t: float = Probe.spent.get("tick World", 0.0)
				tick = [tick[0] + t, maxf(tick[1], t), tick[2] + 1]
			print("PROF flying ", amount, " + ", amount / 4, " chunks: world tick mean %.2f worst %.2f ms, now " % [tick[0] / tick[2], tick[1]], scene.get_node("Particles").count())
			for i in 700:
				await physics_frame
	elif what == "around":
		var spots := []
		for panel in panels:
			if absf(panel.global_basis.y.y) > 0.9 and panel.columns * panel.rows > 300 and panel.hinge <= 0:
				var piece: float = kit.PIECE[panel.panel_material]
				spots.append(panel.to_global(Vector3(panel.columns * piece * 0.5, 1.6, 1.5)))
		spots.shuffle()
		await fire(what, seconds, func(n: int):
			if n % 10 == 1:
				player.global_position = spots[(n / 10) % spots.size()] - Vector3.UP * 1.6
			player.rotation.y = dice.randf() * TAU if n % 10 == 1 else player.rotation.y + dice.randf_range(-0.25, 0.25)
			player._pitch = dice.randf_range(-0.35, 0.2))
	elif what == "things":
		var things := get_nodes_in_group("props")
		var props = scene.get_node("Props")
		things = props.get_children().filter(func(t): return t is RigidBody3D) if things.is_empty() else things
		things.shuffle()
		print("PROF things ", things.size())
		for thing in things:
			if not is_instance_valid(thing):
				continue
			var spot: Vector3 = thing.global_position + Vector3.UP * 0.4
			var found := false
			for i in 8:
				var from := spot + Vector3.FORWARD.rotated(Vector3.UP, i * TAU / 8) * 1.7 + Vector3.UP * 0.6
				var hit: Dictionary = scene.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, spot))
				if hit and hit.collider == thing:
					player.global_position = from - Vector3.UP * 1.6
					found = true
					break
			if found:
				await fire("%s %s" % [what, thing.name], 1.2, func(_n): look_at_spot(spot + Vector3(randf_range(-0.2, 0.2), randf_range(-0.3, 0.3), randf_range(-0.2, 0.2))))
			seconds -= 1.2 if found else 0.0
			if seconds <= 0:
				break
	else:
		var kind := 0 if what == "glass" else 2
		for panel in panels:
			if panel.panel_material != kind or absf(panel.global_basis.y.y) < 0.9 or panel.hinge > 0 or what != "glass" and panel.columns * panel.rows < 2000:
				continue
			var piece: float = kit.PIECE[kind]
			var wide: float = panel.columns * piece
			var high: float = panel.rows * piece
			player.global_position = panel.to_global(Vector3(wide * 0.5, minf(high * 0.5, 1.5), 0.7 if what == "close" else 1.8)) - Vector3.UP * 1.6
			await fire("%s %dx%d" % [what, panel.columns, panel.rows], minf(seconds, 1.0 if what == "glass" else 20.0), func(_n):
				look_at_spot(panel.to_global(Vector3(wide * randf_range(0.3, 0.7), minf(high, 2.4) * randf_range(0.3, 0.8), 0))))
			seconds -= 1.0 if what == "glass" else 20.0
			if seconds <= 0:
				break
	quit()
